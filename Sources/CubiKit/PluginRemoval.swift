import Foundation

/// Removing a plugin from Cubi. What may be touched is built only from the plugins directory and an id
/// that passes `isAcceptableID`: never from a manifest's or a catalog's strings. Every side effect goes
/// through `PluginRemovalEffects`, so the rules run in tests without the real trash, defaults or keychain
/// (a scratch HOME does not separate UserDefaults).
///
/// The order is the point: hooks and busy checks, then the service stopped and ended, then Cubi's
/// switches cleared, and the folder into the trash last. A failure part way leaves a plugin that is off
/// with its service stopped, only its folder still there: never one that is on with its files gone.
public enum PluginRemoval {
    /// What the app knows about the plugin, from its registry and its own state.
    public struct Subject: Sendable, Equatable {
        public var id: String
        public var isBuiltIn: Bool
        public var hasService: Bool
        /// The file name of `service.run`'s executable: the name System Settings lists its permissions under.
        public var serviceExecutable: String?
        /// An agent plugin's hooks still written into another agent's settings.
        public var hooksInstalled: Bool
        /// A panel of it open, or a command of it still running.
        public var busy: Bool

        public init(id: String, isBuiltIn: Bool = false, hasService: Bool = false, serviceExecutable: String? = nil,
                    hooksInstalled: Bool = false, busy: Bool = false) {
            self.id = id
            self.isBuiltIn = isBuiltIn
            self.hasService = hasService
            self.serviceExecutable = serviceExecutable
            self.hooksInstalled = hooksInstalled
            self.busy = busy
        }
    }

    public enum Refusal: Error, Equatable, Sendable {
        case builtIn, badID, hooksInstalled, busy
        /// The plugins directory is a link, or missing.
        case unsafePluginsDirectory
        /// The plugin's folder is a link, missing, or not where its id puts it.
        case unsafeFolder
    }

    public enum Step: Equatable, Sendable {
        case serviceStopped, settingsCleared, folderTrashed, dataTrashed, secretsRemoved
    }

    public struct Outcome: Equatable, Sendable {
        public var done: [Step] = []
        /// The step that did not happen and why; nothing after it was tried.
        public var failed: (step: Step, why: String)?
        /// What is still on this Mac, for the user to see.
        public var leftovers: [String] = []

        public static func == (a: Outcome, b: Outcome) -> Bool {
            a.done == b.done && a.failed?.step == b.failed?.step && a.failed?.why == b.failed?.why && a.leftovers == b.leftovers
        }
    }

    /// Lower-case ASCII letters, digits and `-`, a letter or digit first, 1–64 long: no `/`, `.`, upper
    /// case (APFS would fold two ids into one folder) or anything outside ASCII.
    public static func isAcceptableID(_ id: String) -> Bool {
        let scalars = Array(id.unicodeScalars)
        guard (1...64).contains(scalars.count) else { return false }
        func letterOrDigit(_ s: Unicode.Scalar) -> Bool { ("a"..."z").contains(s) || ("0"..."9").contains(s) }
        return letterOrDigit(scalars[0]) && scalars.allSatisfy { letterOrDigit($0) || $0 == "-" }
    }

    /// The folder to remove, or why not. `pluginsDirectory` must be a real directory (not a link) and the
    /// folder a real directory right under it, named by the id.
    public static func check(_ subject: Subject, pluginsDirectory: URL) -> Result<URL, Refusal> {
        if subject.isBuiltIn { return .failure(.builtIn) }
        guard isAcceptableID(subject.id) else { return .failure(.badID) }
        if subject.hooksInstalled { return .failure(.hooksInstalled) }
        if subject.busy { return .failure(.busy) }
        guard isRealDirectory(pluginsDirectory.path), let base = DirectoryGuard.realPath(pluginsDirectory.path) else {
            return .failure(.unsafePluginsDirectory)
        }
        let folder = pluginsDirectory.appendingPathComponent(subject.id, isDirectory: true)
        guard isRealDirectory(folder.path), DirectoryGuard.realPath(folder.path) == base + "/" + subject.id else {
            return .failure(.unsafeFolder)
        }
        return .success(folder)
    }

    /// Removes it in the order above. `supportDirectory` is Cubi's `Application Support/cubi`, where a
    /// plugin's own data folder `<id>` lives; that folder and Cubi's keychain secrets for the plugin go
    /// only when `deleteData`.
    @MainActor
    public static func run(_ subject: Subject, deleteData: Bool, pluginsDirectory: URL, supportDirectory: URL,
                           effects: some PluginRemovalEffects) async -> Result<Outcome, Refusal> {
        let folder: URL
        switch check(subject, pluginsDirectory: pluginsDirectory) {
        case .failure(let refusal): return .failure(refusal)
        case .success(let url): folder = url
        }
        var outcome = Outcome()
        let dataFolder = supportDirectory.appendingPathComponent(subject.id, isDirectory: true)
        // `<id>.` cannot reach another plugin's items: an id has no `.`.
        let secrets = effects.secretAccounts().filter { $0.hasPrefix(subject.id + ".") }.sorted()

        if subject.hasService {
            guard await effects.stopService(subject.id) else {
                outcome.failed = (.serviceStopped, "背景服務沒有在時限內結束，所以沒有移除（設定與資料夾都沒動）")
                return .success(outcome)
            }
            outcome.done.append(.serviceStopped)
        }
        effects.clearSwitches(subject.id)
        outcome.done.append(.settingsCleared)
        do {
            try effects.trash(folder)
            outcome.done.append(.folderTrashed)
        } catch {
            outcome.failed = (.folderTrashed, "套件資料夾沒能移到垃圾桶：\(error.localizedDescription)")
            outcome.leftovers.append("套件資料夾 \(folder.path)（已停用，可以自己移到垃圾桶）")
            return .success(outcome)
        }

        // lstat, not fileExists: a link whose target is gone is still something left behind to list.
        var info = stat()
        let hasData = lstat(dataFolder.path, &info) == 0
        if deleteData {
            if hasData {
                // The plugins folder's rule: a real directory right under a real support directory.
                if isRealDirectory(supportDirectory.path), let base = DirectoryGuard.realPath(supportDirectory.path),
                   isRealDirectory(dataFolder.path), DirectoryGuard.realPath(dataFolder.path) == base + "/" + subject.id {
                    do {
                        try effects.trash(dataFolder)
                        outcome.done.append(.dataTrashed)
                    } catch {
                        outcome.leftovers.append("資料夾 \(dataFolder.path)（沒能移到垃圾桶：\(error.localizedDescription)）")
                    }
                } else {
                    outcome.leftovers.append("資料夾 \(dataFolder.path)（是連結、不是資料夾，或不在 Cubi 的資料夾底下，沒有動）")
                }
            }
            if !secrets.isEmpty {
                let kept = secrets.filter { !effects.removeSecret($0) }
                if kept.isEmpty { outcome.done.append(.secretsRemoved) }
                else { outcome.leftovers.append("鑰匙圈裡 Cubi 為它存的 \(kept.count) 個密語（沒能刪掉）") }
            }
        } else {
            if hasData { outcome.leftovers.append("資料夾 \(dataFolder.path)（保留）") }
            if !secrets.isEmpty { outcome.leftovers.append("鑰匙圈裡 Cubi 為它存的 \(secrets.count) 個密語（保留）") }
        }
        if subject.hasService, let name = subject.serviceExecutable {
            outcome.leftovers.append("系統權限：到「系統設定 → 隱私權與安全性 → 區域網路」與「輔助使用」找「\(name)」，不用了可以關掉（可能有兩筆）")
        }
        outcome.leftovers.append("套件自己存的東西（例如它自己的設定或鑰匙圈項目）Cubi 不知道內容，請照這個套件的說明清除")
        return .success(outcome)
    }

    /// A directory, and not a symbolic link to one.
    static func isRealDirectory(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFDIR
    }
}

/// What removing a plugin does to the world, so the rules can run without doing it. On the main actor:
/// the app's switches and services live there.
@MainActor
public protocol PluginRemovalEffects {
    /// Stops the plugin's service and waits for it to end; false when it did not end in time.
    func stopService(_ id: String) async -> Bool
    /// Drops `id` from Cubi's switches (enabledPlugins, enabledServices).
    func clearSwitches(_ id: String)
    /// Every account under Cubi's own keychain service.
    func secretAccounts() -> [String]
    /// Whether the item is gone (or was not there).
    func removeSecret(_ account: String) -> Bool
    func trash(_ url: URL) throws
}
