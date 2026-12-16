import Foundation
import CubiKit

// `--render-island … --role-looks`: the island's robots in sessions opened in roles, for the before and
// after pictures of the island drawing a role's look. Two made-up roles, never the user's.
extension IconRenderer {
    /// The roles the sample sessions were opened in. `gone` is not among them: deleted since.
    static let sampleRoles = [
        RoleCard(id: "reviewer", name: "審查員", summary: "挑錯、不改碼", duties: "Review only.", shape: .hexagon, colorIndex: 4),
        RoleCard(id: "writer", name: "文件", duties: "Write docs.", shape: .circle),
    ]

    /// Every robot back to the default look and awake (so the role since deleted is in sight), then the
    /// sample: alpha in `reviewer`; beta in `writer`, its shape and colour picked from the island as 方塊
    /// and 自動; gamma in a role since deleted; delta in none. Each role's look is copied the way the app
    /// copies it when a session shows up with its role (RoleLookAdoption, IslandState.adoptRole), with
    /// `sampleRoles` as the roles; the picks go through the right-click menu's own calls.
    @MainActor
    static func applyRoleLooksSample(to state: IslandState) {
        state.seedLooks(BotLooks())
        let roles: [String: String?] = ["alpha": "reviewer", "beta": "writer", "gamma": "gone", "delta": nil]
        var adoption = RoleLookAdoption()
        for bot in state.bots {
            bot.resting = false
            guard let role = roles[bot.id] else { continue }
            bot.client.role = role.map(LenientRoleID.init)
            guard let roleID = bot.client.roleID, adoption.wants(sessionID: bot.id, roleID: roleID, looks: state.looks),
                  let card = adoption.card(from: .roles(sampleRoles), sessionID: bot.id, roleID: roleID) else { continue }
            state.adoptRole(card, for: bot.id)
        }
        state.setShape(.square, for: "beta")   // 方塊
        state.setAutoColor(for: "beta")        // 自動
    }

    /// `--role-problems <kind>`: alpha (blue) opened in `reviewer`, and what it came back with: `missing`
    /// none, `different` writer, `unknown` a role id no role has, `carried` its own (a look, no problem).
    /// Beta, coloured yellow through the right-click menu's call, came back with none (not for `carried`).
    /// Each launch goes the app's way: recorded, its SessionStart matched, settled when its time is up,
    /// and marked through RoleStatus and the island's own setter (SessionCoordinator.settleRoles).
    @MainActor
    static func applyRoleProblemsSample(_ kind: String?, to state: IslandState) -> Bool {
        let came: [String: String?]
        switch kind {
        case "missing": came = ["alpha": nil, "beta": nil]
        case "different": came = ["alpha": "writer", "beta": nil]
        case "unknown": came = ["alpha": "gone", "beta": nil]
        case "carried": came = ["alpha": "reviewer"]
        default:
            FileHandle.standardError.write(Data("cubi: --role-problems takes missing, different, unknown or carried\n".utf8))
            return false
        }
        state.seedLooks(BotLooks())
        state.setColorIndex(7, for: "beta")   // the palette's yellow
        var expectations = RoleExpectations()
        for (id, role) in came.sorted(by: { $0.key < $1.key }) {
            expectations.record(.init(directory: "/sample/\(id)", roleID: "reviewer", roleName: "審查員", resuming: nil, at: 0))
            let verdict = expectations.match(sessionID: id, directory: "/sample/\(id)", source: "startup", isNew: true, roleID: role, at: 1)
            if case .carried = verdict, let card = sampleRoles.first(where: { $0.id == role }) { state.adoptRole(card, for: id) }
        }
        for settled in expectations.expire(now: RoleExpectations.timeout + 1) {
            guard let (sessionID, problem) = RoleStatus.problem(for: settled, roles: .roles(sampleRoles)) else { continue }
            state.setRoleProblem(problem, for: sessionID)
        }
        return true
    }
}
