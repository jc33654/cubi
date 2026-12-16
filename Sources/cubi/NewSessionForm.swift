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
    /// The role that session was opened in (`client.roleID`), if any.
    var fromRoleID: String? = nil
    /// The roles there are (Settings → 角色), in their order.
    var roles: [RoleCard] = []
    /// The role chosen while nothing is continued; nil = 不帶角色.
    var role: String? = nil
    /// Settings → 角色's file could not be read (then `roles` is empty).
    var rolesUnreadable = false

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
        return .success(LaunchRequest(directory: directory, prompt: prompt, resume: continuing, terminal: terminal ?? automatic,
                                      role: launchRole))
    }

    /// Why 角色 cannot be chosen: a continued conversation keeps the role it began with (Claude Code
    /// records the system prompt on its first request and reuses it until it is compacted).
    enum RoleLock: Equatable {
        /// 接續這個 session, opened in this role: it is passed again, so it outlasts compacting.
        case continued(RoleCard)
        /// 接續這個 session, opened in a role that has since been deleted.
        case deleted
        /// 接續這個 session, opened without a role.
        case none
        /// 接續上次的對話: which conversation, and its role, is not known here.
        case unknownConversation
    }

    var roleLock: RoleLock? {
        switch continuing {
        case .none: return nil
        case .last: return .unknownConversation
        case .session:
            guard let id = fromRoleID else { return RoleLock.none }
            return roles.first { $0.id == id }.map(RoleLock.continued) ?? .deleted
        }
    }

    /// The role the session is opened in: the continued one's own, else the chosen one (a choice of a
    /// role that is no longer there is none).
    var launchRole: RoleCard? {
        if let lock = roleLock {
            if case .continued(let card) = lock { return card }
            return nil
        }
        return role.flatMap { id in roles.first { $0.id == id } }
    }

    /// What 角色 shows. With no roles, only where to add one (or that the file could not be read),
    /// whatever is continued: there is nothing to choose or to lock.
    enum RoleRow: Equatable {
        case noRoles
        case unreadable
        /// The menu; `locked` while a conversation is continued; `note` the line under it, if any.
        case menu(locked: Bool, note: String?)
    }

    var roleRow: RoleRow {
        guard !roles.isEmpty else { return rolesUnreadable ? .unreadable : .noRoles }
        return .menu(locked: roleLock != nil, note: roleLockNote ?? launchRole.map(Self.roleDetail))
    }

    /// The line under a chosen role: its summary and model.
    static func roleDetail(_ card: RoleCard) -> String {
        let model = card.model == .inherit ? "模型：沿用 Claude Code 的設定" : card.model.rawValue
        return card.summary.isEmpty ? model : "\(card.summary) · \(model)"
    }

    /// The line under 角色 when it cannot be chosen.
    var roleLockNote: String? {
        switch roleLock {
        case nil: nil
        case .continued: "接續的對話沿用它開始時的角色，不能換。"
        case .deleted: "這段對話開始時的角色已經刪了，接續時不帶角色。"
        case RoleLock.none?: "這段對話開始時沒有角色，接續時不帶角色。"
        case .unknownConversation: "接續上次的對話時不能選角色。那段對話原本有角色的話，壓縮對話之後就不再帶；要保留角色，請從島上那個 session 選「接續」。"
        }
    }
}
