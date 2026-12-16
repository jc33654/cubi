import Foundation
import Testing
@testable import CubiKit

// C4b: a session Cubi opened in a role is checked when its SessionStart comes.

private func expecting(_ directory: String = "/Users/me/p", _ roleID: String = "reviewer", resuming: String? = nil, at: Double = 100) -> RoleExpectations {
    var e = RoleExpectations()
    e.record(.init(directory: directory, roleID: roleID, resuming: resuming, at: at))
    return e
}

@Test func aNewSessionThatCarriesItsRole() {
    var e = expecting()
    #expect(e.match(sessionID: "s1", directory: "/Users/me/p", source: "startup", isNew: true, roleID: "reviewer", at: 103) == .carried("reviewer"))
    #expect(e.waiting.isEmpty)
}

@Test func aNewSessionWithoutItsRoleOrWithAnother() {
    // C5b: a candidate at once; MISSING or DIFFERENT only when the time is up with it the only one.
    var e = expecting()
    #expect(e.match(sessionID: "s1", directory: "/Users/me/p", source: "startup", isNew: true, roleID: nil, at: 103) == .candidate(expected: "reviewer", got: nil))
    #expect(e.expire(now: 161).map(\.verdict) == [.missing(expected: "reviewer")])
    e = expecting()
    #expect(e.match(sessionID: "s1", directory: "/Users/me/p", source: "startup", isNew: true, roleID: "writer", at: 103)
            == .candidate(expected: "reviewer", got: "writer"))
    #expect(e.expire(now: 161).map(\.verdict) == [.different(expected: "reviewer", got: "writer")])
}

@Test func aValueThatIsNotARoleIdIsMissing() throws {
    // The relay forwards CUBI_ROLE as it is; Cubi reads anything but a role id as none (LenientRoleID).
    let line = #"{"v":1,"agent":"claude-code","event":"SessionStart","tool":null,"pid":1,"ppid":2,"client":{"term_program":"ghostty","bundle_id":"com.mitchellh.ghostty","term_session_id":null,"tty":"/dev/ttys004","cubi_role":42},"payload":{"hook_event_name":"SessionStart","session_id":"test"}}"#
    let client = try HookEnvelope.parse(Data(line.utf8)).client
    #expect(client.role != nil)   // there, but no id: `role != nil` would say it has one
    var e = expecting()
    #expect(e.match(sessionID: "s1", directory: "/Users/me/p", source: "startup", isNew: true, roleID: client.roleID, at: 103) == .candidate(expected: "reviewer", got: nil))
    #expect(e.expire(now: 161).map(\.verdict) == [.missing(expected: "reviewer")])
}

@Test func theSameFolderHoweverItIsWritten() {
    var e = expecting("/Users/me/p/")
    #expect(e.match(sessionID: "s1", directory: "/Users/me/./p", source: "startup", isNew: true, roleID: "reviewer", at: 103) == .carried("reviewer"))
}

@Test func anotherFolderIsNotThisLaunch() {
    var e = expecting()
    #expect(e.match(sessionID: "s1", directory: "/Users/me/q", source: "startup", isNew: true, roleID: nil, at: 103) == nil)
    #expect(e.match(sessionID: "s1", directory: nil, source: "startup", isNew: true, roleID: nil, at: 103) == nil)
    #expect(e.waiting.count == 1)
}

@Test func anotherSessionClearingOrCompactingInTheFolderIsNotThisLaunch() {
    var e = expecting()
    for source in ["clear", "compact", "fork", "resume", nil] as [String?] {
        #expect(e.match(sessionID: "old", directory: "/Users/me/p", source: source, isNew: false, roleID: nil, at: 101) == nil)
        // /clear and fork go on under a new session id: new to Cubi, still not this launch.
        #expect(e.match(sessionID: "new-\(source ?? "nil")", directory: "/Users/me/p", source: source, isNew: true, roleID: nil, at: 101) == nil)
    }
    // A startup of a session Cubi already knows is not a new one either.
    #expect(e.match(sessionID: "old", directory: "/Users/me/p", source: "startup", isNew: false, roleID: nil, at: 101) == nil)
    // The one that was opened still matches afterwards.
    #expect(e.match(sessionID: "new", directory: "/Users/me/p", source: "startup", isNew: true, roleID: "reviewer", at: 104) == .carried("reviewer"))
}

@Test func continuingASessionMatchesItsResume() {
    var e = expecting(resuming: "s0")
    #expect(e.match(sessionID: "s0", directory: "/Users/me/p", source: "startup", isNew: false, roleID: "reviewer", at: 101) == nil)
    #expect(e.match(sessionID: "other", directory: "/Users/me/p", source: "resume", isNew: false, roleID: "reviewer", at: 101) == nil)
    #expect(e.match(sessionID: "s0", directory: "/Users/me/p", source: "resume", isNew: false, roleID: "reviewer", at: 102) == .carried("reviewer"))
    // claude may continue it as a copy, under a new id.
    e = expecting(resuming: "s0")
    #expect(e.match(sessionID: "copy", directory: "/Users/me/p", source: "resume", isNew: true, roleID: nil, at: 102) == .candidate(expected: "reviewer", got: nil))
    let settled = e.expire(now: 161)
    #expect(settled.map(\.verdict) == [.missing(expected: "reviewer")] && settled.map(\.sessionID) == ["copy"])
}

@Test func tooLateOrBeforeTheLaunchIsNotIt() {
    var e = expecting(at: 100)
    #expect(e.match(sessionID: "s1", directory: "/Users/me/p", source: "startup", isNew: true, roleID: "reviewer", at: 99) == nil)
    #expect(e.match(sessionID: "s1", directory: "/Users/me/p", source: "startup", isNew: true, roleID: "reviewer", at: 100 + RoleExpectations.timeout + 1) == nil)
    #expect(e.match(sessionID: "s1", directory: "/Users/me/p", source: "startup", isNew: true, roleID: "reviewer", at: 100 + RoleExpectations.timeout) == .carried("reviewer"))
}

@Test func twoLaunchesInOneFolderAreMatchedInTheOrderTheyWereMade() {
    var e = RoleExpectations()
    e.record(.init(directory: "/p", roleID: "first", resuming: nil, at: 100))
    e.record(.init(directory: "/p", roleID: "second", resuming: nil, at: 101))
    #expect(e.match(sessionID: "a", directory: "/p", source: "startup", isNew: true, roleID: "first", at: 102) == .carried("first"))
    #expect(e.match(sessionID: "b", directory: "/p", source: "startup", isNew: true, roleID: "second", at: 103) == .carried("second"))
}

@Test func launchesNotAnsweredInTimeExpireOnce() {
    var e = RoleExpectations()
    e.record(.init(directory: "/p", roleID: "late", resuming: nil, at: 100))
    e.record(.init(directory: "/q", roleID: "fresh", resuming: nil, at: 150))
    #expect(e.expire(now: 100 + RoleExpectations.timeout).isEmpty)
    let late = e.expire(now: 161)
    #expect(late.map(\.expectation.roleID) == ["late"])
    #expect(late.map(\.verdict) == [.notStarted(expected: "late")])
    #expect(e.expire(now: 161).isEmpty)
    #expect(e.waiting.map(\.roleID) == ["fresh"])
}

@Test func aLaunchThatNeverReachedATerminalIsTakenBack() {
    var e = RoleExpectations()
    let x = RoleExpectations.Expectation(directory: "/p", roleID: "r", resuming: nil, at: 100)
    e.record(x)
    e.discard(x)
    #expect(e.waiting.isEmpty)
}

@Test func theLogSaysIdsOnly() {
    #expect(RoleExpectations.Verdict.carried("r").logText == "carried r")
    #expect(RoleExpectations.Verdict.missing(expected: "r").logText == "MISSING expected r")
    #expect(RoleExpectations.Verdict.different(expected: "r", got: "w").logText == "DIFFERENT expected r got w")
    #expect(RoleExpectations.Verdict.candidate(expected: "r", got: nil).logText == "candidate for r (came with none), waiting")
    #expect(RoleExpectations.Verdict.several(expected: "r", count: 2).logText == "not known: 2 sessions without r")
    #expect(RoleExpectations.Verdict.notStarted(expected: "r").logText == "no session started for r")
}

// MARK: - C5b: better no mark than a wrong one

@Test func aSessionWithoutTheRoleThenTheLaunchItselfMarksNothing() {
    // claude typed in another tab of the folder came first: a candidate; then Cubi's own, with the role.
    var e = expecting()
    #expect(e.match(sessionID: "typed", directory: "/Users/me/p", source: "startup", isNew: true, roleID: nil, at: 101) == .candidate(expected: "reviewer", got: nil))
    #expect(e.match(sessionID: "cubi", directory: "/Users/me/p", source: "startup", isNew: true, roleID: "reviewer", at: 103) == .carried("reviewer"))
    #expect(e.waiting.isEmpty)
    #expect(e.expire(now: 161).isEmpty)   // nothing left to settle: the candidate went with it
}

@Test func twoSessionsWithoutTheRoleAreNotKnown() {
    var e = expecting()
    _ = e.match(sessionID: "a", directory: "/Users/me/p", source: "startup", isNew: true, roleID: nil, at: 101)
    _ = e.match(sessionID: "b", directory: "/Users/me/p", source: "startup", isNew: true, roleID: nil, at: 102)
    _ = e.match(sessionID: "b", directory: "/Users/me/p", source: "startup", isNew: true, roleID: nil, at: 102)   // counted once
    let settled = e.expire(now: 161)
    #expect(settled.map(\.verdict) == [.several(expected: "reviewer", count: 2)])
    #expect(settled.map(\.sessionID) == [nil])
}

@Test func theRoleSettlesOnlyItsOwnLaunch() {
    var e = RoleExpectations()
    e.record(.init(directory: "/p", roleID: "reviewer", resuming: nil, at: 100))
    e.record(.init(directory: "/q", roleID: "reviewer", resuming: nil, at: 100))
    _ = e.match(sessionID: "p-typed", directory: "/p", source: "startup", isNew: true, roleID: nil, at: 101)
    // Another folder's launch carried: /p's launch and its candidate are untouched.
    #expect(e.match(sessionID: "q", directory: "/q", source: "startup", isNew: true, roleID: "reviewer", at: 102) == .carried("reviewer"))
    #expect(e.waiting.map(\.directory) == ["/p"])
    #expect(e.waiting.first?.candidates == [.init(sessionID: "p-typed", roleID: nil)])
    // The same folder, another role's launch: carrying `writer` leaves `reviewer`'s candidate.
    var f = RoleExpectations()
    f.record(.init(directory: "/p", roleID: "reviewer", resuming: nil, at: 100))
    f.record(.init(directory: "/p", roleID: "writer", resuming: nil, at: 100))
    _ = f.match(sessionID: "typed", directory: "/p", source: "startup", isNew: true, roleID: nil, at: 101)
    #expect(f.match(sessionID: "w", directory: "/p", source: "startup", isNew: true, roleID: "writer", at: 102) == .carried("writer"))
    #expect(f.waiting.map(\.roleID) == ["reviewer"])
    #expect(f.waiting.first?.candidates.map(\.sessionID) == ["typed"])
}

@Test func launchesOverlappingInAFolderAreBothAmbiguous() {
    var e = RoleExpectations()
    e.record(.init(directory: "/p", roleID: "first", resuming: nil, at: 100))
    e.record(.init(directory: "/p/", roleID: "second", resuming: nil, at: 130))
    e.record(.init(directory: "/q", roleID: "other", resuming: nil, at: 130))
    #expect(e.waiting.map(\.ambiguous) == [true, true, false])
    // Both settle ambiguous, whichever way they end.
    _ = e.match(sessionID: "x", directory: "/p", source: "startup", isNew: true, roleID: nil, at: 131)
    #expect(e.expire(now: 300).map(\.expectation.ambiguous) == [true, true, false])
    // A launch recorded after the first one was settled is not.
    var f = RoleExpectations()
    f.record(.init(directory: "/p", roleID: "first", resuming: nil, at: 100))
    _ = f.match(sessionID: "a", directory: "/p", source: "startup", isNew: true, roleID: "first", at: 102)
    f.record(.init(directory: "/p", roleID: "second", resuming: nil, at: 110))
    #expect(f.waiting.map(\.ambiguous) == [false])
    // One recorded more than the timeout after a launch still waiting is not either.
    var g = RoleExpectations()
    g.record(.init(directory: "/p", roleID: "first", resuming: nil, at: 100))
    g.record(.init(directory: "/p", roleID: "second", resuming: nil, at: 100 + RoleExpectations.timeout + 1))
    #expect(g.waiting.map(\.ambiguous) == [false, false])
}
