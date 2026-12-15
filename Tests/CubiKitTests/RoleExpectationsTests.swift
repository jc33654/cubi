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
    var e = expecting()
    #expect(e.match(sessionID: "s1", directory: "/Users/me/p", source: "startup", isNew: true, roleID: nil, at: 103) == .missing(expected: "reviewer"))
    e = expecting()
    #expect(e.match(sessionID: "s1", directory: "/Users/me/p", source: "startup", isNew: true, roleID: "writer", at: 103)
            == .different(expected: "reviewer", got: "writer"))
}

@Test func aValueThatIsNotARoleIdIsMissing() throws {
    // The relay forwards CUBI_ROLE as it is; Cubi reads anything but a role id as none (LenientRoleID).
    let line = #"{"v":1,"agent":"claude-code","event":"SessionStart","tool":null,"pid":1,"ppid":2,"client":{"term_program":"ghostty","bundle_id":"com.mitchellh.ghostty","term_session_id":null,"tty":"/dev/ttys004","cubi_role":42},"payload":{"hook_event_name":"SessionStart","session_id":"test"}}"#
    let client = try HookEnvelope.parse(Data(line.utf8)).client
    #expect(client.role != nil)   // there, but no id: `role != nil` would say it has one
    var e = expecting()
    #expect(e.match(sessionID: "s1", directory: "/Users/me/p", source: "startup", isNew: true, roleID: client.roleID, at: 103) == .missing(expected: "reviewer"))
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
    #expect(e.match(sessionID: "copy", directory: "/Users/me/p", source: "resume", isNew: true, roleID: nil, at: 102) == .missing(expected: "reviewer"))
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
    #expect(e.expire(now: 161).map(\.roleID) == ["late"])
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
}
