import Foundation
import CubiKit

/// What the 開新 session dialog decides, apart from how it looks: whether 開始 can be pressed, what
/// 接續 offers, what changing the folder does to it, and what pressing 開始 hands on. The dialog keeps
/// its fields as state and asks a value of this made from them.
struct NewSessionForm {
    var directory: String
    var prompt: String
    var continuing: SessionLaunch.Resume
    /// nil = automatic.
    var terminal: TerminalKind?
    /// The session it was opened from: its id and its folder.
    var from: (id: String, directory: String)?

    var canStart: Bool { !directory.isEmpty }

    /// The session it was opened from can only be continued in its own project (the same folder
    /// however it is written: a trailing slash from 瀏覽… is not another one).
    var canContinueSession: Bool {
        from.map { ($0.directory as NSString).standardizingPath == (directory as NSString).standardizingPath } ?? false
    }

    /// 接續's choices, in the order they are listed.
    var resumeChoices: [SessionLaunch.Resume] {
        var choices: [SessionLaunch.Resume] = [.none]
        if let from, canContinueSession { choices.append(.session(from.id)) }
        choices.append(.last)
        return choices
    }

    /// 接續 once the folder has changed: another project, that session is not there to continue.
    var continuingAfterDirectoryChange: SessionLaunch.Resume {
        if case .session = continuing, !canContinueSession { return .none }
        return continuing
    }

    /// 開始: turned down when `guard` says the folder cannot be used (asked with the folder as it is
    /// written in the form), else what to launch. `automatic`: the terminal when none is chosen.
    func submit(guard refusal: (String) -> DirectoryGuard.Refusal?, automatic: TerminalKind) -> Result<LaunchRequest, DirectoryGuard.Refusal> {
        if let refused = refusal(directory) { return .failure(refused) }
        return .success(LaunchRequest(directory: directory, prompt: prompt, resume: continuing, terminal: terminal ?? automatic))
    }
}
