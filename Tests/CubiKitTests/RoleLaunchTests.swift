import CryptoKit
import Foundation
import Testing
@testable import CubiKit

// C4a: a session opened in a role (no caller yet: C4b wires the new-session window to it).

private let restricted = SessionLaunch.Restricted(settingsFile: "/s/r.json", readDirs: ["/r"], allowedTools: ["Bash(/c --tool-run t a:*)"])

/// Made by `SessionLaunch.command` at 3be978f, before this change, and pasted as it printed them
/// (cubi-review 04/c4a/no-role-pins.tsv): a session without a role is opened exactly as before.
private let pinsBeforeRoles: [(restricted: Bool, resume: SessionLaunch.Resume, prompt: String?, command: String)] = [
    (false, .none, nil, #"cd '/Users/me/My Project' && claude"#),
    (false, .none, "it's a test", #"cd '/Users/me/My Project' && claude -- 'it'\''s a test'"#),
    (false, .last, nil, #"cd '/Users/me/My Project' && claude --continue"#),
    (false, .last, "it's a test", #"cd '/Users/me/My Project' && claude --continue -- 'it'\''s a test'"#),
    (false, .session("abc-1"), nil, #"cd '/Users/me/My Project' && claude --resume 'abc-1'"#),
    (false, .session("abc-1"), "it's a test", #"cd '/Users/me/My Project' && claude --resume 'abc-1' -- 'it'\''s a test'"#),
    (true, .none, nil, #"cd '/Users/me/My Project' && claude --restricted --permission-mode dontAsk --strict-mcp-config --disable-slash-commands --tools 'Read,Grep,Glob,Bash' --settings '/s/r.json' --add-dir '/r' --allowedTools 'Bash(/c --tool-run t a:*)' --"#),
    (true, .none, "it's a test", #"cd '/Users/me/My Project' && claude --restricted --permission-mode dontAsk --strict-mcp-config --disable-slash-commands --tools 'Read,Grep,Glob,Bash' --settings '/s/r.json' --add-dir '/r' --allowedTools 'Bash(/c --tool-run t a:*)' -- 'it'\''s a test'"#),
    (true, .last, nil, #"cd '/Users/me/My Project' && claude --restricted --permission-mode dontAsk --strict-mcp-config --disable-slash-commands --tools 'Read,Grep,Glob,Bash' --settings '/s/r.json' --add-dir '/r' --allowedTools 'Bash(/c --tool-run t a:*)' --continue --"#),
    (true, .last, "it's a test", #"cd '/Users/me/My Project' && claude --restricted --permission-mode dontAsk --strict-mcp-config --disable-slash-commands --tools 'Read,Grep,Glob,Bash' --settings '/s/r.json' --add-dir '/r' --allowedTools 'Bash(/c --tool-run t a:*)' --continue -- 'it'\''s a test'"#),
    (true, .session("abc-1"), nil, #"cd '/Users/me/My Project' && claude --restricted --permission-mode dontAsk --strict-mcp-config --disable-slash-commands --tools 'Read,Grep,Glob,Bash' --settings '/s/r.json' --add-dir '/r' --allowedTools 'Bash(/c --tool-run t a:*)' --resume 'abc-1' --"#),
    (true, .session("abc-1"), "it's a test", #"cd '/Users/me/My Project' && claude --restricted --permission-mode dontAsk --strict-mcp-config --disable-slash-commands --tools 'Read,Grep,Glob,Bash' --settings '/s/r.json' --add-dir '/r' --allowedTools 'Bash(/c --tool-run t a:*)' --resume 'abc-1' -- 'it'\''s a test'"#),
]

@Test func withoutARoleTheCommandIsWhatItWasBeforeRoles() {
    for pin in pinsBeforeRoles {
        #expect(SessionLaunch.command(directory: "/Users/me/My Project", prompt: pin.prompt, resume: pin.resume,
                                      restricted: pin.restricted ? restricted : nil) == pin.command)
    }
}

private let file = "/Users/me/.cubi/launch/role-reviewer-0123456789abcdef.txt"

private func role(_ id: String = "reviewer", _ model: RoleModel = .inherit) -> SessionLaunch.RoleLaunch {
    SessionLaunch.RoleLaunch(id: id, model: model, dutiesFile: file)
}

@Test func aRoleIsItsFileAndItsIdForThisOneCommand() {
    #expect(SessionLaunch.command(directory: "/Users/me/My Project", prompt: nil, resume: .none, role: role())
            == "cd '/Users/me/My Project' && CUBI_ROLE=reviewer claude --append-system-prompt-file '\(file)'")
    #expect(SessionLaunch.command(directory: "/p", prompt: "it's a test", resume: .last, role: role("role-1a2b3c4d", .opus))
            == #"cd '/p' && CUBI_ROLE=role-1a2b3c4d claude --append-system-prompt-file '/Users/me/.cubi/launch/role-reviewer-0123456789abcdef.txt' --model 'opus' --continue -- 'it'\''s a test'"#)
    #expect(SessionLaunch.command(directory: "/p", prompt: nil, resume: .session("abc-1"), role: role("a", .fable))
            == "cd '/p' && CUBI_ROLE=a claude --append-system-prompt-file '\(file)' --model 'fable' --resume 'abc-1'")
}

@Test func theModelIsPassedOnlyWhenItIsNotInherited() {
    for model in RoleModel.allCases {
        let cmd = SessionLaunch.command(directory: "/p", prompt: nil, resume: .none, role: role("r", model)) ?? ""
        #expect(cmd.contains("--model") == (model != .inherit))
        if model != .inherit { #expect(cmd.hasSuffix("--model '\(model.rawValue)'")) }
    }
}

@Test func theRoleIsNeverExportedIntoTheTabsShell() {
    for resume in [SessionLaunch.Resume.none, .last, .session("x")] {
        for prompt in [nil, "hi"] as [String?] {
            let cmd = SessionLaunch.command(directory: "/p", prompt: prompt, resume: resume, role: role()) ?? ""
            #expect(!cmd.contains("export"))
            // Typed or read from a file (`typed`), it is the same line, so neither way exports it.
            let typed = SessionLaunch.typed(cmd + String(repeating: " ", count: SessionLaunch.maxTypedBytes), scriptPath: "/s.sh")
            #expect(typed.script?.contains("export") == false)
        }
    }
}

@Test func anIdThatIsNotOneOpensNothing() {
    for id in ["", "Reviewer", "a b", "a;rm -rf x", "a$(x)", "r\n", String(repeating: "a", count: RoleCard.idLimit + 1)] {
        #expect(SessionLaunch.command(directory: "/p", prompt: nil, resume: .none, role: role(id)) == nil)
    }
}

@Test func aQuoteInTheFilePathCannotLeaveItsArgument() {
    let r = SessionLaunch.RoleLaunch(id: "r", model: .inherit, dutiesFile: "/h/it's.txt")
    #expect(SessionLaunch.command(directory: "/p", prompt: nil, resume: .none, role: r)
            == #"cd '/p' && CUBI_ROLE=r claude --append-system-prompt-file '/h/it'\''s.txt'"#)
}

// MARK: - The duties file

@Test func theFileNameIsTheRoleAndItsText() {
    // SHA-256("abc") begins ba7816bf8f01cfea (FIPS 180-2 test vector).
    #expect(SessionLaunch.roleFileName(id: "reviewer", duties: "abc") == "role-reviewer-ba7816bf8f01cfea.txt")
    #expect(SessionLaunch.roleFileName(id: "reviewer", duties: "abd") != SessionLaunch.roleFileName(id: "reviewer", duties: "abc"))
    #expect(SessionLaunch.roleFileName(id: "other", duties: "abc") == "role-other-ba7816bf8f01cfea.txt")
}

private func tempDir() throws -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("cubi-rolefile-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
    return d
}

private func mode(_ url: URL) throws -> Int {
    (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1
}

private func modified(_ url: URL) throws -> Date? {
    try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
}

@Test func theDutiesAreWrittenAsTheyAreForTheUserOnly() throws {
    let root = try tempDir(), dir = root.appendingPathComponent("launch")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
    let duties = "It's \"quoted\"\nline two $(whoami) `id` \\ end"
    let url = dir.appendingPathComponent(SessionLaunch.roleFileName(id: "r", duties: duties))
    try SessionLaunch.writeRoleFile(duties, to: url)
    #expect(try String(contentsOf: url, encoding: .utf8) == duties)
    #expect(try mode(url) == 0o600)
    #expect(try mode(dir) == 0o700)
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == [url.lastPathComponent])
    try FileManager.default.removeItem(at: root)
}

@Test func theSameTextIsOnlyTouchedAndAnotherReplacesIt() throws {
    let root = try tempDir(), url = root.appendingPathComponent("role-r-x.txt")
    let first = Date(timeIntervalSince1970: 1_800_000_000), later = first.addingTimeInterval(86400)
    try SessionLaunch.writeRoleFile("one", to: url, now: first)
    try FileManager.default.setAttributes([.modificationDate: first], ofItemAtPath: url.path)
    try SessionLaunch.writeRoleFile("one", to: url, now: later)
    #expect(try modified(url) == later)
    try SessionLaunch.writeRoleFile("two", to: url, now: later)
    #expect(try String(contentsOf: url, encoding: .utf8) == "two")
    #expect(try mode(url) == 0o600)
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["role-r-x.txt"])
    try FileManager.default.removeItem(at: root)
}

@Test func onlyRoleFilesNoLongerInUseForThirtyDaysAreCleared() throws {
    let root = try tempDir(), fm = FileManager.default
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let files: [(name: String, daysAgo: Double, stays: Bool)] = [
        ("role-a-current.txt", 90, true),   // a role's current text: kept however old
        ("role-a-old.txt", 31, false),      // an older text, unused for a month
        ("role-b-old.txt", 29, true),       // an older text a session may still read
        ("role-c.md", 90, true),            // not a role file
        ("prompt.txt", 90, true),
        ("x.sh", 90, true),                 // writeScript's, cleared there
    ]
    for f in files {
        let url = root.appendingPathComponent(f.name)
        #expect(fm.createFile(atPath: url.path, contents: Data("x".utf8)))
        try fm.setAttributes([.modificationDate: now.addingTimeInterval(-f.daysAgo * 86400)], ofItemAtPath: url.path)
    }
    SessionLaunch.clearRoleFiles(in: root, keeping: ["role-a-current.txt"], now: now)
    let left = Set(try fm.contentsOfDirectory(atPath: root.path))
    for f in files { #expect(left.contains(f.name) == f.stays, "\(f.name)") }
    try fm.removeItem(at: root)
}

// MARK: - What the relay sends back: client.cubi_role

/// The request in docs/protocol.md, as a relay without this field sends it.
private let oldRelay = #"{"v":1,"agent":"claude-code","event":"SessionStart","tool":null,"pid":123,"ppid":122,"client":{"term_program":"ghostty","bundle_id":"com.mitchellh.ghostty","term_session_id":null,"tty":"/dev/ttys009"},"payload":{"hook_event_name":"SessionStart","session_id":"s-1","cwd":"/p","source":"startup"}}"#

private func withRole(_ json: String) -> String {
    oldRelay.replacingOccurrences(of: #""tty":"/dev/ttys009"}"#, with: #""tty":"/dev/ttys009","cubi_role":"# + json + "}")
}

@Test func anOldRelayMeansNoRole() throws {
    let e = try HookEnvelope.parse(Data(oldRelay.utf8))
    #expect(e.client.roleID == nil)
    #expect(e.client.role == nil)
}

@Test func aValidRoleIdIsRead() throws {
    let e = try HookEnvelope.parse(Data(withRole(#""role-1a2b3c4d""#).utf8))
    #expect(e.client.roleID == "role-1a2b3c4d")
}

@Test func anythingElseIsNoRoleAndTheRestOfTheLineStillReads() throws {
    let base = try HookEnvelope.parse(Data(oldRelay.utf8))
    for bad in [#""Role""#, #""a;b""#, #""""#, "\"" + String(repeating: "a", count: RoleCard.idLimit + 1) + "\"", "42", "{}", "[]", "true", "null"] {
        let e = try HookEnvelope.parse(Data(withRole(bad).utf8))
        #expect(e.client.roleID == nil, "\(bad)")
        var same = e
        same.client.role = nil
        #expect(same == base, "\(bad)")
    }
}

/// What cubi-hook (this change, under a fake HOME with --capture) wrote, pid and ppid replaced by 1 and 2
/// (cubi-review 04/c4a/hook-capture.txt): none, a role, and a value that is not one.
private let relayed = [
    #"{"v":1,"agent":"claude-code","event":"SessionStart","tool":null,"pid":1,"ppid":2,"client":{"term_program":"ghostty","bundle_id":"com.mitchellh.ghostty","term_session_id":null,"tty":"/dev/ttys004"},"payload":{"hook_event_name":"SessionStart","session_id":"test"}}"#,
    #"{"v":1,"agent":"claude-code","event":"SessionStart","tool":null,"pid":1,"ppid":2,"client":{"term_program":"ghostty","bundle_id":"com.mitchellh.ghostty","term_session_id":null,"tty":"/dev/ttys004","cubi_role":"role-1a2b3c4d"},"payload":{"hook_event_name":"SessionStart","session_id":"test"}}"#,
    #"{"v":1,"agent":"claude-code","event":"SessionStart","tool":null,"pid":1,"ppid":2,"client":{"term_program":"ghostty","bundle_id":"com.mitchellh.ghostty","term_session_id":null,"tty":"/dev/ttys004","cubi_role":"a\"b\\c"},"payload":{"hook_event_name":"SessionStart","session_id":"test"}}"#,
]

@Test func whatTheRelayWritesIsRead() throws {
    let lines = try relayed.map { try HookEnvelope.parse(Data($0.utf8)) }
    #expect(lines.map(\.client.roleID) == [nil, "role-1a2b3c4d", nil])
    var noRole = lines[1]
    noRole.client.role = nil
    #expect(noRole == lines[0])
    noRole = lines[2]
    noRole.client.role = nil
    #expect(noRole == lines[0])
}

@Test func theSessionKeepsTheRoleItWasOpenedIn() throws {
    let e = try HookEnvelope.parse(Data(withRole(#""role-1a2b3c4d""#).utf8))
    let decoded = try #require(ClaudeCodeDecoder.decode(e))
    var store = SessionStore()
    _ = store.apply(decoded, now: 1)
    #expect(store.sessions["s-1"]?.client.roleID == "role-1a2b3c4d")
}
