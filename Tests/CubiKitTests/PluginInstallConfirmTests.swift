import Foundation
import Testing
@testable import CubiKit

// The confirmation step (0.4 B2d): the user sees what the verified plugin asks for before anything is
// swapped; and what happens around it. Same real zips, test key and Fake as PluginInstallTests.

/// A tool manifest using every key Cubi reads (PluginManifest.toolKeys).
private let everything = #"""
{"schema": 1, "kind": "tool", "id": "lan-nudge", "name": "LAN Nudge", "builtins": ["session.new"],
 "panel": {"file": "index.html", "width": 400, "height": 300, "bridge": "lan", "style": "cubi"},
 "commands": {"open": {"run": ["$plugin/bin/open", "$1"], "args": ["name"], "reveal": true, "sessionAllowed": true},
              "info": {"run": ["$plugin/bin/info"], "args": ["text"], "stdin": 1},
              "tick": {"run": ["$plugin/bin/tick"], "args": ["text"], "stdin": 1},
              "sh": {"run": ["/bin/sh", "-c", "echo \"hi\" > $plugin/out"]}},
 "session": {"info": "info", "refresh": 30},
 "tick": {"action": "tick", "every": 60},
 "service": {"run": ["$plugin/bin/svc", "--name", "LAN Nudge"], "restart": "never", "events": ["notice", "log"]}}
"""#

/// `commands.*.run`-style paths of every key in `keys`.
private func keyPaths(_ keys: PluginManifest.Keys, _ prefix: String = "") -> Set<String> {
    switch keys {
    case .leaf: return [prefix]
    case .fields(let fields): return Set(fields.flatMap { keyPaths($1, prefix.isEmpty ? $0 : prefix + "." + $0) })
    case .each(let sub): return keyPaths(sub, prefix + ".*")
    }
}

@MainActor
private func install(_ r: Rig, _ fake: Fake) async -> Result<PluginInstall.Outcome, PluginInstall.Failure> {
    await PluginInstall.install("lan-nudge", catalog: [r.entry], paths: r.paths, effects: fake)
}

@Test func everyManifestKeyIsShownOrSaysWhyNot() {
    let all = keyPaths(PluginManifest.toolKeys)
    let hidden = Set(PluginInstall.undisplayedKeys.keys)
    #expect(PluginInstall.displayedKeys.isDisjoint(with: hidden))
    #expect(PluginInstall.displayedKeys.union(hidden) == all, "\(all.symmetricDifference(PluginInstall.displayedKeys.union(hidden)).sorted())")
}

@MainActor @Test func theConfirmationGetsTheVerifiedManifestAndShowsEveryKeyItUses() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    fake.tags = ["v0.1.2"]
    try r.publish("0.1.2", on: fake, manifest: everything)
    #expect(await install(r, fake) == .success(.init(version: PluginVersion("0.1.2")!, fresh: true)))
    let tool = try #require(fake.confirmed.first)
    #expect(fake.confirmed.count == 1 && tool.id == "lan-nudge")
    let shown = PluginInstall.declarations(tool)
    #expect(Set(shown.flatMap(\.keys)) == PluginInstall.displayedKeys)
    // The whole argv, not just the executable: what an interpreter or a shell is given is what it does.
    #expect(shown.map(\.text).contains("指令 open：$plugin/bin/open $1"))
    #expect(shown.map(\.text).contains(#"指令 sh：/bin/sh -c "echo \"hi\" > $plugin/out""#))
    #expect(shown.map(\.text).contains { $0.hasPrefix(#"背景服務：$plugin/bin/svc --name "LAN Nudge"。"#) })
    #expect(shown.map(\.text).contains("背景服務可以送出的事件：log、notice"))
}

@MainActor @Test func aBadSignatureIsNeverShownForConfirmation() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    fake.tags = ["v0.1.2"]
    try r.publish("0.1.2", on: fake, signer: .init())
    #expect(await install(r, fake) == .failure(.signature(.signatureMismatch)))
    #expect(fake.confirmed.isEmpty)
}

@MainActor @Test func cancellingLeavesThePluginItsSwitchesAndItsRecordAsTheyWere() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    fake.tags = ["v0.1.1"]
    try r.publish("0.1.1", on: fake)
    fake.confirmAnswer = false
    #expect(await install(r, fake) == .failure(.cancelled))
    #expect(r.installedVersion() == nil && fake.switchesOff.isEmpty && fake.records.isEmpty && fake.calls == ["confirm"])
    #expect(r.stages().isEmpty)

    fake.confirmAnswer = true
    #expect(await install(r, fake) == .success(.init(version: PluginVersion("0.1.1")!, fresh: true)))
    let before = fake.records
    fake.calls = []; fake.switchesOff = []; fake.tags = ["v0.1.2"]; fake.tagCalls = 0
    try r.publish("0.1.2", on: fake)
    fake.confirmAnswer = false
    #expect(await install(r, fake) == .failure(.cancelled))
    #expect(r.installedVersion() == "0.1.1" && fake.records == before && fake.calls == ["confirm"])
    #expect(r.stages().isEmpty)
}

/// A panel opened, or a command started, while it downloaded or while the user read: refused before
/// the service is stopped or anything moves.
@MainActor @Test func somethingThatGotBusyMeanwhileStopsItBeforeTheServiceIsTouched() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    fake.tags = ["v0.1.1"]
    try r.publish("0.1.1", on: fake)
    _ = await install(r, fake)
    fake.calls = []; fake.tags = ["v0.1.2"]; fake.tagCalls = 0
    try r.publish("0.1.2", on: fake)
    fake.busyAfterDownload = true
    #expect(await install(r, fake) == .failure(.busy))
    #expect(r.installedVersion() == "0.1.1" && fake.calls == ["confirm"] && fake.records["lan-nudge"]?.version == "0.1.1")
    #expect(r.stages().isEmpty)
}

/// Edited since Cubi installed it, same version, same zip: not "up to date"; installed again, and the
/// edited copy goes to the trash (as the stage's `previous`).
@MainActor @Test func aFolderEditedAtTheSameVersionIsInstalledAgainWithTheEditsInTheTrash() async throws {
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    let trash = r.root.appendingPathComponent("trash")
    fake.trashDir = trash
    fake.tags = ["v0.1.2"]
    try r.publish("0.1.2", on: fake)
    _ = await install(r, fake)
    try Data("edited".utf8).write(to: r.target.appendingPathComponent("index.html"))
    #expect(PluginInstall.installed("lan-nudge", record: fake.records["lan-nudge"], paths: r.paths) == .changed(PluginVersion("0.1.2")!))

    #expect(await install(r, fake) == .success(.init(version: PluginVersion("0.1.2")!, fresh: false)))
    #expect(try String(contentsOf: r.target.appendingPathComponent("index.html"), encoding: .utf8) == "<!doctype html>")
    let stages = try FileManager.default.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil)
    #expect(stages.contains { (try? String(contentsOf: $0.appendingPathComponent("previous/index.html"), encoding: .utf8)) == "edited" })
}

/// The catalog installs tool plugins only: an agent manifest (the repo's example, renamed) is refused unswapped.
@MainActor @Test func anAgentPluginIsNotInstalledFromTheCatalog() async throws {
    let example = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../docs/plugins/example-agent/manifest.json")
    let agent = try String(contentsOf: example, encoding: .utf8).replacingOccurrences(of: "example-agent", with: "lan-nudge")
    let r = try Rig(); defer { r.cleanUp() }
    let fake = Fake()
    fake.tags = ["v0.1.2"]
    try r.publish("0.1.2", on: fake, manifest: agent)
    #expect(await install(r, fake) == .failure(.notATool))
    #expect(fake.confirmed.isEmpty && r.installedVersion() == nil && r.stages().isEmpty)
}
