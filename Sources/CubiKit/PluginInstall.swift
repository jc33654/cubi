import CryptoKit
import Foundation

/// Installing or updating a plugin from Cubi's catalog (0.4 B2c). Only catalog ids; the release's version
/// is read once (its tag) and that one value is what is verified, compared and recorded. Download, verify
/// (PluginCatalog), unpack (PluginArchive, from the verified bytes written to a private folder), check the
/// manifest, then swap it in with the old one kept until the new one loads; any failure puts back what was.
/// Cubi records what it installed (`Record`): the version comes from the signature, not the manifest.
public enum PluginInstall {
    public struct Record: Codable, Equatable, Sendable {
        public var version: String
        public var zipSHA256: String
        public var treeSHA256: String
        public init(version: String, zipSHA256: String, treeSHA256: String) {
            self.version = version; self.zipSHA256 = zipSHA256; self.treeSHA256 = treeSHA256
        }
    }

    /// What is installed now, for the settings page.
    public enum Installed: Equatable, Sendable {
        case notInstalled
        /// Installed some other way (curl, by hand) or its record is gone: Cubi does not know the version.
        case unknown
        /// Cubi installed this version, but the folder has changed since.
        case changed(PluginVersion)
        case current(PluginVersion)
    }

    public enum Failure: Error, Equatable, Sendable {
        case notInCatalog, busy, latestUnknown
        case upToDate(PluginVersion)
        case downgrade(installed: PluginVersion, latest: PluginVersion)
        case sameVersionDifferentFile
        case download(PluginDownload.Failure)
        case signature(PluginCatalog.Failure)
        case unpack(PluginArchive.Failure)
        case manifest(String)
        /// The catalog installs tool plugins only.
        case notATool
        /// The user said no to what the verified plugin asks for.
        case cancelled
        case staging
        case serviceDidNotStop
        /// The swap failed; `restored` says whether the plugin as it was is back in place.
        case replace(restored: Bool)
    }

    public struct Outcome: Equatable, Sendable {
        public var version: PluginVersion
        public var fresh: Bool
    }

    public struct Paths: Sendable {
        public var plugins: URL
        /// Cubi's Application Support folder: the private staging folder goes here, on the plugins' volume.
        public var support: URL
        public var home: String
        public init(plugins: URL, support: URL, home: String) { self.plugins = plugins; self.support = support; self.home = home }
    }

    static let signatureLimit = 1024

    /// Where an installed plugin stands: no folder, no record, a changed folder, or as installed.
    public static func installed(_ id: String, record: Record?, paths: Paths) -> Installed {
        let folder = paths.plugins.appendingPathComponent(id, isDirectory: true)
        guard (try? PluginManifest.load(directory: folder, home: paths.home)) != nil else { return .notInstalled }
        guard let record, let version = PluginVersion(record.version) else { return .unknown }
        return treeSHA256(folder) == record.treeSHA256 ? .current(version) : .changed(version)
    }

    @MainActor
    public static func install(_ id: String, catalog: [PluginCatalog.Entry] = PluginCatalog.entries, paths: Paths,
                               effects: some PluginInstallEffects) async -> Result<Outcome, Failure> {
        guard let entry = catalog.first(where: { $0.id == id }) else { return .failure(.notInCatalog) }
        if effects.isBusy(id) { return .failure(.busy) }
        // The one read of the version: verified, compared and recorded below, never read again.
        guard let tag = await effects.latestTag(repo: entry.repo), let version = PluginVersion(tag: tag) else {
            return .failure(.latestUnknown)
        }
        let record = effects.record(id)
        let state = installed(id, record: record, paths: paths)
        switch state {
        case .current(let have) where version == have: return .failure(.upToDate(have))
        case .current(let have) where version < have, .changed(let have) where version < have:
            return .failure(.downgrade(installed: have, latest: version))
        default: break
        }
        let base = "https://github.com/\(entry.repo)/releases/download/v\(version)/\(entry.asset)"
        let zip: Data, signature: Data
        switch await effects.download(URL(string: base)!, limit: PluginDownload.Limits.standard.bytes) {
        case .failure(let f): return .failure(.download(f))
        case .success(let d): zip = d
        }
        switch await effects.download(URL(string: base + ".sig")!, limit: signatureLimit) {
        case .failure(let f): return .failure(.download(f))
        case .success(let d): signature = d
        }
        let sha: String
        switch PluginCatalog.verify(zip: zip, signature: String(decoding: signature, as: UTF8.self), version: version, entry: entry) {
        case .failure(let f): return .failure(.signature(f))
        case .success(let s): sha = s
        }
        if let record, record.version == version.description, record.zipSHA256 != sha { return .failure(.sameVersionDifferentFile) }

        guard let stage = makeStage(in: paths.support) else { return .failure(.staging) }
        // Kept only when a failed swap could not put the old one back: it holds `previous` for recovery.
        var keepStage = false
        defer { if !keepStage { effects.trash(stage) } }
        let unpacked: URL
        switch writeAndUnpack(zip, id: id, stage: stage) {
        case .failure(let f): return .failure(f)
        case .success(let u): unpacked = u
        }
        // The id is settled already: unpack takes only `<id>/` at the top, and the manifest's id must name its folder.
        let tool: ToolPlugin
        do {
            guard case .tool(let t) = try PluginManifest.load(directory: unpacked, home: paths.home).plugin else {
                return .failure(.notATool)
            }
            tool = t
        } catch {
            return .failure(.manifest((error as? LocalizedError)?.errorDescription ?? "\(error)"))
        }
        guard await effects.confirm(tool) else { return .failure(.cancelled) }
        // Again: a panel may have opened, or a command started, during the download or the confirmation.
        if effects.isBusy(id) { return .failure(.busy) }
        let fresh = state == .notInstalled
        // Before the swap: its reload starts services by their switches, and a switch left "on" by a copy
        // thrown away outside Cubi must not start the new one. A failed swap leaves them off: safe.
        if fresh { effects.setNewSwitchesOff(id) }
        if let failure = await replace(id, with: unpacked, stage: stage, paths: paths, effects: effects) {
            keepStage = failure == .replace(restored: false)
            return .failure(failure)
        }
        let target = paths.plugins.appendingPathComponent(id, isDirectory: true)
        effects.writeRecord(id, Record(version: version.description, zipSHA256: sha, treeSHA256: treeSHA256(target)))
        return .success(Outcome(version: version, fresh: fresh))
    }

    /// The old folder aside, the new one in, reloaded; on any failure the new one goes back to the stage and
    /// the old one back in place.
    @MainActor
    static func replace(_ id: String, with new: URL, stage: URL, paths: Paths, effects: some PluginInstallEffects) async -> Failure? {
        guard await effects.stopService(id) else { return .serviceDidNotStop }
        let target = paths.plugins.appendingPathComponent(id, isDirectory: true)
        let previous = stage.appendingPathComponent("previous", isDirectory: true)
        let hadOld = FileManager.default.fileExists(atPath: target.path)
        if hadOld {
            do { try effects.move(target, to: previous) } catch { return .replace(restored: true) }
        }
        func restore() -> Bool {
            if FileManager.default.fileExists(atPath: target.path) {
                guard (try? effects.move(target, to: new)) != nil else { return false }
            }
            if hadOld { guard (try? effects.move(previous, to: target)) != nil else { return false } }
            _ = effects.reload(id)
            return true
        }
        do { try effects.move(new, to: target) } catch { return .replace(restored: restore()) }
        guard effects.reload(id) else { return .replace(restored: restore()) }
        return nil
    }

    /// `<support>/.install-<uuid>`, made 0700 by mkdir (which fails if it is there already).
    static func makeStage(in support: URL) -> URL? {
        let stage = support.appendingPathComponent(".install-" + UUID().uuidString, isDirectory: true)
        return mkdir(stage.path, 0o700) == 0 ? stage : nil
    }

    /// The verified bytes into `<stage>/asset.zip` (O_EXCL), unpacked into `<stage>/unpacked`.
    static func writeAndUnpack(_ zip: Data, id: String, stage: URL) -> Result<URL, Failure> {
        let file = stage.appendingPathComponent("asset.zip").path
        let fd = open(file, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { return .failure(.staging) }
        let written = zip.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        guard close(fd) == 0, written == zip.count else { return .failure(.staging) }
        let into = stage.appendingPathComponent("unpacked", isDirectory: true)
        guard mkdir(into.path, 0o700) == 0 else { return .failure(.staging) }
        return PluginArchive.unpack(URL(fileURLWithPath: file), id: id, into: into).mapError { .unpack($0) }
    }

    /// Every regular file under `folder`, by relative path: each as path (UTF-8), 0x00, length (8 bytes,
    /// big-endian), contents, so no two different trees run together into the same bytes. For telling
    /// "changed since Cubi installed it", not for any security decision.
    public static func treeSHA256(_ folder: URL) -> String {
        var files: [(String, URL)] = []
        if let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let url as URL in walk where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                files.append((String(url.path.dropFirst(folder.path.count)), url))
            }
        }
        var hash = SHA256()
        for (path, url) in files.sorted(by: { $0.0 < $1.0 }) {
            let data = (try? Data(contentsOf: url)) ?? Data()
            hash.update(data: Data(path.utf8) + [0])
            withUnsafeBytes(of: UInt64(data.count).bigEndian) { hash.update(bufferPointer: $0) }
            hash.update(data: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// One line of what a plugin asks for, and the manifest keys (`commands.*.run`) it shows.
    public struct Declaration: Equatable, Sendable {
        public var keys: [String]
        public var text: String
    }

    /// Every tool-manifest key is either shown by `declarations` or listed here with why not.
    public static let displayedKeys: Set<String> = [
        "builtins", "panel.bridge", "commands.*.run", "commands.*.reveal", "commands.*.sessionAllowed",
        "session.info", "session.refresh", "tick.action", "tick.every", "service.run", "service.events",
    ]
    public static let undisplayedKeys: [String: String] = [
        "schema": "格式版本", "kind": "從目錄只裝 tool", "id": "標題已經顯示", "name": "標題已經顯示",
        "panel.file": "面板自己的頁面", "panel.width": "只影響面板大小", "panel.height": "只影響面板大小",
        "panel.style": "只影響面板外觀", "commands.*.args": "只限制參數，不增加指令能做的事",
        "commands.*.stdin": "只決定參數從哪裡送進去", "service.restart": "只決定背景服務失敗後要不要重新啟動",
    ]

    /// What the verified manifest asks for, as the user is asked to confirm it: whole argv, each word quoted unless
    /// plain, paths inside the plugin as `$plugin/…`.
    public static func declarations(_ tool: ToolPlugin) -> [Declaration] {
        func path(_ p: String) -> String { p.hasPrefix(tool.directory + "/") ? "$plugin/" + p.dropFirst(tool.directory.count + 1) : p }
        let plain = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./$:=,+@%-")
        func word(_ w: String) -> String {
            !w.isEmpty && w.allSatisfy(plain.contains) ? w
                : "\"" + w.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        func argv(_ run: [String]) -> String { run.map { word(path($0)) }.joined(separator: " ") }
        var out: [Declaration] = []
        for (name, command) in tool.commands.sorted(by: { $0.key < $1.key }) {
            out.append(.init(keys: ["commands.*.run"], text: "指令 \(name)：\(argv(command.run))"))
            if command.reveal { out.append(.init(keys: ["commands.*.reveal"], text: "指令 \(name) 的輸出會被當成路徑，在 Finder 裡選取")) }
            if command.sessionAllowed {
                out.append(.init(keys: ["commands.*.sessionAllowed"], text: "指令 \(name)：它開的受限 session 可以不經詢問直接執行"))
            }
        }
        for builtin in tool.builtins.sorted() {
            out.append(.init(keys: ["builtins"], text: builtin == "session.new" ? "可以開新的受限 session（session.new）" : "內建功能 \(builtin)"))
        }
        if tool.panel.bridge != ToolPlugin.defaultBridge {
            out.append(.init(keys: ["panel.bridge"], text: "面板跟 Cubi 溝通的名稱是 \(tool.panel.bridge)（預設是 \(ToolPlugin.defaultBridge)）"))
        }
        if let s = tool.session {
            out.append(.init(keys: ["session.info", "session.refresh"], text: "資訊窗：每 \(s.refresh) 秒執行指令 \(s.info)"))
        }
        if let t = tool.tick { out.append(.init(keys: ["tick.action", "tick.every"], text: "定時執行：每 \(t.every) 秒執行指令 \(t.action)")) }
        if let s = tool.service {
            out.append(.init(keys: ["service.run"], text: "背景服務：\(argv(s.run))。開著時一直在背景執行，可能在區域網路收發資料；它的權限算它自己的，不沿用 Cubi 的"))
            out.append(.init(keys: ["service.events"], text: "背景服務可以送出的事件：\(s.events.map(\.rawValue).sorted().joined(separator: "、"))"))
        }
        return out
    }

    /// The latest release's tag, from GitHub's API: only `tag_name` is read; nothing else in the answer is used.
    public static func latestTag(repo: String) async -> String? {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest"),
              case .success(let data) = await PluginDownload.fetch(url, limits: .init(bytes: 1 << 20, timeout: 30), hosts: ["api.github.com"]),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object["tag_name"] as? String
    }
}

/// What installing does outside the files it stages, so the flow runs in tests without network or Cubi.
@MainActor
public protocol PluginInstallEffects {
    func latestTag(repo: String) async -> String?
    func download(_ url: URL, limit: Int) async -> Result<Data, PluginDownload.Failure>
    /// A panel of it open or a command of it running (as removing checks).
    func isBusy(_ id: String) -> Bool
    func record(_ id: String) -> PluginInstall.Record?
    func writeRecord(_ id: String, _ record: PluginInstall.Record)
    /// Stops its service and waits; false when it did not end in time.
    func stopService(_ id: String) async -> Bool
    /// Reloads the plugins; whether `id` loaded.
    func reload(_ id: String) -> Bool
    func setNewSwitchesOff(_ id: String)
    /// Shows what the verified plugin asks for (`PluginInstall.declarations`); true to go ahead.
    func confirm(_ tool: ToolPlugin) async -> Bool
    func move(_ from: URL, to: URL) throws
    func trash(_ url: URL)
}
