import Testing
import Foundation
@testable import CubiKit

// roles.json in a folder of the test's own (never the user's ~/.cubi). Inputs: RoleStore's file name and
// version, and RoleCard's rules.

/// `roles` inside a folder of the test's own, so even a RoleStore that wrongly closed the folder above
/// its own would close that one, never the system's temporary folder. Removed with `cleanUp`.
private func folder(_ name: String) throws -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("cubi-roles-\(name)-\(UUID().uuidString)").appendingPathComponent("roles")
}

private func cleanUp(_ dir: URL) {
    try? FileManager.default.removeItem(at: dir.deletingLastPathComponent())
}

private func mode(_ url: URL) -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? NSNumber)?.intValue ?? -1
}

private let reviewer = RoleCard(id: "role-00000001", name: "審查員", summary: "看程式碼", duties: "找出錯誤。\n說明\"為什麼\"。", model: .sonnet,
                                shape: .hexagon, colorIndex: 2)
private let pm = RoleCard(id: "role-00000002", name: "PM", duties: "統籌。")

@Test func rolesComeBackAsTheyWereSavedTheFileTheUsersAlone() throws {
    let dir = try folder("roundtrip")
    defer { cleanUp(dir) }
    let store = RoleStore(directory: dir)
    // No file yet: no roles.
    #expect(try store.load() == [])
    try store.save([reviewer, pm])
    #expect(try store.load() == [reviewer, pm])
    #expect(mode(store.url) & 0o777 == 0o600 && mode(dir) & 0o777 == 0o700)
    // The whole list each time: a role left out is gone; none left is an empty list.
    try store.save([pm])
    #expect(try store.load() == [pm])
    try store.save([])
    #expect(try store.load() == [])
    // Nothing left over beside it.
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == [RoleStore.fileName])
}

@Test func onlyTheRolesOwnFolderIsClosedNotTheOneAboveIt() throws {
    // As the app's ~/.cubi (drwxr-xr-x, with launch/ and the rest in it) above ~/.cubi/roles.
    let dir = try folder("parent")
    defer { cleanUp(dir) }
    let parent = dir.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
    let store = RoleStore(directory: dir)
    try store.save([pm])
    try store.save([pm, reviewer])
    #expect(mode(parent) & 0o777 == 0o755)
    #expect(mode(store.directory) & 0o777 == 0o700)
}

@Test func theFileSaysWhatItIs() throws {
    let dir = try folder("shape")
    defer { cleanUp(dir) }
    let store = RoleStore(directory: dir)
    try store.save([reviewer])
    let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: store.url)) as? [String: Any])
    #expect(json["version"] as? Int == RoleStore.version)
    let role = try #require((json["roles"] as? [[String: Any]])?.first)
    #expect(Set(role.keys) == ["id", "name", "summary", "duties", "model", "shape", "colorIndex"])
    #expect(role["model"] as? String == "sonnet" && role["shape"] as? String == "hexagon")
}

@Test func aFileItCannotReadIsNeverWrittenOver() throws {
    let cases: [(String, String, RoleStore.Failure)] = [
        ("broken", "{\"version\": 1, \"roles\": [", .malformed),
        ("not-roles", "[1, 2, 3]", .malformed),
        ("newer", "{\"version\": 2, \"roles\": [], \"teams\": []}", .newerVersion(2)),
        ("bad-card", "{\"version\": 1, \"roles\": [{\"id\": \"Bad ID\", \"name\": \"x\", \"summary\": \"\", \"duties\": \"d\", \"model\": \"inherit\", \"shape\": \"square\"}]}",
         .invalid(index: 0, [.badID])),
        ("unknown-model", "{\"version\": 1, \"roles\": [{\"id\": \"a\", \"name\": \"x\", \"summary\": \"\", \"duties\": \"d\", \"model\": \"gpt\", \"shape\": \"square\"}]}",
         .malformed),
    ]
    for (name, text, failure) in cases {
        let dir = try folder(name)
        defer { cleanUp(dir) }
        let store = RoleStore(directory: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: store.url)
        #expect(throws: failure, "\(name)") { try store.load() }
        #expect(throws: failure, "\(name)") { try store.save([pm]) }
        #expect(try String(contentsOf: store.url, encoding: .utf8) == text, "\(name)")
    }
}

@Test func aListThatDoesNotHoldUpIsNotSaved() throws {
    let dir = try folder("invalid")
    defer { cleanUp(dir) }
    let store = RoleStore(directory: dir)
    try store.save([pm])
    let before = try Data(contentsOf: store.url)
    var twin = reviewer
    twin.name = " pm "
    #expect(throws: RoleStore.Failure.invalid(index: 1, [.nameTaken])) { try store.save([pm, twin]) }
    var sameID = reviewer
    sameID.id = pm.id
    #expect(throws: RoleStore.Failure.invalid(index: 1, [.idTaken])) { try store.save([pm, sameID]) }
    var empty = reviewer
    empty.duties = ""
    #expect(throws: RoleStore.Failure.invalid(index: 0, [.emptyDuties])) { try store.save([empty]) }
    #expect(try Data(contentsOf: store.url) == before)
}
