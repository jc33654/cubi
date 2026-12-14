import Foundation
import CubiKit

/// Removing a plugin from the settings page: PluginRemoval's rules (CubiKit) with the app's effects.
/// The keychain and the trash come in as closures so the app's tests reach neither.
@MainActor
struct AppRemovalEffects: PluginRemovalEffects {
    let registry: PluginRegistry
    let services: PluginServices?
    var accounts: () -> [String] = { Keychain.accounts() }
    var removeAccount: (String) -> Bool = { Keychain.remove(account: $0) }
    var trashItem: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    func stopService(_ id: String) async -> Bool { await services?.stopAndWait(id) ?? true }
    func clearSwitches(_ id: String) { registry.clearSwitches(id) }
    func secretAccounts() -> [String] { accounts() }
    func removeSecret(_ account: String) -> Bool { removeAccount(account) }
    func trash(_ url: URL) throws { try trashItem(url) }
}

extension PluginRegistry {
    /// What the removal needs to know about `id`. A folder whose manifest did not load can be removed
    /// too: it has no service and no hooks to account for.
    func removalSubject(_ id: String, panels: ToolPanels?) -> PluginRemoval.Subject {
        let tool = tools.first { $0.id == id }
        let agent = plugins.first { $0.id == id }
        var hooks = false
        if let agent, agent.id != ClaudeCodePlugin.agentID {
            // Unreadable settings count as installed: removing must not leave hooks pointing at nothing.
            do { hooks = try HookSetup.uninstallPreview(plugin: agent) != nil } catch { hooks = true }
        }
        return PluginRemoval.Subject(
            id: id,
            isBuiltIn: id == ClaudeCodePlugin.agentID,
            hasService: tool?.service != nil,
            serviceExecutable: tool?.serviceInvocation.map { URL(fileURLWithPath: $0.executable).lastPathComponent },
            hooksInstalled: hooks,
            busy: isBusy(id, panels: panels))
    }

    /// For the settings page, when removing or installing is refused as busy. Panel commands have no time limit.
    nonisolated static let busyText = "它的面板開著、還有指令在跑，或正在安裝或移除：先關掉面板，等它們結束再試。"

    /// A panel of it open or a command of it running: neither removed nor replaced.
    func isBusy(_ id: String, panels: ToolPanels?) -> Bool {
        let folder = tools.first { $0.id == id }?.directory ?? directory.appendingPathComponent(id).path
        return (panels?.isOpen(id) ?? false) || ToolRunner.running.any(in: folder)
    }

    /// Removes `id` (see PluginRemoval for the order and what is kept), then reloads.
    func remove(_ id: String, deleteData: Bool, services: PluginServices?, panels: ToolPanels?,
                effects: AppRemovalEffects? = nil) async -> Result<PluginRemoval.Outcome, PluginRemoval.Refusal> {
        guard beginOperation(id) else {
            CubiLog.write("plugin \(id) not removed: an install or removal of it is under way")
            return .failure(.busy)
        }
        defer {
            endOperation(id)
            services?.finishRemoving(id)
        }
        let result = await PluginRemoval.run(removalSubject(id, panels: panels), deleteData: deleteData,
                                             pluginsDirectory: directory, supportDirectory: directory.deletingLastPathComponent(),
                                             effects: effects ?? AppRemovalEffects(registry: self, services: services))
        switch result {
        case .failure(let refusal): CubiLog.write("plugin \(id) not removed: \(refusal)")
        case .success(let outcome):
            CubiLog.write("plugin \(id) removed: \(outcome.done)\(outcome.failed.map { ", stopped at \($0.step)" } ?? "")")
        }
        reload()
        return result
    }
}

extension PluginRemoval.Refusal {
    /// For the settings page.
    var text: String {
        switch self {
        case .builtIn: "內建的套件不能移除。"
        case .badID: "這個套件的 id 不是 Cubi 能安全處理的名稱，請到 plugins 資料夾自己移除。"
        case .hooksInstalled: "它的 hooks 還裝在 agent 的設定裡：先在這張卡片按「移除」拿掉 hooks，再移除套件。"
        case .busy: PluginRegistry.busyText
        case .unsafePluginsDirectory: "plugins 資料夾是連結或不存在，Cubi 不動它。"
        case .unsafeFolder: "套件資料夾是連結、不存在，或不在 plugins 資料夾底下，Cubi 不動它。"
        }
    }
}
