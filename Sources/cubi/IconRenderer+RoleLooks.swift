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

    /// Every robot back to the default look, then the sample: alpha in `reviewer`; beta in `writer`, its
    /// shape and colour picked from the island as 方塊 and 自動; gamma in a role since deleted; delta in
    /// none. The picks go the way the right-click menu stores them, and the looks reach the robots the
    /// way they do when Cubi starts (`seedLooks`).
    ///
    /// The island does not draw a role's look yet: every robot here comes out a square. Once it does, this
    /// must copy each role's look through the same function the app uses when a session shows up with its
    /// role (with `sampleRoles` as the roles), or the picture would show this sample, not the app.
    @MainActor
    static func applyRoleLooksSample(to state: IslandState) {
        let roles: [String: String?] = ["alpha": "reviewer", "beta": "writer", "gamma": "gone", "delta": nil]
        for bot in state.bots {
            if let role = roles[bot.id] { bot.client.role = role.map(LenientRoleID.init) }
        }
        var looks = BotLooks()
        looks.setShape(nil, for: "beta")        // 方塊, as BotContextMenu stores it today
        looks.setColorIndex(nil, for: "beta")   // 自動, likewise
        state.seedLooks(looks)
    }
}
