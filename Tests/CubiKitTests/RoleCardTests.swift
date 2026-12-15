import Testing
@testable import CubiKit

// A role card's rules, at their edges. Inputs: RoleCard's limits and SessionPalette.colors' count.

private func card(id: String = "role-0000000a", name: String = "審查員", summary: String = "", duties: String = "找出程式碼的錯誤。",
                  colorIndex: Int? = nil) -> RoleCard {
    RoleCard(id: id, name: name, summary: summary, duties: duties, colorIndex: colorIndex)
}

@Test func aRoleHoldsUpWithinEachLimitAndNotPastIt() {
    #expect(card().problems().isEmpty)
    let n = RoleCard.nameLimit, s = RoleCard.summaryLimit, d = RoleCard.dutiesLimit
    #expect(card(name: String(repeating: "角", count: n)).problems().isEmpty)
    #expect(card(name: String(repeating: "角", count: n + 1)).problems() == [.nameTooLong])
    #expect(card(summary: String(repeating: "x", count: s)).problems().isEmpty)
    #expect(card(summary: String(repeating: "x", count: s + 1)).problems() == [.summaryTooLong])
    #expect(card(duties: String(repeating: "職", count: d)).problems().isEmpty)
    #expect(card(duties: String(repeating: "職", count: d + 1)).problems() == [.dutiesTooLong])
    // Empty, or only blanks, is no name and no duties.
    #expect(card(name: "").problems() == [.emptyName])
    #expect(card(name: "  \n").problems() == [.emptyName])
    #expect(card(duties: " \n\t").problems() == [.emptyDuties])
    #expect(card(name: "PM:統籌").problems() == [.colonInName])
    // Its colour is one of the island's, or none (the session's own).
    #expect(card(colorIndex: 0).problems().isEmpty && card(colorIndex: SessionPalette.colors.count - 1).problems().isEmpty)
    #expect(card(colorIndex: -1).problems() == [.colorOutOfRange])
    #expect(card(colorIndex: SessionPalette.colors.count).problems() == [.colorOutOfRange])
    // Several at once are all said.
    #expect(card(id: "", name: "", duties: "").problems() == [.badID, .emptyName, .emptyDuties])
}

@Test func anIDIsPlainEnoughForACommandLine() {
    for good in ["a", "role-0000000a", "pm-2", String(repeating: "a", count: RoleCard.idLimit)] {
        #expect(RoleCard.isValidID(good), "\(good)")
    }
    for bad in ["", "Role", "role_1", "role 1", "rôle", "角色", "role;rm", "$HOME", "a\n", String(repeating: "a", count: RoleCard.idLimit + 1)] {
        #expect(!RoleCard.isValidID(bad), "\(bad)")
        #expect(card(id: bad).problems() == [.badID], "\(bad)")
    }
}

@Test func namesAndIDsAreOnePerRole() {
    let others = [card(id: "role-00000001", name: "Reviewer")]
    #expect(card(id: "role-00000002", name: "審查員").problems(among: others).isEmpty)
    // The same name whatever the case or the blanks around it.
    #expect(card(id: "role-00000002", name: " reviewer ").problems(among: others) == [.nameTaken])
    #expect(card(id: "role-00000001", name: "別的").problems(among: others) == [.idTaken])
}

@Test func aNewIDIsPlainAndNotTaken() {
    var draws: [UInt32] = [10, 10, 11]
    let taken: Set = ["role-0000000a"]
    let id = RoleCard.newID(taken: taken) { draws.removeFirst() }
    #expect(id == "role-0000000b" && RoleCard.isValidID(id))
    #expect(RoleCard.isValidID(RoleCard.newID(taken: [])))
}

@Test func theStoredValuesNeverChange() {
    // In roles.json: renaming one would lose every role that has it.
    #expect(RoleModel.allCases.map(\.rawValue) == ["inherit", "sonnet", "opus", "haiku", "fable"])
    #expect(BotShape.allCases.map(\.rawValue) == ["square", "circle", "triangle", "hexagon"])
}
