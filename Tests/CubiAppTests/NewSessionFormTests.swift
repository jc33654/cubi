import Testing
import CubiKit
@testable import cubi

// The 開新 session dialog's decisions, without the dialog: 開始, 接續's choices, a change of folder, and
// what 開始 hands on. Inputs: made-up folders (nothing is read from disk: the folder check is the
// test's own) and the two terminals.

private func form(_ directory: String = "/p/alpha", prompt: String = "", continuing: SessionLaunch.Resume = .none,
                  terminal: TerminalKind? = nil, from: (id: String, directory: String)? = nil) -> NewSessionForm {
    NewSessionForm(directory: directory, prompt: prompt, continuing: continuing, terminal: terminal, from: from)
}

/// A folder check that remembers what it was asked and answers `answer`.
private final class Guard {
    var asked: [String] = []
    let answer: DirectoryGuard.Refusal?
    init(_ answer: DirectoryGuard.Refusal? = nil) { self.answer = answer }
    func check(_ path: String) -> DirectoryGuard.Refusal? {
        asked.append(path)
        return answer
    }
}

@Test func startNeedsAFolder() {
    #expect(!form("").canStart)
    #expect(form("/p/alpha").canStart)
    #expect(form(" ").canStart)   // as before: only empty waits; the folder check says the rest
}

@Test func startAsksTheFolderCheckOnceWithTheFolderAsWritten() {
    // Not tidied first: the check gets what the form holds, trailing slash, `..` and all.
    for written in ["/p/alpha/", "/p/beta/../alpha", "~/p/alpha", "/p/al pha"] {
        let check = Guard()
        _ = form(written).submit(guard: check.check, automatic: .terminal)
        #expect(check.asked == [written], "\(written)")
    }
}

@Test func aFolderTurnedDownStartsNothing() {
    for refusal in [DirectoryGuard.Refusal.guarded("/"), .missing("/nope")] {
        let check = Guard(refusal)
        let result = form("/", prompt: "hi").submit(guard: check.check, automatic: .ghostty)
        guard case .failure(let said) = result else { Issue.record("started: \(refusal)"); continue }
        #expect(said == refusal)
        #expect(check.asked == ["/"])
    }
}

@Test func startHandsOnTheFieldsAsTheyAre() throws {
    let check = Guard()
    let request = try form("/p/alpha", prompt: "  看一下 README \n", continuing: .last, terminal: .ghostty)
        .submit(guard: check.check, automatic: .terminal).get()
    #expect(request.directory == "/p/alpha")
    #expect(request.prompt == "  看一下 README \n")    // not trimmed here: SessionLaunch does that
    #expect(request.resume == .last)
    #expect(request.terminal == .ghostty)
    #expect(request.restricted == nil)
    // No terminal chosen: the automatic one.
    #expect(try form(terminal: nil).submit(guard: Guard().check, automatic: .terminal).get().terminal == .terminal)
    #expect(try form(terminal: nil).submit(guard: Guard().check, automatic: .ghostty).get().terminal == .ghostty)
}

@Test func continuingTheSessionItWasOpenedFromIsOfferedInItsOwnFolderOnly() {
    #expect(form().resumeChoices == [.none, .last])
    // The same folder however it is written: a trailing slash, a `.`, a `..` back into it.
    for written in ["/p/alpha", "/p/alpha/", "/p/./alpha", "/p/beta/../alpha"] {
        #expect(form(written, from: (id: "s1", directory: "/p/alpha")).resumeChoices == [.none, .session("s1"), .last], "\(written)")
    }
    #expect(form("/p/beta", from: (id: "s1", directory: "/p/alpha")).resumeChoices == [.none, .last])
    #expect(!form("", from: (id: "s1", directory: "/p/alpha")).canContinueSession)
}

@Test func anotherFolderLetsGoOfThatSessionButNotOfTheRest() {
    let from = (id: "s1", directory: "/p/alpha")
    // That session chosen, then another folder: back to a new conversation.
    #expect(form("/p/beta", continuing: .session("s1"), from: from).continuingAfterDirectoryChange == .none)
    // The same folder again (written another way): kept.
    #expect(form("/p/alpha/", continuing: .session("s1"), from: from).continuingAfterDirectoryChange == .session("s1"))
    // The project's last conversation, or a new one: kept whatever the folder.
    #expect(form("/p/beta", continuing: .last, from: from).continuingAfterDirectoryChange == .last)
    #expect(form("/p/beta", continuing: .none, from: from).continuingAfterDirectoryChange == .none)
    #expect(form("/p/beta", continuing: .last).continuingAfterDirectoryChange == .last)
}

// MARK: - 角色 (C4b). Made-up roles; nothing is read from the role store.

private let reviewer = RoleCard(id: "reviewer", name: "審查員", summary: "挑錯", duties: "Review only.", model: .opus)
private let writer = RoleCard(id: "writer", name: "文件", duties: "Write docs.")

private func roleForm(continuing: SessionLaunch.Resume = .none, fromRoleID: String? = nil, roles: [RoleCard] = [reviewer, writer],
                      role: String? = nil) -> NewSessionForm {
    var f = form("/p/alpha", continuing: continuing, from: (id: "s1", directory: "/p/alpha"))
    f.fromRoleID = fromRoleID
    f.roles = roles
    f.role = role
    return f
}

@Test func aNewConversationTakesTheChosenRoleOrNone() {
    #expect(roleForm().roleLock == nil)
    #expect(roleForm().launchRole == nil)
    #expect(roleForm(role: "writer").launchRole == writer)
    // A role chosen and since deleted (the store changed under the open dialog): none.
    #expect(roleForm(roles: [reviewer], role: "writer").launchRole == nil)
    #expect(roleForm(role: "writer").roleLockNote == nil)
}

@Test func continuingThatSessionKeepsTheRoleItBeganIn() {
    let f = roleForm(continuing: .session("s1"), fromRoleID: "reviewer", role: "writer")
    #expect(f.roleLock == .continued(reviewer))
    #expect(f.launchRole == reviewer)   // whatever was chosen before: the session's own
    #expect(f.roleLockNote == "接續的對話沿用它開始時的角色，不能換。")
}

@Test func continuingThatSessionWhoseRoleIsGoneOrWhichHadNone() {
    let gone = roleForm(continuing: .session("s1"), fromRoleID: "deleted-one", role: "writer")
    #expect(gone.roleLock == .deleted)
    #expect(gone.launchRole == nil)
    #expect(gone.roleLockNote == "這段對話開始時的角色已經刪了，接續時不帶角色。")
    let none = roleForm(continuing: .session("s1"), fromRoleID: nil, role: "writer")
    #expect(none.roleLock == NewSessionForm.RoleLock.none)
    #expect(none.launchRole == nil)
    #expect(none.roleLockNote == "這段對話開始時沒有角色，接續時不帶角色。")
}

@Test func continuingTheLastConversationNeverTakesARole() throws {
    // SessionLauncher refuses a role with .last; the form never hands one on (reviewer, C4b-1).
    for fromRoleID in [nil, "reviewer"] as [String?] {
        for role in [nil, "writer", "reviewer"] as [String?] {
            let f = roleForm(continuing: .last, fromRoleID: fromRoleID, role: role)
            #expect(f.roleLock == .unknownConversation)
            #expect(try f.submit(guard: Guard().check, automatic: .ghostty).get().role == nil)
        }
    }
    #expect(roleForm(continuing: .last).roleLockNote
            == "接續上次的對話時不能選角色。那段對話原本有角色的話，壓縮對話之後就不再帶；要保留角色，請從島上那個 session 選「接續」。")
}

@Test func whatStartHandsOnOpensTheSessionInThatRole() throws {
    let request = try roleForm(role: "reviewer").submit(guard: Guard().check, automatic: .ghostty).get()
    #expect(request.role == reviewer)
    #expect(request.restricted == nil)
    // Down to the line typed (SessionLauncher writes the duties to this file first).
    let file = "/h/.cubi/launch/" + SessionLaunch.roleFileName(id: reviewer.id, duties: reviewer.duties)
    let role = try #require(request.role)
    #expect(SessionLaunch.command(directory: request.directory, prompt: request.prompt, resume: request.resume,
                                  role: .init(id: role.id, model: role.model, dutiesFile: file))
            == "cd '/p/alpha' && CUBI_ROLE=reviewer claude --append-system-prompt-file '\(file)' --model 'opus'")
    // Continued: the session's role goes with --resume.
    let continued = try roleForm(continuing: .session("s1"), fromRoleID: "reviewer").submit(guard: Guard().check, automatic: .ghostty).get()
    #expect(continued.role == reviewer && continued.resume == .session("s1"))
    // No role: as before.
    #expect(try form().submit(guard: Guard().check, automatic: .ghostty).get().role == nil)
}

@Test func withNoRolesTheRowSaysWhereToAddOneWhateverIsContinued() {
    // Nothing to choose or to lock: no menu and no lock note, even when a conversation is continued.
    for continuing in [SessionLaunch.Resume.none, .session("s1"), .last] {
        for fromRoleID in [nil, "reviewer"] as [String?] {
            #expect(roleForm(continuing: continuing, fromRoleID: fromRoleID, roles: []).roleRow == .noRoles, "\(continuing) \(fromRoleID ?? "-")")
            var unreadable = roleForm(continuing: continuing, fromRoleID: fromRoleID, roles: [])
            unreadable.rolesUnreadable = true
            #expect(unreadable.roleRow == .unreadable)
            #expect(unreadable.launchRole == nil)
        }
    }
}

@Test func withRolesTheRowIsTheMenuAndItsLine() {
    #expect(roleForm().roleRow == .menu(locked: false, note: nil))
    #expect(roleForm(role: "reviewer").roleRow == .menu(locked: false, note: "挑錯 · opus"))
    #expect(roleForm(role: "writer").roleRow == .menu(locked: false, note: "模型：沿用 Claude Code 的設定"))
    #expect(roleForm(continuing: .session("s1"), fromRoleID: "reviewer").roleRow
            == .menu(locked: true, note: "接續的對話沿用它開始時的角色，不能換。"))
    #expect(roleForm(continuing: .last, role: "writer").roleRow
            == .menu(locked: true, note: "接續上次的對話時不能選角色。那段對話原本有角色的話，壓縮對話之後就不再帶；要保留角色，請從島上那個 session 選「接續」。"))
}
