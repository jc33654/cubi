import Foundation
import Observation
import CubiKit

/// Built-in plugins plus manifests from ~/Library/Application Support/cubi/plugins/<id>/manifest.json.
/// A manifest with `"kind": "tool"` is a tool plugin (an HTML panel); anything else is an agent.
/// Agents are off by default except Claude Code (a disabled agent's events are dropped); tools are
/// on by default, since they only run when the user opens them.
@MainActor
@Observable
final class PluginRegistry {
    static let enabledKey = "enabledPlugins"
    static var pluginsDirectory: URL {
        CubiPaths.home.appendingPathComponent("Library/Application Support/cubi/plugins")
    }

    private(set) var plugins: [any AgentPlugin] = []
    private(set) var tools: [ToolPlugin] = []
    /// Why a folder's manifest was refused, by folder name.
    private(set) var loadErrors: [String: String] = [:]
    /// Keys no parser reads in a manifest that did load (likely typos), by folder name.
    private(set) var loadWarnings: [String: [String]] = [:]
    /// What `PluginServices` last said about each plugin's background service, for the settings page.
    var serviceStatus: [String: PluginServices.Status] = [:]
    /// Called after a reload and when a switch changes; `PluginServices` starts and stops services on it.
    @ObservationIgnored var onChange: (() -> Void)?
    /// Set by the app once they exist, for removing a plugin from the settings page.
    @ObservationIgnored weak var services: PluginServices?
    @ObservationIgnored weak var panels: ToolPanels?
    /// Plugins an install or a removal is working on: one at a time per plugin, a second one is refused as busy
    /// (it would put back a folder just removed, or let a service out of `removing` the first one is stopping).
    /// Observed: the settings page greys out a card's 開啟 and 移除… while it is being installed.
    private(set) var operating: Set<String> = []
    /// Takes `id` for an install or a removal; false when one is already on it.
    func beginOperation(_ id: String) -> Bool { operating.insert(id).inserted }
    func endOperation(_ id: String) { operating.remove(id) }
    /// Where the switches live: `.standard` in the app; a suite of their own in tests.
    @ObservationIgnored private let defaults: UserDefaults
    /// The folder plugins load from: `pluginsDirectory` in the app; a scratch one in tests.
    @ObservationIgnored let directory: URL

    init(defaults: UserDefaults = .standard, directory: URL = PluginRegistry.pluginsDirectory) {
        self.defaults = defaults
        self.directory = directory
        enabled = defaults.dictionary(forKey: Self.enabledKey) as? [String: Bool] ?? [:]
        servicesOn = defaults.dictionary(forKey: Self.servicesKey) as? [String: Bool] ?? [:]
        reload()
    }

    func reload() {
        var list: [any AgentPlugin] = [ClaudeCodePlugin()]
        var toolList: [ToolPlugin] = []
        var errors: [String: String] = [:]
        var warnings: [String: [String]] = [:]
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let dirs = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for dir in dirs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let folder = dir.lastPathComponent
            guard fm.fileExists(atPath: dir.appendingPathComponent("manifest.json").path) else { continue }
            do {
                let loaded = try PluginManifest.load(directory: dir, home: CubiPaths.home.path)
                // One namespace for both kinds: the id is also what the menu, the defaults and the relay
                // key off. Folder names are ids, so only a folder named after a built-in can clash.
                let id = loaded.plugin.id
                if list.contains(where: { $0.id == id }) || toolList.contains(where: { $0.id == id }) {
                    errors[folder] = "id「\(id)」已存在"
                    continue
                }
                switch loaded.plugin {
                case .tool(let tool): toolList.append(tool)
                case .agent(let agent): list.append(agent)
                }
                if !loaded.warnings.isEmpty { warnings[folder] = loaded.warnings }
            } catch {
                errors[folder] = (error as? LocalizedError)?.errorDescription ?? "\(error)"
            }
        }
        plugins = list
        tools = toolList
        loadErrors = errors
        loadWarnings = warnings
        let names = list.map { "\($0.id)\(isEnabled($0.id) ? "" : "(off)")" } + toolList.map { "\($0.id)(tool\(isEnabled($0.id) ? "" : ", off"))" }
        CubiLog.write("plugins: \(names.joined(separator: ", "))")
        for (folder, why) in errors.sorted(by: { $0.key < $1.key }) { CubiLog.write("plugin \(folder) rejected: \(why)") }
        for (folder, list) in warnings.sorted(by: { $0.key < $1.key }) { CubiLog.write("plugin \(folder) warning: \(list.joined(separator: "；"))") }
        onChange?()
    }

    func plugin(for agent: String) -> (any AgentPlugin)? {
        plugins.first { $0.id == agent }
    }

    /// The user's switches, kept here (not only in UserDefaults) so views reading `isEnabled` redraw.
    private var enabled: [String: Bool]

    func isEnabled(_ id: String) -> Bool {
        enabled[id] ?? (id == ClaudeCodePlugin.agentID || tools.contains { $0.id == id })
    }

    func setEnabled(_ id: String, _ on: Bool) {
        enabled[id] = on
        defaults.set(enabled, forKey: Self.enabledKey)
        CubiLog.write("plugin \(id) \(on ? "enabled" : "disabled")")
        // Observers key off `plugins`; nudge them.
        plugins = plugins
        onChange?()
    }

    // MARK: Background services

    static let servicesKey = "enabledServices"
    /// Off unless the user turns it on: a service runs all the time and may listen on the network.
    private var servicesOn: [String: Bool]

    func isServiceOn(_ id: String) -> Bool { servicesOn[id] ?? false }

    func setServiceOn(_ id: String, _ on: Bool) {
        servicesOn[id] = on
        defaults.set(servicesOn, forKey: Self.servicesKey)
        CubiLog.write("plugin \(id) service \(on ? "on" : "off")")
        onChange?()
    }

    /// Removing a plugin: both of its switches go, so a plugin installed again under the same id starts
    /// with its service off (the default) instead of inheriting "on"; and so does Cubi's record of what it
    /// installed, which describes the folder that just went to the trash.
    func clearSwitches(_ id: String) {
        enabled[id] = nil
        servicesOn[id] = nil
        defaults.set(enabled, forKey: Self.enabledKey)
        defaults.set(servicesOn, forKey: Self.servicesKey)
        setInstallRecord(id, nil)
        CubiLog.write("plugin \(id) switches and install record cleared")
        plugins = plugins
        onChange?()
    }

    /// A plugin installed from the catalog for the first time: off, both switches, until the user turns it on.
    func setNewSwitchesOff(_ id: String) {
        enabled[id] = false
        servicesOn[id] = false
        defaults.set(enabled, forKey: Self.enabledKey)
        defaults.set(servicesOn, forKey: Self.servicesKey)
        CubiLog.write("plugin \(id) installed with its switches off")
        plugins = plugins
        onChange?()
    }

    // MARK: What Cubi installed

    static let installedKey = "installedPlugins"

    /// What Cubi installed as `id` from its catalog (PluginInstall.Record); nil when it did not, or forgot.
    func installRecord(_ id: String) -> PluginInstall.Record? {
        guard let fields = (defaults.dictionary(forKey: Self.installedKey) as? [String: [String: String]])?[id],
              let version = fields["version"], let zip = fields["zipSHA256"], let tree = fields["treeSHA256"] else { return nil }
        return PluginInstall.Record(version: version, zipSHA256: zip, treeSHA256: tree)
    }

    func setInstallRecord(_ id: String, _ record: PluginInstall.Record?) {
        var all = defaults.dictionary(forKey: Self.installedKey) as? [String: [String: String]] ?? [:]
        all[id] = record.map { ["version": $0.version, "zipSHA256": $0.zipSHA256, "treeSHA256": $0.treeSHA256] }
        defaults.set(all, forKey: Self.installedKey)
    }

    // MARK: Secrets

    func secret(_ plugin: String, _ key: String) -> String? { Keychain.get(plugin: plugin, key: key) }

    /// Whether the keychain took it.
    func setSecret(_ plugin: String, _ key: String, _ value: String) -> Bool {
        value.isEmpty ? Keychain.remove(plugin: plugin, key: key) : Keychain.set(plugin: plugin, key: key, value: value)
    }
}
