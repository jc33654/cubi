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
}
