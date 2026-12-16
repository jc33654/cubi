import AppKit
import CubiKit

/// Which terminal a new session opens in.
enum TerminalKind: String, CaseIterable {
    case ghostty, terminal
    var displayName: String { self == .ghostty ? "Ghostty" : "Terminal.app" }

    /// Ghostty when it is installed, otherwise Terminal.app.
    @MainActor static var automatic: TerminalKind {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: TerminalFocus.ghosttyBundle) != nil ? .ghostty : .terminal
    }
}

struct LaunchRequest {
    var directory: String
    var prompt: String?
    var resume: SessionLaunch.Resume
    var terminal: TerminalKind
    /// Set: the session starts in Claude Code's restricted mode (see `SessionLaunch.Restricted`).
    var restricted: SessionLaunch.Restricted? = nil
    /// Set: the session starts in this role (`SessionLaunch.RoleLaunch`). Never with `restricted`, never
    /// with `.last`: that conversation's role is not known here.
    var role: RoleCard? = nil
}

/// Opens a terminal tab in the project directory and types the `claude` command into it, as if
/// the user had: their shell, their PATH, and the shell stays when claude exits.
@MainActor
enum SessionLauncher {
    /// nil when a terminal opened; otherwise what went wrong, for the caller to show.
    /// Ghostty refusing (not scriptable, Automation denied, hung) falls back to Terminal.app.
    static func launch(_ request: LaunchRequest) async -> String? {
        let command: String
        if let role = request.role {
            switch roleCommand(request, role) {
            case .success(let line): command = line
            case .failure(let refusal): return refusal.message
            }
        } else {
            command = SessionLaunch.command(directory: request.directory, prompt: request.prompt, resume: request.resume, restricted: request.restricted)
        }
        let promptNote = request.prompt.map { " prompt=\($0.count) chars" } ?? ""
        let modeNote = request.restricted.map { " restricted readDirs=\($0.readDirs.count)" } ?? ""
        // The role's id only: never its name or duties.
        let roleNote = request.role.map { " role=\($0.id)" } ?? ""
        // A long command (a prompt of a few hundred characters is enough) cannot be typed: see
        // `SessionLaunch.maxTypedBytes`. It goes into a file, and one short line is typed.
        let scriptURL = launchDirectory.appendingPathComponent(UUID().uuidString + ".sh")
        let typed = SessionLaunch.typed(command, scriptPath: scriptURL.path)
        if let script = typed.script {
            do {
                try SessionLaunch.writeScript(script, to: scriptURL)
            } catch {
                return "寫不出啟動指令檔 \(scriptURL.path)：\(error.localizedDescription)"
            }
        }
        let how = typed.script == nil ? "typed" : "from \(scriptURL.lastPathComponent)"
        CubiLog.write("launch \(request.terminal.rawValue) in \(request.directory) resume=\(request.resume)\(promptNote)\(modeNote)\(roleNote) command=\(command.utf8.count) bytes \(how)")
        // Waited for before the terminal is asked, so a quick SessionStart cannot come first.
        let expectation = request.role.map { expect($0, in: request) }
        var result = await TerminalFocus.run(script(for: request.terminal, directory: request.directory, command: typed.line),
                                             label: "launch \(request.terminal.rawValue)", fallbackBundle: nil)
        if !result.ok, request.terminal == .ghostty {
            CubiLog.write("launch: Ghostty failed (\(result.error)); trying Terminal.app")
            result = await TerminalFocus.run(terminalScript(command: typed.line), label: "launch terminal", fallbackBundle: nil)
        }
        if !result.ok, let expectation { roleExpectations.discard(expectation) }
        return result.ok ? nil : result.error
    }

    /// Launches in a role still waiting for their SessionStart (`SessionCoordinator.checkRole`).
    static var roleExpectations = RoleExpectations()
    /// Who settles launches whose time is up (the coordinator: log, and the island's mark). Not set (an
    /// offline render): they are only logged.
    static var onRoleExpired: (([RoleExpectations.Settled]) -> Void)?

    struct RoleRefusal: Error { let message: String }

    /// The command for a session in `role`: its duties written to their file first (`writeRoleFile`).
    private static func roleCommand(_ request: LaunchRequest, _ role: RoleCard) -> Result<String, RoleRefusal> {
        guard request.restricted == nil else { return .failure(RoleRefusal(message: "受限模式的 session 不能帶角色")) }
        if case .last = request.resume { return .failure(RoleRefusal(message: "接續上次的對話時不能帶角色")) }
        let file = launchDirectory.appendingPathComponent(SessionLaunch.roleFileName(id: role.id, duties: role.duties))
        do {
            try SessionLaunch.writeRoleFile(role.duties, to: file)
        } catch {
            return .failure(RoleRefusal(message: "寫不出角色檔 \(file.path)：\(error.localizedDescription)"))
        }
        let launch = SessionLaunch.RoleLaunch(id: role.id, model: role.model, dutiesFile: file.path)
        guard let line = SessionLaunch.command(directory: request.directory, prompt: request.prompt, resume: request.resume, role: launch) else {
            return .failure(RoleRefusal(message: "角色的 id 不合格，不開"))
        }
        return .success(line)
    }

    /// Records the launch and, a little after the timeout, logs it if no SessionStart answered it.
    /// The folder is resolved as claude will report it (/tmp is /private/tmp).
    private static func expect(_ role: RoleCard, in request: LaunchRequest) -> RoleExpectations.Expectation {
        let resuming: String? = if case .session(let id) = request.resume { id } else { nil }
        let expectation = RoleExpectations.Expectation(directory: URL(fileURLWithPath: request.directory).resolvingSymlinksInPath().path,
                                                       roleID: role.id, roleName: role.name, resuming: resuming,
                                                       at: Date().timeIntervalSinceReferenceDate)
        roleExpectations.record(expectation)
        Task { @MainActor in
            do { try await Task.sleep(for: .seconds(RoleExpectations.timeout + 1)) } catch { return }
            let settled = roleExpectations.expire(now: Date().timeIntervalSinceReferenceDate)
            guard !settled.isEmpty else { return }
            if let settle = onRoleExpired { return settle(settled) }
            for s in settled { CubiLog.write("role check: \(s.expectation.directory) \(s.verdict.logText)") }
        }
        return expectation
    }

    /// Where the files of commands too long to type are kept (see `SessionLaunch.typed`).
    static var launchDirectory: URL { CubiPaths.home.appendingPathComponent(".cubi/launch") }

    static func alert(_ error: String) {
        Notice.show("開不了終端", error + "\n\n第一次用會需要在「系統設定 → 隱私與安全性 → 自動化」允許 Cubi 控制終端。詳細在 ~/Library/Logs/cubi.log。")
    }

    private static func script(for terminal: TerminalKind, directory: String, command: String) -> String {
        switch terminal {
        case .ghostty: ghosttyScript(directory: directory, command: command)
        case .terminal: terminalScript(command: command)
        }
    }

    /// A new tab in the front window (a new window when there is none), started in the directory;
    /// the command is then typed in with `input text`. Not `initial input`: Ghostty 1.3.1 mangles
    /// non-ASCII there (UTF-8 bytes re-encoded as Latin-1, so 知識庫 arrives as ç¥èåº«), while
    /// `input text` passes it through intact.
    static func ghosttyScript(directory: String, command: String) -> String {
        """
        tell application "Ghostty"
          set cfg to new surface configuration
          set initial working directory of cfg to \(TerminalFocus.quote(directory))
          if (count of windows) > 0 then
            set t to new tab in front window with configuration cfg
            set target to focused terminal of t
          else
            set w to new window with configuration cfg
            set target to focused terminal of selected tab of w
          end if
          input text (\(TerminalFocus.quote(command)) & linefeed) to target
          activate
          return "ok"
        end tell
        """
    }

    /// Terminal.app: `do script` opens a new window running the line in a login shell.
    static func terminalScript(command: String) -> String {
        """
        tell application "Terminal"
          do script \(TerminalFocus.quote(command))
          activate
          return "ok"
        end tell
        """
    }
}
