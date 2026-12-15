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
