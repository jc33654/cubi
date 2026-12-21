import Foundation
import Testing
@testable import cubi
@testable import CubiKit

// A plugin being removed is never launched again: not by a restart its policy scheduled, not by a sync
// that comes while it is stopping. Real services (/bin/sh scripts in a scratch plugin folder that only
// count their starts, sleep and exit; no network), a scratch HOME for them, and a defaults suite of the
// tests' own: nothing here reads or writes UserDefaults.standard, the real plugins folder or Cubi.

@MainActor
final class Scratch {
    let root: URL
    let plugins: URL
    /// Fixed, not one per test: a suite's plist stays in the real ~/Library/Preferences after
    /// removePersistentDomain (UserDefaults does not follow HOME), so one name leaves at most one empty file.
    /// Each suite runs serialized and passes a name of its own, so one name is never shared by two tests at once.
    let suiteName: String
    let defaults: UserDefaults
    let registry: PluginRegistry
    let services: PluginServices

    /// One tool plugin `svc` whose service runs `script` in its folder.
    init(script: String, suite: String = "cc.dotdot.cubi.tests.app") throws {
        suiteName = suite
        let fm = FileManager.default
        root = fm.temporaryDirectory.appendingPathComponent("app-tests-" + UUID().uuidString)
        plugins = root.appendingPathComponent("plugins")
        let folder = plugins.appendingPathComponent("svc")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("home"), withIntermediateDirectories: true)
        try Data("<!doctype html>".utf8).write(to: folder.appendingPathComponent("index.html"))
        let sh = folder.appendingPathComponent("svc.sh")
        try Data(("#!/bin/sh\necho run >> runs\n" + script + "\n").utf8).write(to: sh)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sh.path)
        let manifest = """
        {"schema": 1, "kind": "tool", "id": "svc", "name": "Svc",
         "panel": {"file": "index.html"},
         "commands": {"date": {"run": ["/bin/date"]}},
         "service": {"run": ["$plugin/svc.sh"], "events": ["log"]}}
        """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("manifest.json"))

        defaults = try #require(UserDefaults(suiteName: suiteName))
        // What a test process that crashed before its cleanUp left in this suite (defaults outlive the process):
        // the next run starts from nothing.
        defaults.removePersistentDomain(forName: suiteName)
        registry = PluginRegistry(defaults: defaults, directory: plugins)
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = root.appendingPathComponent("home").path
        services = PluginServices(registry: registry, notice: { _, _ in }, present: { _, _ in nil },
                                  restartDelay: { _ in .milliseconds(50) }, environment: env)
        registry.setServiceOn("svc", true)
    }

    /// How many times the service has started.
    var runs: Int {
        let text = (try? String(contentsOf: plugins.appendingPathComponent("svc/runs"), encoding: .utf8)) ?? ""
        return text.split(separator: "\n").count
    }

    func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(condition())
    }

    /// The app's removal effects with the keychain and the trash kept in the scratch folder.
    var effects: AppRemovalEffects {
        let trash = root.appendingPathComponent("trash")
        return AppRemovalEffects(registry: registry, services: services, accounts: { [] }, removeAccount: { _ in true },
                                 trashItem: { url in
                                     try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
                                     try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(UUID().uuidString))
                                 })
    }

    func cleanUp() {
        services.stopAll()
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }
}

@MainActor
@Suite(.serialized)
struct PluginServicesRemovalTests {
    /// The restart a failure scheduled does not happen once the plugin is being removed.
    @Test func aScheduledRestartDoesNotHappenDuringARemoval() async throws {
        let s = try Scratch(script: "exit 1")
        defer { s.cleanUp() }
        #expect(s.registry.tools.map(\.id) == ["svc"], "\(s.registry.loadErrors)")
        s.services.sync()
        try await s.waitFor { s.runs >= 1 }

        #expect(await s.services.stopAndWait("svc"))
        let runs = s.runs
        // Several restart delays (50 ms here) pass: no new start, no entry.
        try await Task.sleep(for: .milliseconds(400))
        #expect(s.runs == runs)
        #expect(s.services.entries["svc"] == nil)
    }

    /// A sync that comes while the service is stopping (its switch still on) does not have it launched
    /// again when it ends.
    @Test func aSyncWhileStoppingDoesNotRelaunchIt() async throws {
        // Ends half a second after its stdin closes (stop's first step), so the sync lands while it stops.
        let s = try Scratch(script: "while read l; do :; done\nsleep 0.5\nexit 0")
        defer { s.cleanUp() }
        s.services.sync()
        try await s.waitFor { s.runs == 1 }

        async let stopped = s.services.stopAndWait("svc")
        try await Task.sleep(for: .milliseconds(100))
        #expect(s.services.entries["svc"]?.stopping == true)
        s.services.sync()
        #expect(await stopped)
        try await Task.sleep(for: .milliseconds(400))
        #expect(s.runs == 1)
        #expect(s.services.entries["svc"] == nil)
    }

    /// The whole removal through the registry: the running service stops, both switches and the install
    /// record leave the defaults (a reinstall starts with its service off), the folder goes, nothing starts it again.
    @Test func removingStopsTheServiceClearsBothSwitchesAndTakesTheFolder() async throws {
        let s = try Scratch(script: "while read l; do :; done\nexit 0")
        defer { s.cleanUp() }
        s.registry.setEnabled("svc", true)
        s.services.sync()
        try await s.waitFor { s.runs == 1 }
        #expect((s.defaults.dictionary(forKey: PluginRegistry.servicesKey) as? [String: Bool])?["svc"] == true)
        s.registry.setInstallRecord("svc", .init(version: "0.1.0", zipSHA256: "z", treeSHA256: "t"))

        let result = await s.registry.remove("svc", deleteData: false, services: s.services, panels: nil, effects: s.effects)
        guard case .success(let outcome) = result else { Issue.record("refused: \(result)"); return }
        #expect(outcome.done == [.serviceStopped, .settingsCleared, .folderTrashed] && outcome.failed == nil)
        #expect((s.defaults.dictionary(forKey: PluginRegistry.servicesKey) as? [String: Bool])?["svc"] == nil)
        #expect((s.defaults.dictionary(forKey: PluginRegistry.enabledKey) as? [String: Bool])?["svc"] == nil)
        #expect(s.registry.installRecord("svc") == nil)
        #expect((s.defaults.dictionary(forKey: PluginRegistry.installedKey) as? [String: [String: String]])?["svc"] == nil)
        #expect(s.registry.tools.isEmpty && !s.registry.isServiceOn("svc"))
        #expect(!FileManager.default.fileExists(atPath: s.plugins.appendingPathComponent("svc").path))
        s.services.sync()
        try await Task.sleep(for: .milliseconds(300))
        #expect(s.services.entries["svc"] == nil)
    }

    /// A command of the plugin still running: refused before anything is touched.
    @Test func aRunningCommandRefusesTheRemoval() async throws {
        let s = try Scratch(script: "exit 0")
        defer { s.cleanUp() }
        let folder = try #require(s.registry.tools.first).directory
        ToolRunner.running.begin(folder)
        defer { ToolRunner.running.end(folder) }
        let result = await s.registry.remove("svc", deleteData: false, services: s.services, panels: nil, effects: s.effects)
        #expect(result == .failure(.busy))
        #expect(s.registry.isServiceOn("svc") && s.registry.tools.map(\.id) == ["svc"])
    }
}
