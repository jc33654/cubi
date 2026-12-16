import AppKit
import CubiKit

// The terminal modes main.swift hands over to (main.swift keeps each one's usage and the line that picks
// it): moved from main.swift as they were, line for line (1492311's :187-225, :231-265, :273-301).
// MainActor, as main.swift's top level is; each ends in exit on every path.

/// `--hooks-status`, `--hooks-plan`, `--install-hooks`, `--uninstall-hooks` (usage above the call in main.swift).
@MainActor
func hooksCommand() -> Never {
    let i = 1
    let retire = arguments.contains("--retire-notify")
    let retireCommands = retire ? ["notify-hook.sh"] : []
    do {
        switch arguments[i] {
        case "--hooks-status":
            let s = try HookSetup.status()
            print("hooks: \(s.hooksInstalled ? "installed" : "not installed")")
            print("statusLine: \(s.statuslineChained ? "chained" : "not chained")")
            if !s.legacyNotificationCommands.isEmpty { print("legacy Notification hooks: \(s.legacyNotificationCommands.joined(separator: ", "))") }
            exit(0)
        case "--hooks-plan":
            guard let p = try HookSetup.installPreview(retireCommandsContaining: retireCommands) else { exit(1) }
            print(p.plan.changed ? p.plan.diff : "already installed, nothing to change")
            exit(0)
        case "--install-hooks":
            guard let p = try HookSetup.installPreview(retireCommandsContaining: retireCommands) else { exit(1) }
            guard p.plan.changed else { print("already installed, nothing to change"); exit(0) }
            print(p.plan.diff)
            guard RelayInstaller.ensureInstalled() != nil else {
                FileHandle.standardError.write(Data("cubi: could not install the relay the hooks point at (run this from Cubi.app/Contents/MacOS/cubi)\n".utf8))
                exit(1)
            }
            let backup = try HookSetup.apply(p)
            print("written \(HookSetup.settingsURL.path)" + (backup.map { " (backup: \($0.path))" } ?? ""))
            print("Restart your Claude Code sessions: hooks are read when a session starts.")
            exit(0)
        default:
            guard let p = try HookSetup.uninstallPreview() else { exit(1) }
            guard p.plan.changed else { print("nothing of Cubi's in settings.json"); exit(0) }
            print(p.plan.diff)
            let backup = try HookSetup.apply(p)
            print("written \(HookSetup.settingsURL.path)" + (backup.map { " (backup: \($0.path))" } ?? ""))
            exit(0)
        }
    } catch {
        FileHandle.standardError.write(Data("cubi: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
}

/// `--new-session` (usage above the call in main.swift).
@MainActor
func newSessionCommand() -> Never {
    func value(after flag: String) -> String? {
        arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }
    func usage() -> Never {
        FileHandle.standardError.write(Data("usage: cubi --new-session <dir> [--continue | --resume <id>] [--prompt <text>] [--terminal ghostty|terminal]\n".utf8))
        exit(2)
    }
    guard let rawDirectory = value(after: "--new-session") else { usage() }
    for flag in ["--prompt", "--resume", "--terminal"] where arguments.contains(flag) && value(after: flag) == nil { usage() }
    let terminal: TerminalKind? = value(after: "--terminal").map { name in
        guard let kind = TerminalKind(rawValue: name) else { usage() }
        return kind
    }
    // Relative to where the command was typed; the new terminal starts in $HOME and needs the full path.
    let directory = URL(fileURLWithPath: (rawDirectory as NSString).expandingTildeInPath).standardizedFileURL.path
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue else {
        FileHandle.standardError.write(Data("cubi: not a directory: \(directory)\n".utf8))
        exit(2)
    }
    if let refusal = DirectoryGuard.refusal(directory) {
        FileHandle.standardError.write(Data("cubi: \(refusal.message)\n".utf8))
        exit(2)
    }
    let resume: SessionLaunch.Resume = value(after: "--resume").map { .session($0) } ?? (arguments.contains("--continue") ? .last : .none)
    let request = LaunchRequest(directory: directory, prompt: value(after: "--prompt"), resume: resume,
                                terminal: terminal ?? MainActor.assumeIsolated { TerminalKind.automatic })
    var outcome: String?? = nil
    Task { @MainActor in outcome = .some(await SessionLauncher.launch(request)) }
    while outcome == nil { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
    if let failure = outcome! {
        FileHandle.standardError.write(Data("cubi: \(failure)\n".utf8))
        exit(1)
    }
    exit(0)
}

/// `--tool-run` (usage above the call in main.swift).
@MainActor
func toolRunCommand() -> Never {
    guard let run = CubiCommand.toolRun(arguments) else {
        FileHandle.standardError.write(Data("usage: cubi --tool-run <plugin id> <action> [args…|-]\n".utf8))
        exit(2)
    }
    let id = run.id, action = run.action
    let args = run.args.map { $0 == "-" ? String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) : $0 }
    let code: Int32 = MainActor.assumeIsolated {
        let registry = PluginRegistry()
        guard let tool = registry.tools.first(where: { $0.id == id }) else {
            // Folder names are ids, so a refused manifest's reason is under the same name.
            let why = registry.loadErrors[id].map { "; refused: \($0)" } ?? ""
            FileHandle.standardError.write(Data("cubi: no tool plugin「\(id)」\(why) (loaded: \(registry.tools.map(\.id).joined(separator: ", ")))\n".utf8))
            return 1
        }
        guard registry.isEnabled(id) else {
            FileHandle.standardError.write(Data("cubi: tool plugin「\(id)」is disabled in the settings\n".utf8))
            return 1
        }
        do {
            let r = ToolRunner.run(try tool.invocation(action: action, args: args))
            let json = try JSONSerialization.data(withJSONObject: ["ok": r.code == 0, "out": r.out, "err": r.err], options: [.sortedKeys, .withoutEscapingSlashes])
            print(String(decoding: json, as: UTF8.self))
            return r.code == 0 ? 0 : 1
        } catch {
            FileHandle.standardError.write(Data("cubi: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }
    exit(code)
}
