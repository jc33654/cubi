import CryptoKit
import Foundation
import Testing
@testable import CubiKit

// The install flow on real folders in a temp directory: real zips (ditto, as the plugins' build.sh packs
// them), signed here with a key CryptoKit makes for the test and handed in through the catalog argument;
// the shipped catalog stays empty. Network, services and reload are a fake that records what it was asked.

@MainActor
final class Fake: PluginInstallEffects {
    var tags: [String] = []
    var tagCalls = 0
    var files: [String: Data] = [:]
    var downloads: [(String, Int)] = []
    var busy = false
    var records: [String: PluginInstall.Record] = [:]
    var serviceStops = true
    var reloadOK: () -> Bool = { true }
    var failMoveNumber: Int?
    var moves = 0
    var switchesOff: [String] = []
    var trashed: [URL] = []
    /// Where `trash` moves things; nil: they are deleted.
    var trashDir: URL?
    var confirmAnswer = true
    var confirmed: [ToolPlugin] = []
    /// What `isBusy` says from the first download on (a panel opened meanwhile).
    var busyAfterDownload = false
    /// In order: confirm, switchesOff, stop, reload.
    var calls: [String] = []

    func latestTag(repo: String) async -> String? {
        defer { tagCalls += 1 }
        return tags.isEmpty ? nil : tags[min(tagCalls, tags.count - 1)]
    }
    func download(_ url: URL, limit: Int) async -> Result<Data, PluginDownload.Failure> {
        downloads.append((url.absoluteString, limit))
        if busyAfterDownload { busy = true }
        return files[url.absoluteString].map { .success($0) } ?? .failure(.status(404))
    }
    func isBusy(_ id: String) -> Bool { busy }
    func record(_ id: String) -> PluginInstall.Record? { records[id] }
    func writeRecord(_ id: String, _ record: PluginInstall.Record) { records[id] = record }
    func stopService(_ id: String) async -> Bool { calls.append("stop"); return serviceStops }
    func reload(_ id: String) -> Bool { calls.append("reload"); return reloadOK() }
    func setNewSwitchesOff(_ id: String) { calls.append("switchesOff"); switchesOff.append(id) }
    func confirm(_ tool: ToolPlugin) async -> Bool { calls.append("confirm"); confirmed.append(tool); return confirmAnswer }
    func move(_ from: URL, to: URL) throws {
        moves += 1
        if moves == failMoveNumber { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.moveItem(at: from, to: to)
    }
    func trash(_ url: URL) {
        trashed.append(url)
        if let trashDir {
            try? FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
            try? FileManager.default.moveItem(at: url, to: trashDir.appendingPathComponent(UUID().uuidString))
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

struct Rig {
    let root: URL
    let paths: PluginInstall.Paths
    let key = Curve25519.Signing.PrivateKey()
    let entry: PluginCatalog.Entry

    init() throws {
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("install-" + UUID().uuidString)
        root = URL(fileURLWithPath: DirectoryGuard.realPath({ try? FileManager.default.createDirectory(at: made, withIntermediateDirectories: true); return made.path }()) ?? made.path)
        let support = root.appendingPathComponent("home/Library/Application Support/cubi")
        try FileManager.default.createDirectory(at: support.appendingPathComponent("plugins"), withIntermediateDirectories: true)
        paths = .init(plugins: support.appendingPathComponent("plugins"), support: support, home: root.appendingPathComponent("home").path)
        entry = PluginCatalog.Entry(id: "lan-nudge", name: "LAN Nudge", repo: "jc33654/cubi-lan-nudge", asset: "lan-nudge.zip",
                                    publicKey: key.publicKey.rawRepresentation, minimumVersion: PluginVersion("0.1.0")!)
    }

    func url(_ version: String, sig: Bool = false) -> String {
        "https://github.com/jc33654/cubi-lan-nudge/releases/download/v\(version)/lan-nudge.zip" + (sig ? ".sig" : "")
    }

    /// A release: its zip (manifest id `manifestID`, a file saying the version) and its signature, served by `fake`.
    @MainActor
    func publish(_ version: String, on fake: Fake, manifestID: String = "lan-nudge", signer: Curve25519.Signing.PrivateKey? = nil,
                 page: String = "<!doctype html>", manifest: String? = nil) throws {
        let stage = root.appendingPathComponent("build-" + UUID().uuidString + "/lan-nudge")
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        let defaultManifest = #"{"schema": 1, "kind": "tool", "id": "\#(manifestID)", "name": "LAN Nudge", "panel": {"file": "index.html"}, "commands": {"date": {"run": ["/bin/date"]}}}"#
        try Data((manifest ?? defaultManifest).utf8).write(to: stage.appendingPathComponent("manifest.json"))
        try Data(page.utf8).write(to: stage.appendingPathComponent("index.html"))
        try Data(version.utf8).write(to: stage.appendingPathComponent("VERSION"))
        let zipURL = stage.deletingLastPathComponent().appendingPathComponent("lan-nudge.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--norsrc", "--noextattr", "--noqtn", "--noacl", "--keepParent", stage.path, zipURL.path]
        try ditto.run(); ditto.waitUntilExit()
        let zip = try Data(contentsOf: zipURL)
        let statement = PluginCatalog.statement(id: "lan-nudge", version: PluginVersion(version)!, sha256: PluginCatalog.sha256Hex(zip))
        fake.files[url(version)] = zip
        fake.files[url(version, sig: true)] = Data(try (signer ?? key).signature(for: statement).base64EncodedString().utf8)
    }

    var target: URL { paths.plugins.appendingPathComponent("lan-nudge") }
    func installedVersion() -> String? { try? String(contentsOf: target.appendingPathComponent("VERSION"), encoding: .utf8) }
    func stages() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: paths.support.path)) ?? []).filter { $0.hasPrefix(".install-") } }
    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

@MainActor @Test func onlyACatalogIdIsInstalledAndTheDefaultCatalogIsTheShippedOne() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    fake.tags = ["v0.1.2"]
    for catalog in [[], [r.entry]] {
        let id = catalog.isEmpty ? "lan-nudge" : "sprint"
        #expect(await PluginInstall.install(id, catalog: catalog, paths: r.paths, effects: fake) == .failure(.notInCatalog))
    }
    #expect(await PluginInstall.install("not-in-the-catalog", paths: r.paths, effects: fake) == .failure(.notInCatalog))
    #expect(fake.tagCalls == 0 && fake.downloads.isEmpty)
    // No `catalog:` is the shipped one: lan-nudge is in it, so its release is asked for (this fake serves none).
    #expect(await PluginInstall.install("lan-nudge", paths: r.paths, effects: fake) == .failure(.download(.status(404))))
    #expect(fake.tagCalls == 1 && fake.downloads.map { $0.0 } == [r.url("0.1.2")])
}

@MainActor @Test func aFreshInstallVerifiesUnpacksSwitchesOffAndRecordsTheVersionItVerified() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    fake.tags = ["v0.1.2", "v9.9.9"]   // a second read would see another version: there must be none
    try r.publish("0.1.2", on: fake)
    let result = await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake)
    #expect(result == .success(.init(version: PluginVersion("0.1.2")!, fresh: true)))
    #expect(fake.tagCalls == 1)
    #expect(fake.downloads.map(\.0) == [r.url("0.1.2"), r.url("0.1.2", sig: true)])
    #expect(fake.downloads.map(\.1) == [PluginDownload.Limits.standard.bytes, 1024])
    #expect(r.installedVersion() == "0.1.2" && fake.switchesOff == ["lan-nudge"])
    // Off after the user said yes, before anything is stopped, moved or reloaded: a reload starts services by their switches.
    #expect(Array(fake.calls.prefix(3)) == ["confirm", "switchesOff", "stop"] && fake.calls.contains("reload"))
    let record = try #require(fake.records["lan-nudge"])
    #expect(record.version == "0.1.2" && record.treeSHA256 == PluginInstall.treeSHA256(r.target))
    #expect(PluginInstall.installed("lan-nudge", record: record, paths: r.paths) == .current(PluginVersion("0.1.2")!))
    #expect(r.stages().isEmpty)
}

@MainActor @Test func theSameVersionIsUpToDateAndAnOlderOneIsADowngrade() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    fake.tags = ["v0.2.0"]
    try r.publish("0.2.0", on: fake)
    _ = await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake)
    fake.downloads = []; fake.tagCalls = 0
    #expect(await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake) == .failure(.upToDate(PluginVersion("0.2.0")!)))
    fake.tags = ["v0.1.2"]; fake.tagCalls = 0
    #expect(await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake)
            == .failure(.downgrade(installed: PluginVersion("0.2.0")!, latest: PluginVersion("0.1.2")!)))
    #expect(fake.downloads.isEmpty && r.installedVersion() == "0.2.0")
}

@MainActor @Test func aPluginInstalledWithoutCubiIsUnknownAndReplacedKeepingItsSwitches() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    try r.publish("0.1.1", on: fake)
    fake.tags = ["v0.1.1"]
    _ = await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake)
    fake.records = [:]; fake.switchesOff = []; fake.calls = []; fake.tagCalls = 0   // as if put there by curl
    #expect(PluginInstall.installed("lan-nudge", record: nil, paths: r.paths) == .unknown)
    try r.publish("0.1.2", on: fake)
    fake.tags = ["v0.1.2"]
    #expect(await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake) == .success(.init(version: PluginVersion("0.1.2")!, fresh: false)))
    #expect(r.installedVersion() == "0.1.2" && fake.switchesOff.isEmpty && fake.records["lan-nudge"]?.version == "0.1.2")
    #expect(!fake.calls.contains("switchesOff"))
}

@MainActor @Test func aChangedFolderAtTheSameVersionWithAnotherZipIsRefused() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    fake.tags = ["v0.1.2"]
    try r.publish("0.1.2", on: fake)
    _ = await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake)
    try Data("edited".utf8).write(to: r.target.appendingPathComponent("index.html"))
    #expect(PluginInstall.installed("lan-nudge", record: fake.records["lan-nudge"], paths: r.paths) == .changed(PluginVersion("0.1.2")!))
    try r.publish("0.1.2", on: fake, page: "<!doctype html><!-- rebuilt -->")   // the same version, another zip
    fake.tagCalls = 0
    #expect(await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake) == .failure(.sameVersionDifferentFile))
    #expect(try String(contentsOf: r.target.appendingPathComponent("index.html"), encoding: .utf8) == "edited")
}

@MainActor @Test func whatFailsBeforeTheSwapLeavesTheInstalledPluginAlone() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    fake.tags = ["v0.1.1"]
    try r.publish("0.1.1", on: fake)
    _ = await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake)
    fake.tags = ["v0.1.2"]
    // Signed by another key.
    try r.publish("0.1.2", on: fake, signer: Curve25519.Signing.PrivateKey())
    fake.tagCalls = 0
    #expect(await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake) == .failure(.signature(.signatureMismatch)))
    // Its manifest names another plugin.
    try r.publish("0.1.2", on: fake, manifestID: "sprint")
    fake.tagCalls = 0
    let other = await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake)
    guard case .failure(.manifest(let why)) = other else { Issue.record("expected a manifest failure, got \(other)"); return }
    #expect(why.contains("sprint"))
    // Busy, and a tag that is no version.
    fake.busy = true
    #expect(await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake) == .failure(.busy))
    fake.busy = false; fake.tags = ["v0.01.2"]; fake.tagCalls = 0
    #expect(await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake) == .failure(.latestUnknown))
    #expect(r.installedVersion() == "0.1.1" && fake.records["lan-nudge"]?.version == "0.1.1" && r.stages().isEmpty)
}

/// The two moments a swap can fail: old moved aside but new not in yet, and new in but not loading.
@MainActor @Test func aFailedSwapPutsTheOldOneBack() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    for (failMove, reloadOK) in [(2, true), (nil, false)] as [(Int?, Bool)] {
        let fake = Fake()
        fake.tags = ["v0.1.1"]
        try r.publish("0.1.1", on: fake)
        try? FileManager.default.removeItem(at: r.target)
        _ = await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake)
        try r.publish("0.1.2", on: fake)
        fake.tags = ["v0.1.2"]; fake.tagCalls = 0; fake.moves = 0
        fake.failMoveNumber = failMove
        var reloads = 0
        fake.reloadOK = { reloads += 1; return reloadOK || reloads > 1 }
        let result = await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake)
        #expect(result == .failure(.replace(restored: true)), "failMove \(String(describing: failMove)) reload \(reloadOK)")
        #expect(r.installedVersion() == "0.1.1" && fake.records["lan-nudge"]?.version == "0.1.1")
        #expect(r.stages().isEmpty)
    }
}

@Test func treeHashesDoNotRunTogether() throws {
    let r = try Rig(); defer { r.cleanUp() }
    func tree(_ files: [String: String]) throws -> URL {
        let f = r.root.appendingPathComponent("tree-" + UUID().uuidString)
        for (path, text) in files {
            try FileManager.default.createDirectory(at: f.appendingPathComponent(path).deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: f.appendingPathComponent(path))
        }
        return f
    }
    // Joined without separators both would be "/abc".
    #expect(PluginInstall.treeSHA256(try tree(["a": "bc"])) != PluginInstall.treeSHA256(try tree(["ab": "c"])))
    #expect(PluginInstall.treeSHA256(try tree(["x/y": "1"])) == PluginInstall.treeSHA256(try tree(["x/y": "1"])))
}
