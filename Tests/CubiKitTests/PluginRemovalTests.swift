import Foundation
import Testing
@testable import CubiKit

// Removing a plugin, on real folders under a scratch home in the temp directory (the rules compare what
// folders are, not how they are written). Every side effect goes to a recorder: nothing reaches the real
// trash, defaults or keychain. The ids and keychain accounts are made-up names in the shape the registry
// and Keychain.swift use (`<plugin>.<key>`).

@MainActor
private final class Recorder: PluginRemovalEffects {
    private let lock = NSLock()
    private var log: [String] = []
    let serviceEnds: Bool
    let failTrash: Bool
    var accounts: [String]
    let trashDir: URL

    init(serviceEnds: Bool = true, failTrash: Bool = false, accounts: [String] = [], trashDir: URL) {
        self.serviceEnds = serviceEnds
        self.failTrash = failTrash
        self.accounts = accounts
        self.trashDir = trashDir
    }

    var calls: [String] { lock.lock(); defer { lock.unlock() }; return log }
    private func note(_ s: String) { lock.lock(); log.append(s); lock.unlock() }

    func stopService(_ id: String) async -> Bool { note("stop \(id)"); return serviceEnds }
    func clearSwitches(_ id: String) { note("clear \(id)") }
    func secretAccounts() -> [String] { accounts }
    func removeSecret(_ account: String) -> Bool { note("secret \(account)"); return true }
    func trash(_ url: URL) throws {
        note("trash \(url.lastPathComponent)")
        if failTrash { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.moveItem(at: url, to: trashDir.appendingPathComponent(UUID().uuidString))
    }
}

private struct Scratch {
    let root: URL
    let support: URL
    let plugins: URL
    let trash: URL

    init() throws {
        let fm = FileManager.default
        let made = fm.temporaryDirectory.appendingPathComponent("removal-" + UUID().uuidString)
        try fm.createDirectory(at: made, withIntermediateDirectories: true)
        root = URL(fileURLWithPath: DirectoryGuard.realPath(made.path) ?? made.path)
        support = root.appendingPathComponent("home/Library/Application Support/cubi")
        plugins = support.appendingPathComponent("plugins")
        trash = root.appendingPathComponent("trash")
        for dir in [plugins, trash] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
    }

    @discardableResult
    func plugin(_ folder: String) throws -> URL {
        let url = plugins.appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: url.appendingPathComponent("manifest.json"))
        return url
    }

    func data(_ id: String) throws -> URL {
        let url = support.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

@Test func onlyPlainLowerCaseASCIIIdsAreAcceptable() {
    for good in ["lan-nudge", "sprint", "a", "0a", String(repeating: "a", count: 64)] {
        #expect(PluginRemoval.isAcceptableID(good), "\(good)")
    }
    for bad in ["", ".", "..", "a/b", "/", "Lan", "LAN", "-a", "a.b", "lan_nudge", String(repeating: "a", count: 65),
                "\u{E9}", "e\u{301}", "\u{FF4C}an", "lan ", " lan", "lan\n"] {
        #expect(!PluginRemoval.isAcceptableID(bad), "\(bad.debugDescription)")
    }
}

@MainActor @Test func refusalsComeBeforeAnyEffect() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    try s.plugin("lan")
    let cases: [(PluginRemoval.Subject, PluginRemoval.Refusal)] = [
        (.init(id: "claude-code", isBuiltIn: true), .builtIn),
        (.init(id: "../plugins"), .badID),
        (.init(id: "lan", hooksInstalled: true), .hooksInstalled),
        (.init(id: "lan", busy: true), .busy),
        (.init(id: "missing"), .unsafeFolder),
    ]
    for (subject, refusal) in cases {
        let r = Recorder(trashDir: s.trash)
        let result = await PluginRemoval.run(subject, deleteData: true, pluginsDirectory: s.plugins, supportDirectory: s.support, effects: r)
        #expect(result == .failure(refusal), "\(subject.id)")
        #expect(r.calls.isEmpty)
    }
    #expect(s.exists(s.plugins.appendingPathComponent("lan")))
}

@MainActor @Test func aFolderThatIsALinkIsRefusedAndWhatItPointsAtIsUntouched() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    let outside = s.root.appendingPathComponent("outside")
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: s.plugins.appendingPathComponent("lan"), withDestinationURL: outside)
    let r = Recorder(trashDir: s.trash)
    let result = await PluginRemoval.run(.init(id: "lan"), deleteData: true, pluginsDirectory: s.plugins, supportDirectory: s.support, effects: r)
    #expect(result == .failure(.unsafeFolder))
    #expect(r.calls.isEmpty && s.exists(outside))
}

@MainActor @Test func aPluginsDirectoryThatIsALinkIsRefused() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    try s.plugin("lan")
    let linked = s.root.appendingPathComponent("linked-plugins")
    try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: s.plugins)
    let r = Recorder(trashDir: s.trash)
    let result = await PluginRemoval.run(.init(id: "lan"), deleteData: false, pluginsDirectory: linked, supportDirectory: s.support, effects: r)
    #expect(result == .failure(.unsafePluginsDirectory))
    #expect(r.calls.isEmpty)
}

@MainActor @Test func aFolderWhoseNameDiffersOnlyInCaseIsNotTheIdsFolder() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    try s.plugin("Lan")
    let r = Recorder(trashDir: s.trash)
    let result = await PluginRemoval.run(.init(id: "lan"), deleteData: false, pluginsDirectory: s.plugins, supportDirectory: s.support, effects: r)
    // Case-insensitive APFS finds "Lan" for "lan", but realpath names it "Lan"; case-sensitive finds none.
    #expect(result == .failure(.unsafeFolder))
    #expect(r.calls.isEmpty)
}

@MainActor @Test func aServiceThatDoesNotEndStopsEverythingElse() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    let folder = try s.plugin("lan-nudge")
    let r = Recorder(serviceEnds: false, accounts: ["lan-nudge.token"], trashDir: s.trash)
    let result = await PluginRemoval.run(.init(id: "lan-nudge", hasService: true, serviceExecutable: "lan-nudge-helper"), deleteData: true,
                                         pluginsDirectory: s.plugins, supportDirectory: s.support, effects: r)
    guard case .success(let outcome) = result else { Issue.record("refused: \(result)"); return }
    #expect(outcome.done.isEmpty && outcome.failed?.step == .serviceStopped)
    #expect(r.calls == ["stop lan-nudge"])
    #expect(s.exists(folder))
}

@MainActor @Test func keepingTheDataStopsClearsAndTrashesInThatOrderAndListsWhatIsLeft() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    let folder = try s.plugin("lan-nudge")
    let data = try s.data("lan-nudge")
    let r = Recorder(accounts: ["lan-nudge.token"], trashDir: s.trash)
    let result = await PluginRemoval.run(.init(id: "lan-nudge", hasService: true, serviceExecutable: "lan-nudge-helper"), deleteData: false,
                                         pluginsDirectory: s.plugins, supportDirectory: s.support, effects: r)
    guard case .success(let outcome) = result else { Issue.record("refused: \(result)"); return }
    #expect(r.calls == ["stop lan-nudge", "clear lan-nudge", "trash lan-nudge"])
    #expect(outcome.done == [.serviceStopped, .settingsCleared, .folderTrashed] && outcome.failed == nil)
    #expect(!s.exists(folder) && s.exists(data))
    #expect(outcome.leftovers.contains { $0.contains(data.path) && $0.contains("保留") })
    #expect(outcome.leftovers.contains { $0.contains("1 個密語") && $0.contains("保留") })
    #expect(outcome.leftovers.contains { $0.contains("「lan-nudge-helper」") && $0.contains("區域網路") })
}

@MainActor @Test func deletingTheDataTakesOnlyThisIdsSecretsIncludingOnesTheManifestNoLongerNames() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    try s.plugin("lan")
    let data = try s.data("lan")
    let r = Recorder(accounts: ["lan.token", "lan.old-key", "lan-nudge.token", "lanx.token", "sprint.jira"], trashDir: s.trash)
    let result = await PluginRemoval.run(.init(id: "lan"), deleteData: true, pluginsDirectory: s.plugins, supportDirectory: s.support, effects: r)
    guard case .success(let outcome) = result else { Issue.record("refused: \(result)"); return }
    #expect(r.calls == ["clear lan", "trash lan", "trash lan", "secret lan.old-key", "secret lan.token"])
    #expect(outcome.done == [.settingsCleared, .folderTrashed, .dataTrashed, .secretsRemoved])
    #expect(!s.exists(data))
    #expect(!outcome.leftovers.contains { $0.contains("密語") || $0.contains("系統權限") })
}

@MainActor @Test func aDataFolderThatIsALinkIsLeftAlone() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    try s.plugin("sprint")
    let elsewhere = s.root.appendingPathComponent("elsewhere")
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: s.support.appendingPathComponent("sprint"), withDestinationURL: elsewhere)
    let r = Recorder(trashDir: s.trash)
    let result = await PluginRemoval.run(.init(id: "sprint"), deleteData: true, pluginsDirectory: s.plugins, supportDirectory: s.support, effects: r)
    guard case .success(let outcome) = result else { Issue.record("refused: \(result)"); return }
    #expect(r.calls == ["clear sprint", "trash sprint"])
    #expect(s.exists(elsewhere))
    #expect(outcome.leftovers.contains { $0.contains("是連結") })
}

@MainActor @Test func aDataLinkWhoseTargetIsGoneIsStillListed() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    for deleteData in [false, true] {
        try s.plugin("sprint")
        let link = s.support.appendingPathComponent("sprint")
        try? FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: s.root.appendingPathComponent("gone"))
        let r = Recorder(trashDir: s.trash)
        let result = await PluginRemoval.run(.init(id: "sprint"), deleteData: deleteData, pluginsDirectory: s.plugins, supportDirectory: s.support, effects: r)
        guard case .success(let outcome) = result else { Issue.record("refused: \(result)"); return }
        #expect(outcome.leftovers.contains { $0.contains(link.path) }, "deleteData \(deleteData)")
        #expect(r.calls == ["clear sprint", "trash sprint"])
    }
}

@MainActor @Test func aSupportDirectoryThatIsALinkKeepsTheDataWhereItIs() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    try s.plugin("sprint")
    let data = try s.data("sprint")
    let linked = s.root.appendingPathComponent("linked-support")
    try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: s.support)
    let r = Recorder(trashDir: s.trash)
    let result = await PluginRemoval.run(.init(id: "sprint"), deleteData: true, pluginsDirectory: s.plugins, supportDirectory: linked, effects: r)
    guard case .success(let outcome) = result else { Issue.record("refused: \(result)"); return }
    #expect(r.calls == ["clear sprint", "trash sprint"])
    #expect(s.exists(data))
    #expect(outcome.leftovers.contains { $0.contains("不在 Cubi 的資料夾底下") })
}

@MainActor @Test func aFolderThatWillNotGoToTheTrashLeavesThePluginOffAndTheDataAlone() async throws {
    let s = try Scratch(); defer { s.cleanUp() }
    let folder = try s.plugin("sprint")
    let data = try s.data("sprint")
    let r = Recorder(failTrash: true, trashDir: s.trash)
    let result = await PluginRemoval.run(.init(id: "sprint"), deleteData: true, pluginsDirectory: s.plugins, supportDirectory: s.support, effects: r)
    guard case .success(let outcome) = result else { Issue.record("refused: \(result)"); return }
    #expect(r.calls == ["clear sprint", "trash sprint"])
    #expect(outcome.done == [.settingsCleared] && outcome.failed?.step == .folderTrashed)
    #expect(s.exists(folder) && s.exists(data))
    #expect(outcome.leftovers.contains { $0.contains(folder.path) && $0.contains("已停用") })
}
