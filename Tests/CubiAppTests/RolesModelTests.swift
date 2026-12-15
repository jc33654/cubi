import Testing
import Foundation
@testable import cubi
@testable import CubiKit

// Settings → 角色's model on a folder of the test's own (one level down, as RoleStoreTests: a mistake that
// closed the folder above would close that one, not the system's). Inputs: RoleCard's rules and limits.

private func folder(_ name: String) -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("cubi-rolesmodel-\(name)-\(UUID().uuidString)").appendingPathComponent("roles")
}

private func cleanUp(_ dir: URL) {
    try? FileManager.default.removeItem(at: dir.deletingLastPathComponent())
}

private func draft(_ name: String, duties: String = "找出錯誤。") -> RoleCard {
    RoleCard(id: "", name: name, duties: duties)
}

@MainActor
@Suite(.serialized)
struct RolesModelTests {
    @Test func theRolesFolderIsUnderHOMENotTheUsersRealHome() {
        // Every render and test runs with HOME set to a scratch home; the roles must follow it.
        let home = ProcessInfo.processInfo.environment["HOME"] ?? ""
        #expect(!home.isEmpty)
        #expect(RolesModel.directory.path == URL(fileURLWithPath: home).appendingPathComponent(".cubi/roles").path)
    }

    @Test func rolesAreAddedEditedAndDeletedOnDiskFirst() throws {
        let dir = folder("crud")
        defer { cleanUp(dir) }
        let model = RolesModel(directory: dir)
        #expect(model.roles.isEmpty && model.loadError == nil)
        #expect(model.add(draft("審查員")) == .saved)
        #expect(model.add(draft("PM")) == .saved)
        let ids = model.roles.map(\.id)
        #expect(ids.count == 2 && Set(ids).count == 2 && ids.allSatisfy(RoleCard.isValidID))
        // On disk as on screen: a new model reads back the same.
        #expect(RolesModel(directory: dir).roles == model.roles)
        var edited = model.roles[0]
        edited.summary = "看過才放行"
        #expect(model.update(edited) == .saved)
        #expect(RolesModel(directory: dir).roles[0].summary == "看過才放行")
        #expect(model.delete(id: ids[1]) == .saved)
        #expect(RolesModel(directory: dir).roles.map(\.id) == [ids[0]])
        #expect(model.delete(id: "role-none") == .problems([.badID]))
    }

    @Test func aCardThatDoesNotHoldUpIsNotSavedAndSaysWhy() throws {
        let dir = folder("invalid")
        defer { cleanUp(dir) }
        let model = RolesModel(directory: dir)
        #expect(model.add(draft("審查員")) == .saved)
        let before = try Data(contentsOf: dir.appendingPathComponent(RoleStore.fileName))
        #expect(model.add(draft(" 審查員 ")) == .problems([.nameTaken]))
        #expect(model.add(draft("", duties: "")) == .problems([.emptyName, .emptyDuties]))
        var renamed = model.roles[0]
        renamed.name = "PM:統籌"
        #expect(model.update(renamed) == .problems([.colonInName]))
        // Editing keeps its own name: not taken by itself.
        #expect(model.update(model.roles[0]) == .saved)
        #expect(model.roles.count == 1 && model.roles[0].name == "審查員")
        #expect(try Data(contentsOf: dir.appendingPathComponent(RoleStore.fileName)) == before)
    }

    @Test func aFileItCannotReadStopsEveryChangeAndStaysAsItIs() throws {
        let dir = folder("broken")
        defer { cleanUp(dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(RoleStore.fileName)
        let text = "{\"version\": 1, \"roles\": ["
        try Data(text.utf8).write(to: url)
        let model = RolesModel(directory: dir)
        #expect(model.loadError == .malformed && model.roles.isEmpty)
        #expect(model.add(draft("審查員")) == .failed)
        #expect(model.update(RoleCard(id: "role-00000001", name: "x", duties: "d")) == .problems([.badID]))
        #expect(model.delete(id: "role-00000001") == .problems([.badID]))
        #expect(try String(contentsOf: url, encoding: .utf8) == text)
        #expect(model.path == url.path)
        // The page says why.
        #expect(RolesModel.message(.malformed).contains("格式"))
        #expect(RolesModel.message(.newerVersion(3)).contains("3"))
        #expect(RolesModel.message(.invalid(index: 1, [.emptyName, .colonInName])) == "第 2 個角色不合格：請填名稱、名稱不能有冒號（:）。")
    }

    @Test func aFileChangedUnderTheModelStopsItWithoutLosingTheList() throws {
        let dir = folder("changed")
        defer { cleanUp(dir) }
        let model = RolesModel(directory: dir)
        #expect(model.add(draft("審查員")) == .saved)
        // Something else breaks the file while the page is open.
        try Data("not json".utf8).write(to: dir.appendingPathComponent(RoleStore.fileName))
        #expect(model.add(draft("PM")) == .failed)
        #expect(model.loadError == .malformed)
        // The list on screen is still what was last on disk: nothing that failed was added.
        #expect(model.roles.map(\.name) == ["審查員"])
        #expect(try String(contentsOf: dir.appendingPathComponent(RoleStore.fileName), encoding: .utf8) == "not json")
    }

    @Test func everyProblemSaysWhatItIs() {
        let all: [RoleCard.Problem] = [.badID, .emptyName, .nameTooLong, .colonInName, .summaryTooLong, .emptyDuties, .dutiesTooLong,
                                       .colorOutOfRange, .nameTaken, .idTaken]
        let messages = all.map(RolesModel.message)
        #expect(messages.allSatisfy { !$0.isEmpty })
        #expect(Set(messages).count == all.count)
    }

    @Test func theSampleHasNoStoreAndItsButtonsDoNothing() {
        #expect(RolesSample.empty.roles.isEmpty && RolesSample.empty.loadError == nil)
        #expect(RolesSample.two.roles.count == 2 && RolesSample.two.roles.allSatisfy { $0.problems().isEmpty })
        #expect(RolesSample.broken.loadError == .malformed)
        let none = RolesActions.none
        #expect(none.add(draft("x")) == .saved && none.update(draft("x")) == .saved)
    }
}
