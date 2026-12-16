import Foundation
import Testing
@testable import CubiKit

// C5b: whether a settled launch is marked on the island, and the detail card's 角色 row.

private let reviewer = RoleCard(id: "reviewer", name: "審查員", duties: "Review.")
private let writer = RoleCard(id: "writer", name: "文件", duties: "Write.")

private func settled(_ verdict: RoleExpectations.Verdict, session: String? = "s", ambiguous: Bool = false) -> RoleExpectations.Settled {
    var e = RoleExpectations()
    e.record(.init(directory: "/p", roleID: "reviewer", roleName: "審查員", resuming: nil, at: 100))
    if ambiguous { e.record(.init(directory: "/p", roleID: "other", roleName: "別的", resuming: nil, at: 101)) }
    // The settled launch as `expire` makes it, with the verdict under test.
    var s = e.expire(now: 1000)[0]
    s.verdict = verdict
    s.sessionID = session
    return s
}

@Test func onlyASureOneCandidateIsMarked() {
    #expect(RoleStatus.problem(for: settled(.missing(expected: "reviewer")), roles: .roles([]))?.problem == .missing(expected: "審查員"))
    #expect(RoleStatus.problem(for: settled(.missing(expected: "reviewer")), roles: .roles([]))?.sessionID == "s")
    // Ambiguous, several, not started, or no one candidate: not marked.
    #expect(RoleStatus.problem(for: settled(.missing(expected: "reviewer"), ambiguous: true), roles: .roles([])) == nil)
    #expect(RoleStatus.problem(for: settled(.several(expected: "reviewer", count: 2), session: nil), roles: .roles([])) == nil)
    #expect(RoleStatus.problem(for: settled(.notStarted(expected: "reviewer"), session: nil), roles: .roles([])) == nil)
    #expect(RoleStatus.problem(for: settled(.missing(expected: "reviewer"), session: nil), roles: .roles([])) == nil)
}

@Test func anotherRoleIsNamedOnlyWhenTheRolesCouldBeRead() {
    let different = settled(.different(expected: "reviewer", got: "writer"))
    #expect(RoleStatus.problem(for: different, roles: .roles([reviewer, writer]))?.problem == .different(expected: "審查員", actual: "文件"))
    // Read, and no role has that id: 不認得的角色 (the id itself is never shown).
    #expect(RoleStatus.problem(for: different, roles: .roles([reviewer]))?.problem == .different(expected: "審查員", actual: nil))
    // Not read: which role it was cannot be told, so nothing is marked.
    #expect(RoleStatus.problem(for: different, roles: .unreadable) == nil)
}

@Test func theCardSaysWhatItIs() {
    #expect(RoleStatus.line(roleName: nil, problem: nil) == nil)
    #expect(RoleStatus.line(roleName: "審查員", problem: nil) == .init(text: "審查員", problem: false, help: nil))
    #expect(RoleStatus.line(roleName: nil, problem: .missing(expected: "審查員"))
            == .init(text: "審查員（沒帶上）", problem: true, help: "用『審查員』開的，但這個 session 沒有帶上角色。"))
    #expect(RoleStatus.line(roleName: nil, problem: .different(expected: "審查員", actual: "文件"))?.text == "審查員（實際是：文件）")
    #expect(RoleStatus.line(roleName: nil, problem: .different(expected: "審查員", actual: nil))?.text == "審查員（實際是：不認得的角色）")
}
