import Testing
import Foundation
@testable import CubiKit

@Test func looksDefaultToNothingAndDropDefaults() {
    var looks = BotLooks()
    #expect(looks.look(for: "a") == BotLook())
    looks.setShape(.circle, for: "a")
    looks.setColorIndex(3, for: "a")
    #expect(looks.look(for: "a") == BotLook(shape: .circle, colorIndex: 3))
    looks.setShape(nil, for: "a")
    #expect(looks.look(for: "a") == BotLook(colorIndex: 3))
    looks.setColorIndex(nil, for: "a")
    #expect(looks.bySession.isEmpty)   // back to default: no entry kept
    #expect(looks.recent.isEmpty)
}

@Test func colourIndexIsClampedToThePalette() {
    var looks = BotLooks()
    looks.setColorIndex(99, for: "a")
    #expect(looks.look(for: "a").colorIndex == SessionPalette.colors.count - 1)
    looks.setColorIndex(-5, for: "a")
    #expect(looks.look(for: "a").colorIndex == 0)
}

@Test func pruneOnlyEvictsOverTheLimitAndNeverLiveSessions() {
    var looks = BotLooks()
    looks.setShape(.triangle, for: "old")
    looks.setShape(.hexagon, for: "mid")
    looks.setShape(.circle, for: "new")
    looks.prune(keeping: [], limit: 3)
    #expect(looks.bySession.count == 3)                    // under the limit: nothing goes
    looks.prune(keeping: ["old"], limit: 2)
    #expect(looks.bySession.keys.sorted() == ["new", "old"])  // "mid" was the oldest non-live choice
    looks.prune(keeping: ["old", "new"], limit: 1)
    #expect(looks.bySession.keys.sorted() == ["new", "old"])  // both live: kept even over the limit
}

@Test func looksRoundTripThroughJSON() throws {
    var looks = BotLooks()
    looks.setShape(.hexagon, for: "a")
    looks.setColorIndex(2, for: "b")
    let data = try JSONEncoder().encode(looks)
    let back = try JSONDecoder().decode(BotLooks.self, from: data)
    #expect(back == looks)
    #expect(back.recent == ["b", "a"])
}

@Test func pruneStillReachesTheCapWhenRecentIsOutOfStep() throws {
    let json = #"{"bySession":{"a":{"shape":"circle"},"b":{"shape":"hexagon"},"c":{"colorIndex":1}},"recent":["c"]}"#
    var looks = try JSONDecoder().decode(BotLooks.self, from: Data(json.utf8))
    looks.prune(keeping: ["a"], limit: 1)
    #expect(looks.bySession.keys.sorted() == ["a"])
}

// MARK: - Roles (C5): the user's pick, else the role's look (copied once), else the default.

private let hexRole = RoleCard(id: "reviewer", name: "審查員", duties: "Review.", shape: .hexagon, colorIndex: 4)
private let autoRole = RoleCard(id: "writer", name: "文件", duties: "Write.", shape: .circle)

@Test func theLookIsThePickElseTheRoleElseTheSquare() {
    var looks = BotLooks()
    #expect(looks.resolved(for: "s") == ResolvedLook(shape: .square, colorIndex: nil))
    looks.adoptRole(hexRole, for: "s")
    #expect(looks.resolved(for: "s") == ResolvedLook(shape: .hexagon, colorIndex: 4))
    looks.setShape(.triangle, for: "s")
    #expect(looks.resolved(for: "s") == ResolvedLook(shape: .triangle, colorIndex: 4))
    looks.setColorIndex(1, for: "s")
    #expect(looks.resolved(for: "s") == ResolvedLook(shape: .triangle, colorIndex: 1))
    // A role with no colour of its own: the session's automatic one.
    looks.adoptRole(autoRole, for: "t")
    #expect(looks.resolved(for: "t") == ResolvedLook(shape: .circle, colorIndex: nil))
    // No role, a pick: as before roles.
    looks.setShape(.hexagon, for: "u")
    #expect(looks.resolved(for: "u") == ResolvedLook(shape: .hexagon, colorIndex: nil))
}

@Test func pickingTheSquareOrAutoIsAChoiceOverARole() {
    var looks = BotLooks()
    looks.adoptRole(hexRole, for: "s")
    looks.setShape(.square, for: "s")
    looks.setAutoColor(for: "s")
    #expect(looks.resolved(for: "s") == ResolvedLook(shape: .square, colorIndex: nil))
    #expect(looks.hasChoice(for: "s"))
    // 自動 alone (no shape picked) is a choice too: kept, over the role's colour.
    var only = BotLooks()
    only.adoptRole(hexRole, for: "a")
    only.setAutoColor(for: "a")
    #expect(only.hasChoice(for: "a"))
    #expect(only.resolved(for: "a") == ResolvedLook(shape: .hexagon, colorIndex: nil))
    // A colour after 自動 replaces it; 自動 after a colour replaces that.
    looks.setColorIndex(2, for: "s")
    #expect(looks.look(for: "s").autoColor == nil && looks.resolved(for: "s").colorIndex == 2)
    looks.setAutoColor(for: "s")
    #expect(looks.look(for: "s").colorIndex == nil && looks.resolved(for: "s").colorIndex == nil)
}

@Test func goingBackToTheRoleTakesThePicksAwayOnly() {
    var looks = BotLooks()
    looks.adoptRole(hexRole, for: "s")
    looks.setShape(.square, for: "s")
    looks.setAutoColor(for: "s")
    looks.clearChoice(for: "s")
    #expect(!looks.hasChoice(for: "s"))
    #expect(looks.resolved(for: "s") == ResolvedLook(shape: .hexagon, colorIndex: 4))
    #expect(looks.roleLook(for: "s")?.name == "審查員")
    #expect(looks.recent == ["s"])   // still tracked: it has a role's look
}

@Test func aRolesLookIsCopiedOnceAndOutlivesTheRole() {
    var looks = BotLooks()
    let first = looks.adoptRole(hexRole, for: "s")
    #expect(first)
    // The role changed or deleted later: the session keeps what it was opened with.
    var changed = hexRole
    changed.shape = .circle
    changed.name = "改了"
    let again = looks.adoptRole(changed, for: "s")
    #expect(!again)
    #expect(looks.roleLook(for: "s") == RoleLook(hexRole))
}

/// Written by BotLooks at b15559e, before roles (cubi-review 04/c5a/old-looks.json, gen-old-looks-test.swift):
/// a: hexagon; b: colour 2; c: circle and colour 5; d: picked, then 方塊, which was stored as nothing.
private let savedBeforeRoles = #"{"bySession":{"a":{"shape":"hexagon"},"b":{"colorIndex":2},"c":{"colorIndex":5,"shape":"circle"}},"recent":["c","b","a"]}"#

@Test func looksSavedBeforeRolesReadAsTheyDid() throws {
    let looks = try JSONDecoder().decode(BotLooks.self, from: Data(savedBeforeRoles.utf8))
    #expect(looks.roles.isEmpty)
    #expect(looks.recent == ["c", "b", "a"])
    #expect(looks.resolved(for: "a") == ResolvedLook(shape: .hexagon, colorIndex: nil))
    #expect(looks.resolved(for: "b") == ResolvedLook(shape: .square, colorIndex: 2))
    #expect(looks.resolved(for: "c") == ResolvedLook(shape: .circle, colorIndex: 5))
    #expect(looks.resolved(for: "d") == ResolvedLook(shape: .square, colorIndex: nil))
    #expect(looks.look(for: "a").autoColor == nil)
}

@Test func looksWithRolesRoundTripThroughJSON() throws {
    var looks = BotLooks()
    looks.adoptRole(hexRole, for: "s")
    looks.setAutoColor(for: "s")
    looks.adoptRole(autoRole, for: "t")
    let back = try JSONDecoder().decode(BotLooks.self, from: JSONEncoder().encode(looks))
    #expect(back == looks)
}

@Test func aSessionWithOnlyARolesLookCountsTowardsTheCap() {
    var looks = BotLooks()
    looks.adoptRole(hexRole, for: "old")
    looks.setShape(.circle, for: "new")
    looks.prune(keeping: [], limit: 1)
    #expect(looks.roleLook(for: "old") == nil)
    #expect(looks.look(for: "new").shape == .circle)
    looks.adoptRole(hexRole, for: "x")
    looks.remove("x")
    #expect(looks.roleLook(for: "x") == nil)
}

@Test func theRoleIsLookedUpOnlyWhenItMayBeNeeded() {
    var adoption = RoleLookAdoption()
    var looks = BotLooks()
    #expect(!adoption.wants(sessionID: "s", roleID: nil, looks: looks))
    // Any event's first sight of the role: looked up and copied.
    #expect(adoption.wants(sessionID: "s", roleID: "reviewer", looks: looks))
    let card = adoption.card(from: .roles([hexRole, autoRole]), sessionID: "s", roleID: "reviewer")
    #expect(card == hexRole)
    looks.adoptRole(hexRole, for: "s")
    // From then on: not again.
    #expect(!adoption.wants(sessionID: "s", roleID: "reviewer", looks: looks))
}

@Test func aRoleNotThereIsRememberedButAnUnreadableFileIsNot() {
    var adoption = RoleLookAdoption()
    let looks = BotLooks()
    // The file read and the role is not in it (deleted): not looked up again.
    let gone = adoption.card(from: .roles([autoRole]), sessionID: "gone", roleID: "reviewer")
    #expect(gone == nil)
    #expect(!adoption.wants(sessionID: "gone", roleID: "reviewer", looks: looks))
    // The file could not be read: tried again next time.
    let broken = adoption.card(from: .unreadable, sessionID: "broken", roleID: "reviewer")
    #expect(broken == nil)
    #expect(adoption.wants(sessionID: "broken", roleID: "reviewer", looks: looks))
    #expect(adoption.notFound == ["gone"])
}

@Test func anUnreadableRoleFileIsLoggedOnceASession() {
    var adoption = RoleLookAdoption()
    let first = adoption.firstUnreadable(sessionID: "s")
    let second = adoption.firstUnreadable(sessionID: "s")
    let other = adoption.firstUnreadable(sessionID: "t")
    #expect(first && !second && other)
    // Still read again: logging once changes nothing about trying.
    #expect(adoption.wants(sessionID: "s", roleID: "reviewer", looks: BotLooks()))
}
