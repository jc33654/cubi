import Foundation
import CubiKit

/// Settings → 插件 → 從 Cubi 安裝: each catalog plugin's latest release, what is installed, and an install
/// that stops to show the user what the verified plugin asks for. GitHub is asked only when the user asks
/// (檢查更新, 再查一次, an install): never by the page coming on screen. Owned by SettingsWindow for the app's
/// life, so what the last check found outlives the window, and is gone when Cubi quits; offline (no GitHub
/// at all) for `--render-settings`.
@MainActor
@Observable
final class PluginCatalogModel {
    enum Latest: Equatable { case notChecked, checking, found(PluginVersion), failed }
    enum Phase: Equatable {
        case idle
        case downloading(PluginVersion)
        case confirming(PluginVersion, ToolPlugin)
        case installing(PluginVersion)
    }
    enum Message: Equatable { case failure(String), success(String) }

    let registry: PluginRegistry
    let entries: [PluginCatalog.Entry]
    let offline: Bool
    private(set) var latest: [String: Latest] = [:]
    private(set) var installed: [String: PluginInstall.Installed] = [:]
    private(set) var phase: [String: Phase] = [:]
    private(set) var message: [String: Message] = [:]
    /// When the last check finished; nil until the user has asked for one in this run of Cubi.
    private(set) var checkedAt: Date?
    var isChecking: Bool { latest.values.contains(.checking) }

    @ObservationIgnored var tag: @Sendable (String) async -> String? = { await PluginInstall.latestTag(repo: $0) }
    @ObservationIgnored var fetch: (URL, Int) async -> Result<Data, PluginDownload.Failure> = { url, limit in
        await PluginDownload.fetch(url, limits: .init(bytes: limit, timeout: PluginDownload.Limits.standard.timeout))
    }
    @ObservationIgnored var trashItem: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    @ObservationIgnored var now: () -> Date = Date.init
    /// Whether the page is on screen: a confirmation is only ever asked of someone who can see it.
    @ObservationIgnored private var visible = false
    /// Confirmations waiting on the user, each answered (resumed) once: by the user, or as "no" when the page goes.
    @ObservationIgnored private var waiting: [String: CheckedContinuation<Bool, Never>] = [:]

    init(registry: PluginRegistry, entries: [PluginCatalog.Entry] = PluginCatalog.entries, offline: Bool = false) {
        self.registry = registry
        self.entries = entries
        self.offline = offline
    }

    /// The page came on screen: what is installed, read from this Mac. Nothing is asked of GitHub.
    func appeared() {
        visible = true
        readInstalled()
    }

    /// The page went (another page, the window closed): every confirmation still waiting is a "no".
    func disappeared() {
        visible = false
        for id in Array(waiting.keys) { answer(id, false) }
    }

    /// Asks GitHub for every catalog plugin's latest release at once: the user pressed 檢查更新 or 再查一次.
    /// Never offline, and not again while one is under way. Each one leaves a line in the log.
    func refresh() async {
        guard !offline, !entries.isEmpty, !isChecking else { return }
        CubiLog.write("catalog: check latest")
        for entry in entries { latest[entry.id] = .checking }
        let tag = self.tag
        let tags = await withTaskGroup(of: (String, String?).self) { group in
            for entry in entries { group.addTask { (entry.id, await tag(entry.repo)) } }
            var found: [String: String?] = [:]
            for await (id, tag) in group { found[id] = tag }
            return found
        }
        for entry in entries {
            latest[entry.id] = tags[entry.id].flatMap { $0.flatMap { PluginVersion(tag: $0) } }.map(Latest.found) ?? .failed
        }
        checkedAt = now()
        readInstalled()
    }

    /// Installs or updates `id` to the version the page shows, asking the user once it is verified.
    func install(_ id: String) async {
        guard let entry = entries.first(where: { $0.id == id }), case .found(let version) = latest[id] else { return }
        message[id] = nil
        phase[id] = .downloading(version)
        let ask: (ToolPlugin) async -> Bool = { [weak self] tool in await self?.ask(id, version, tool) ?? false }
        // The version shown is the one installed: no second look at GitHub between the page and the install.
        let effects = AppInstallEffects(registry: registry, services: registry.services, panels: registry.panels, ask: ask,
                                        tag: { _ in "v\(version)" }, fetch: fetch, trashItem: trashItem)
        let result = await registry.install(id, services: registry.services, panels: registry.panels, confirm: ask,
                                            catalog: entries, effects: effects)
        phase[id] = .idle
        readInstalled()
        switch result {
        case .success(let outcome):
            message[id] = .success(Self.successText(outcome.version, fresh: outcome.fresh))
        case .failure(.cancelled): message[id] = nil
        case .failure(let failure): message[id] = .failure(failure.text(repo: entry.repo))
        }
    }

    nonisolated static func successText(_ version: PluginVersion, fresh: Bool) -> String {
        fresh ? "已安裝 v\(version)。套件與背景服務都是關的，要用時到下面的卡片打開。" : "已更新到 v\(version)。"
    }

    /// The user's answer to the confirmation shown for `id`; a second answer finds nothing to resume.
    func answer(_ id: String, _ yes: Bool) {
        guard let continuation = waiting.removeValue(forKey: id) else { return }
        if yes, case .confirming(let version, _) = phase[id] { phase[id] = .installing(version) }
        continuation.resume(returning: yes)
    }

    private func ask(_ id: String, _ version: PluginVersion, _ tool: ToolPlugin) async -> Bool {
        guard visible, waiting[id] == nil else { return false }
        phase[id] = .confirming(version, tool)
        return await withCheckedContinuation { waiting[id] = $0 }
    }

    private func readInstalled() {
        for entry in entries {
            installed[entry.id] = PluginInstall.installed(entry.id, record: registry.installRecord(entry.id), paths: registry.installPaths)
        }
    }
}
