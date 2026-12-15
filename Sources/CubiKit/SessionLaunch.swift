import CryptoKit
import Foundation

/// The shell line that starts a Claude Code session in a directory, typed into a terminal the
/// app opens (Ghostty's initial input or Terminal.app's `do script`). Everything user-supplied is
/// single-quoted so the shell passes it through untouched, and the prompt comes after `--` so a
/// first message that starts with `-` is not taken for an option.
public enum SessionLaunch {
    public enum Resume: Hashable, Sendable {
        case none
        /// `--continue`: the most recent conversation in that directory, whichever it is.
        case last
        /// `--resume <id>`: this one.
        case session(String)
    }

    /// A session that takes nothing from the user's own settings: no allow rules (every command
    /// is asked about), no MCP servers, file tools confined to the directory and `readDirs`.
    /// For sessions whose first prompt points at text other people wrote.
    public struct Restricted: Equatable, Sendable {
        /// The settings file Cubi writes for the session (`ClaudeHookInstaller.restrictedSettings`):
        /// it switches the auto and bypass permission modes off, carries the user's deny rules,
        /// and, where they are installed, Cubi's hooks. Always there: without it the session
        /// could be put back into a mode that runs commands unasked.
        public var settingsFile: String
        /// Directories besides the working one the file tools may read.
        public var readDirs: [String]
        /// The permission rules for what the session may run unasked (`allowRule`): made by the
        /// app from action names, never handed in by a plugin. Everything else is refused.
        public var allowedTools: [String]

        public init(settingsFile: String, readDirs: [String], allowedTools: [String] = []) {
            self.settingsFile = settingsFile
            self.readDirs = readDirs
            self.allowedTools = allowedTools
        }
    }

    /// The only tools a restricted session gets. Fixed here: a plugin asks for the mode, never for flags.
    public static let restrictedTools = "Read,Grep,Glob,Bash"

    /// The rule that lets a restricted session run one action of one plugin through this cubi,
    /// and nothing else: only a single command that begins `<cubi> --tool-run <tool> <action>`
    /// followed by its arguments (the action name is matched whole: `review.updateX` is not
    /// `review.update`; a `cd … &&` in front, a `&&`, `;` or `|` behind, or a here-document all
    /// make the whole line refused — tried against Claude Code 2.1.322).
    /// The rule is matched against the command line as the session writes it, so the path is
    /// spelled exactly as plugins are told it (`CUBI_BIN`), and it must not need quoting: nil for
    /// a path, plugin id or action with anything but letters, digits, `/`, `.`, `_`, `-` in it
    /// (then the session is not opened at all, rather than opened with a rule that may not hold).
    public static func allowRule(cubi: String, tool: String, action: String) -> String? {
        guard isPlainPath(cubi), isPlain(tool), isPlain(action), !tool.contains("/"), !action.contains("/") else { return nil }
        return "Bash(\(cubi) --tool-run \(tool) \(action):*)"
    }

    /// An absolute path an allow rule can name as is (see `allowRule`); false means the install
    /// location, not the plugin, keeps a restricted session from running plugin actions.
    public static func isPlainPath(_ path: String) -> Bool { path.hasPrefix("/") && isPlain(path) }

    private static func isPlain(_ s: String) -> Bool {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789/._-")
        return !s.isEmpty && s.unicodeScalars.allSatisfy(plain.contains)
    }

    public static func command(directory: String, prompt: String?, resume: Resume, restricted: Restricted? = nil) -> String {
        line(directory: directory, prompt: prompt, resume: resume, restricted: restricted, role: nil)
    }

    /// A role to open a session in (`RoleCard`, 0.4). Its duties are never put on the command line, where
    /// `ps` and the shell's history would show them: Claude Code reads them from `dutiesFile`
    /// (`--append-system-prompt-file`, see `roleFileName`).
    public struct RoleLaunch: Equatable, Sendable {
        public var id: String
        public var model: RoleModel
        public var dutiesFile: String

        public init(id: String, model: RoleModel, dutiesFile: String) {
            self.id = id
            self.model = model
            self.dutiesFile = dutiesFile
        }
    }

    /// `command` for a session opened in a role: `CUBI_ROLE=<id>` for this one command only (no `export`:
    /// a typed line would leave it in the tab's shell for every claude started there later), so the
    /// relay can tell Cubi the role. There is no `restricted` here: a restricted session never takes a
    /// role. nil when the id is not one (`RoleCard.isValidID`): it goes on the line unquoted.
    public static func command(directory: String, prompt: String?, resume: Resume, role: RoleLaunch) -> String? {
        guard RoleCard.isValidID(role.id) else { return nil }
        return line(directory: directory, prompt: prompt, resume: resume, restricted: nil, role: role)
    }

    private static func line(directory: String, prompt: String?, resume: Resume, restricted: Restricted?, role: RoleLaunch?) -> String {
        var parts = ["cd", ClaudeHookInstaller.shellQuote(directory), "&&"]
        if let role { parts.append("CUBI_ROLE=" + role.id) }
        parts.append("claude")
        if let role {
            parts += ["--append-system-prompt-file", ClaudeHookInstaller.shellQuote(role.dutiesFile)]
            if role.model != .inherit { parts += ["--model", ClaudeHookInstaller.shellQuote(role.model.rawValue)] }
        }
        if let restricted {
            // `--tools` and `--add-dir` take any number of values: each is followed by another
            // option or the closing `--`, never by the prompt.
            // `--permission-mode dontAsk`: whatever would need asking is refused, and nothing is ever
            // asked. Restricted mode drops the settings files but not the permission mode; "auto"
            // (what an interactive session starts in) lets a classifier pass commands unasked, and
            // "manual" offers, on every prompt, to switch to "accept edits" for the rest of the
            // session — neither can be taken out by a setting. With no prompt there is nothing to
            // switch on; the settings file still shuts the auto and bypass modes (shift+tab).
            // `--disable-slash-commands`: the user's skills and commands are instructions too.
            parts += ["--restricted", "--permission-mode", "dontAsk", "--strict-mcp-config", "--disable-slash-commands",
                      "--tools", ClaudeHookInstaller.shellQuote(restrictedTools), "--settings", ClaudeHookInstaller.shellQuote(restricted.settingsFile)]
            for dir in restricted.readDirs { parts += ["--add-dir", ClaudeHookInstaller.shellQuote(dir)] }
            if !restricted.allowedTools.isEmpty { parts += ["--allowedTools"] + restricted.allowedTools.map(ClaudeHookInstaller.shellQuote) }
        }
        switch resume {
        case .none: break
        case .last: parts.append("--continue")
        case .session(let id): parts += ["--resume", ClaudeHookInstaller.shellQuote(id)]
        }
        if let prompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            parts += ["--", ClaudeHookInstaller.shellQuote(prompt)]
        } else if restricted != nil {
            parts.append("--")
        }
        return parts.joined(separator: " ")
    }

    /// The longest line that is typed into a terminal as it is. The app types into a tab whose
    /// shell is still starting, so the tty is in its cooked mode, and there macOS keeps at most
    /// 1024 bytes of an unfinished line (MAX_CANON): anything longer never ends — the newline is
    /// dropped with the rest, and the tab just sits there with the command on it.
    public static let maxTypedBytes = 900

    /// What to type for `command`: the command itself when it is short enough, else a line that
    /// reads it from `scriptPath` — and then `script` is what that file must hold. `source` runs
    /// it in the user's own shell, exactly as if it had been typed there: their PATH, their
    /// aliases, and the `cd` stays.
    public static func typed(_ command: String, scriptPath: String) -> (line: String, script: String?) {
        guard command.utf8.count + 1 > maxTypedBytes else { return (command, nil) }
        return ("source " + ClaudeHookInstaller.shellQuote(scriptPath), command + "\n")
    }

    public enum ScriptError: Error, Equatable { case notWritten(String) }

    /// The file a role's duties are read from: one per role and per text (`role-<id>-<first 16 hex of
    /// the text's SHA-256>.txt`). Claude Code builds the system prompt on a conversation's first request,
    /// maybe again after compacting, so the file must outlive the launch: the same role with the same
    /// text always points at the same file, which stays while it is in use (`clearRoleFiles`).
    public static func roleFileName(id: String, duties: String) -> String {
        let hash = SHA256.hash(data: Data(duties.utf8)).map { String(format: "%02x", $0) }.joined()
        return "role-\(id)-\(hash.prefix(16)).txt"
    }

    /// Writes `duties` to `url` for the user's eyes only, as `writeScript` does (directory 0700 every
    /// time, file 0600). When the file is already there with that text it is only touched: its
    /// modification time says when it was last used. Written whole, then renamed, so it is never read
    /// half written.
    public static func writeRoleFile(_ duties: String, to url: URL, now: Date = Date()) throws {
        let fm = FileManager.default, directory = url.deletingLastPathComponent(), data = Data(duties.utf8)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        if fm.contents(atPath: url.path) == data {
            try fm.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
            return
        }
        let temp = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
        guard fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw ScriptError.notWritten(temp.path)
        }
        guard rename(temp.path, url.path) == 0 else {
            try? fm.removeItem(at: temp)
            throw ScriptError.notWritten(url.path)
        }
    }

    /// Removes role files (`role-*.txt`) in `directory` that are not in `keeping` (the current text of
    /// every role, by `roleFileName`) and were not used for `olderThan` seconds: a session opened with
    /// an older text may still read it, and the text is in the role store anyway.
    public static func clearRoleFiles(in directory: URL, keeping: Set<String>, olderThan: TimeInterval = 30 * 86400, now: Date = Date()) {
        let fm = FileManager.default
        for old in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let name = old.lastPathComponent
            guard name.hasPrefix("role-"), old.pathExtension == "txt", !keeping.contains(name) else { continue }
            let used = (try? old.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if used < now.addingTimeInterval(-olderThan) { try? fm.removeItem(at: old) }
        }
    }

    /// Writes the file of a command too long to type into `directory`, for the user's eyes only
    /// (it holds the first prompt in full): the directory is made 0700 every time, whatever it
    /// was — that, not the file's own mode, is what keeps others out — and the file is created
    /// 0600. Files of earlier launches older than `keep` seconds are cleared out first: a shell
    /// reads its file within a second or two of it being written.
    public static func writeScript(_ script: String, to url: URL, keep: TimeInterval = 3600, now: Date = Date()) throws {
        let fm = FileManager.default, directory = url.deletingLastPathComponent()
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        for old in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let written = (try? old.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if old.pathExtension == "sh", written < now.addingTimeInterval(-keep) { try? fm.removeItem(at: old) }
        }
        guard fm.createFile(atPath: url.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw ScriptError.notWritten(url.path)
        }
    }
}
