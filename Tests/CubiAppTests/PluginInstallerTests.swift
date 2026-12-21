import CryptoKit
import Foundation
import Testing
@testable import cubi
@testable import CubiKit

// Installing through the app's effects with a real service (Scratch: a /bin/sh plugin that counts its starts,
// a scratch HOME, a defaults suite of this file's own). The release is a real zip (ditto, as build.sh packs
// it) of that plugin, signed with a key made here and handed in through `catalog:`; the network and the
// trash are closures. Nothing here reads or writes UserDefaults.standard, the real plugins folder or Cubi.

private let suite = "cc.dotdot.cubi.tests.app-install"

@MainActor
private final class Release {
    let version: String
    let key = Curve25519.Signing.PrivateKey()
    let entry: PluginCatalog.Entry
    var files: [String: Data] = [:]
    var fetches = 0

    /// `svc` as Scratch made it (without its `runs`), plus a VERSION file.
    init(_ s: Scratch, version: String) throws {
        self.version = version
        entry = PluginCatalog.Entry(id: "svc", name: "Svc", repo: "test/svc", asset: "svc.zip",
                                    publicKey: key.publicKey.rawRepresentation, minimumVersion: PluginVersion("0.1.0")!)
        let fm = FileManager.default
        let src = s.root.appendingPathComponent("src-\(version)/svc")
        try fm.createDirectory(at: src.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: s.plugins.appendingPathComponent("svc"), to: src)
        try? fm.removeItem(at: src.appendingPathComponent("runs"))
        try Data(version.utf8).write(to: src.appendingPathComponent("VERSION"))
        let zipURL = src.deletingLastPathComponent().appendingPathComponent("svc.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--norsrc", "--noextattr", "--noqtn", "--noacl", "--keepParent", src.path, zipURL.path]
        try ditto.run(); ditto.waitUntilExit()
        let zip = try Data(contentsOf: zipURL)
        let statement = PluginCatalog.statement(id: "svc", version: PluginVersion(version)!, sha256: PluginCatalog.sha256Hex(zip))
        let base = "https://github.com/test/svc/releases/download/v\(version)/svc.zip"
        files = [base: zip, base + ".sig": Data(try key.signature(for: statement).base64EncodedString().utf8)]
    }

    func effects(_ s: Scratch) -> AppInstallEffects {
        AppInstallEffects(registry: s.registry, services: s.services, panels: nil, ask: { _ in true },
                          tag: { [version] _ in "v\(version)" },
                          fetch: { [self] url, _ in
                              fetches += 1
                              return files[url.absoluteString].map { .success($0) } ?? .failure(.status(404))
                          },
                          trashItem: { try s.trashForTests($0) })
    }
}

/// Holds a download until the test opens it.
@MainActor
private final class Gate {
    var open = false
    var waiting = false
}

extension Scratch {
    /// Into `<root>/trash`, not the user's.
    func trashForTests(_ url: URL) throws {
        let trash = root.appendingPathComponent("trash")
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(UUID().uuidString))
    }

    var installedVersion: String? {
        try? String(contentsOf: plugins.appendingPathComponent("svc/VERSION"), encoding: .utf8)
    }

    var stages: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).filter { $0.hasPrefix(".install-") }
    }
}

@MainActor
@Suite(.serialized)
struct PluginInstallerTests {
    /// The stop before the swap keeps the service from launching; once the update is in, a service that
    /// was on starts again, from the new folder.
    @Test func anUpdateOfAPluginWhoseServiceIsOnStartsItAgain() async throws {
        let s = try Scratch(script: "while read l; do :; done\nexit 0", suite: suite)
        defer { s.cleanUp() }
        let release = try Release(s, version: "0.2.0")
        s.services.sync()
        try await s.waitFor { s.runs == 1 }

        let result = await s.registry.install("svc", services: s.services, panels: nil, confirm: { _ in true }, catalog: [release.entry], effects: release.effects(s))
        #expect(result == .success(.init(version: PluginVersion("0.2.0")!, fresh: false)))
        #expect(s.installedVersion == "0.2.0")
        #expect(s.registry.isServiceOn("svc") && s.registry.isEnabled("svc"))
        #expect(s.registry.installRecord("svc")?.version == "0.2.0")
        #expect(s.stages.isEmpty)
        // The new folder has no `runs` until its service starts.
        try await s.waitFor { s.runs == 1 && s.services.entries["svc"] != nil }
    }

    /// A test process that crashed after an install and before its cleanUp left that install's record in this
    /// suite (the same version, its own zip), and its switches: the next Scratch starts without them, and the
    /// same update goes in. The switch is read once, when the registry is made: the suite is emptied before.
    @Test func aRecordACrashedRunLeftDoesNotReachTheNextScratch() async throws {
        let leftover = try #require(UserDefaults(suiteName: suite))
        leftover.set(["svc": ["version": "0.2.0", "zipSHA256": String(repeating: "0", count: 64), "treeSHA256": String(repeating: "0", count: 64)]],
                     forKey: PluginRegistry.installedKey)
        leftover.set(["svc": false], forKey: PluginRegistry.enabledKey)
        let s = try Scratch(script: "while read l; do :; done\nexit 0", suite: suite)
        defer { s.cleanUp() }
        #expect(s.registry.installRecord("svc") == nil)
        #expect(s.registry.isEnabled("svc"))
        let release = try Release(s, version: "0.2.0")

        let result = await s.registry.install("svc", services: s.services, panels: nil, confirm: { _ in true }, catalog: [release.entry], effects: release.effects(s))
        #expect(result == .success(.init(version: PluginVersion("0.2.0")!, fresh: false)))
        #expect(s.installedVersion == "0.2.0")
    }

    /// A first install lands with both switches off, whatever a copy thrown away outside Cubi left "on",
    /// and nothing starts it.
    @Test func aFreshInstallLandsWithBothSwitchesOffAndDoesNotStart() async throws {
        let s = try Scratch(script: "while read l; do :; done\nexit 0", suite: suite)
        defer { s.cleanUp() }
        let release = try Release(s, version: "0.2.0")
        try FileManager.default.removeItem(at: s.plugins.appendingPathComponent("svc"))
        s.registry.reload()
        #expect(s.registry.isServiceOn("svc"))

        let result = await s.registry.install("svc", services: s.services, panels: nil, confirm: { _ in true }, catalog: [release.entry], effects: release.effects(s))
        #expect(result == .success(.init(version: PluginVersion("0.2.0")!, fresh: true)))
        #expect(!s.registry.isServiceOn("svc") && !s.registry.isEnabled("svc"))
        #expect(s.registry.tools.map(\.id) == ["svc"])
        try await Task.sleep(for: .milliseconds(300))
        #expect(s.runs == 0 && s.services.entries["svc"] == nil)
    }

    /// A command of the plugin still running: refused before anything is downloaded.
    @Test func aRunningCommandRefusesTheUpdate() async throws {
        let s = try Scratch(script: "exit 0", suite: suite)
        defer { s.cleanUp() }
        let release = try Release(s, version: "0.2.0")
        let folder = try #require(s.registry.tools.first).directory
        ToolRunner.running.begin(folder)
        defer { ToolRunner.running.end(folder) }
        let result = await s.registry.install("svc", services: s.services, panels: nil, confirm: { _ in true }, catalog: [release.entry], effects: release.effects(s))
        #expect(result == .failure(.busy))
        #expect(release.fetches == 0 && s.installedVersion == nil)
    }

    /// A removal while an install of the same plugin waits on its download is refused; the install then
    /// finishes as the update it is, instead of putting back a folder just removed.
    @Test func aRemovalDuringAnInstallIsRefusedAndTheInstallFinishes() async throws {
        let s = try Scratch(script: "while read l; do :; done\nexit 0", suite: suite)
        defer { s.cleanUp() }
        let release = try Release(s, version: "0.2.0")
        s.services.sync()
        try await s.waitFor { s.runs == 1 }
        let gate = Gate()
        var effects = release.effects(s)
        let fetch = effects.fetch
        effects.fetch = { url, limit in
            gate.waiting = true
            while !gate.open { try? await Task.sleep(for: .milliseconds(10)) }
            return await fetch(url, limit)
        }
        let install = Task { await s.registry.install("svc", services: s.services, panels: nil, confirm: { _ in true }, catalog: [release.entry], effects: effects) }
        try await s.waitFor { gate.waiting }

        let removed = await s.registry.remove("svc", deleteData: false, services: s.services, panels: nil, effects: s.effects)
        #expect(removed == .failure(.busy))
        #expect(FileManager.default.fileExists(atPath: s.plugins.appendingPathComponent("svc").path))
        gate.open = true
        #expect(await install.value == .success(.init(version: PluginVersion("0.2.0")!, fresh: false)))
        #expect(s.installedVersion == "0.2.0" && s.registry.isServiceOn("svc"))
        try await s.waitFor { s.runs == 1 && s.services.entries["svc"] != nil }
    }

    /// A second install while the first waits for the service to stop is refused before it touches anything:
    /// the service is not let out to start again, and the first install goes through.
    @Test func aSecondInstallDuringTheFirstsStopIsRefused() async throws {
        // Closing stdin does not end it (stop's SIGTERM, 2 s later, does), so the first install waits.
        let s = try Scratch(script: "trap '' HUP\nwhile :; do sleep 0.1; done", suite: suite)
        defer { s.cleanUp() }
        let release = try Release(s, version: "0.2.0")
        s.services.sync()
        try await s.waitFor { s.runs == 1 && s.services.entries["svc"] != nil }
        let first = Task { await s.registry.install("svc", services: s.services, panels: nil, confirm: { _ in true }, catalog: [release.entry], effects: release.effects(s)) }
        try await s.waitFor { s.services.entries["svc"]?.stopping == true }

        var second = release.effects(s)
        second.tag = { _ in nil }
        #expect(await s.registry.install("svc", services: s.services, panels: nil, confirm: { _ in true }, catalog: [release.entry], effects: second) == .failure(.busy))
        #expect(s.runs == 1)
        #expect(await first.value == .success(.init(version: PluginVersion("0.2.0")!, fresh: false)))
        #expect(s.installedVersion == "0.2.0")
    }

    /// A leftover whose plugin folder is gone puts `previous` back; one whose plugin is in place goes to the
    /// trash without touching it.
    @Test func leftoversPutAMissingPluginBackAndOtherwiseGoToTheTrash() throws {
        let s = try Scratch(script: "exit 0", suite: suite)
        defer { s.cleanUp() }
        let fm = FileManager.default
        let target = s.plugins.appendingPathComponent("svc")
        func leftover(_ name: String) throws {
            let stage = s.root.appendingPathComponent(name)
            try fm.createDirectory(at: stage.appendingPathComponent("unpacked/svc"), withIntermediateDirectories: true)
            try fm.copyItem(at: target, to: stage.appendingPathComponent("previous"))
        }
        try Data("old".utf8).write(to: target.appendingPathComponent("VERSION"))
        try leftover(".install-A")
        try fm.removeItem(at: target)
        s.registry.reload()
        #expect(s.registry.tools.isEmpty)

        s.registry.recoverInterruptedInstalls(trash: s.trashForTests)
        #expect(s.installedVersion == "old" && s.registry.tools.map(\.id) == ["svc"])
        #expect(s.stages.isEmpty)

        try leftover(".install-B")
        try Data("new".utf8).write(to: target.appendingPathComponent("VERSION"))
        s.registry.recoverInterruptedInstalls(trash: s.trashForTests)
        #expect(s.installedVersion == "new")
        #expect(s.stages.isEmpty)
    }

    /// Failures a curl install could get around say so, with the catalog's repo; the others do not.
    @Test func onlyFailuresCurlCouldGetAroundPointToIt() {
        let curl = "curl … | bash 安裝：https://github.com/test/svc"
        #expect(PluginInstall.Failure.download(.failed).text(repo: "test/svc").contains(curl))
        // Where the file itself may be a replaced or re-tagged release, curl would install it just the same: not offered.
        for failure: PluginInstall.Failure in [.signature(.signatureMismatch), .signature(.belowMinimum(PluginVersion("0.1.0")!)), .unpack(.unreadable)] {
            #expect(!failure.text(repo: "test/svc").contains("curl"), "\(failure)")
        }
        #expect(PluginInstall.Failure.latestUnknown.text(repo: "test/svc").contains(curl))
        #expect(!PluginInstall.Failure.upToDate(PluginVersion("0.2.0")!).text(repo: "test/svc").contains("curl"))
    }
}
