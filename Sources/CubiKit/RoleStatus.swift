import Foundation

/// What is wrong with a session's role, as the island shows it (C5b): opened in a role it did not come
/// back with. Only for a launch settled with one candidate and no doubt (RoleExpectations): better no
/// mark than a wrong one.
public enum RoleProblem: Equatable, Sendable {
    /// Opened in `expected` (its name), came back with no role.
    case missing(expected: String)
    /// Opened in `expected`, came back with another: `actual` is that role's name, nil for an id no
    /// role has (never the id itself: anything can set it).
    case different(expected: String, actual: String?)
}

public enum RoleStatus {
    /// Whether a settled launch is marked, and how. Not when it was ambiguous, not when it was not one
    /// candidate, and not when the other role's name cannot be told because the role file could not be
    /// read (a mark that says 不認得的角色 would then be wrong).
    public static func problem(for settled: RoleExpectations.Settled, roles: RoleLookAdoption.Lookup) -> (sessionID: String, problem: RoleProblem)? {
        guard !settled.expectation.ambiguous, let sessionID = settled.sessionID else { return nil }
        let expected = settled.expectation.roleName
        switch settled.verdict {
        case .missing:
            return (sessionID, .missing(expected: expected))
        case .different(_, let got):
            guard case .roles(let cards) = roles else { return nil }
            return (sessionID, .different(expected: expected, actual: cards.first { $0.id == got }?.name))
        case .carried, .candidate, .several, .notStarted:
            return nil
        }
    }

    /// The detail card's 角色 row: nil for a session with no role.
    public struct Line: Equatable, Sendable {
        public var text: String
        /// Shown as a problem (yellow).
        public var problem: Bool
        /// What hovering it says.
        public var help: String?
    }

    /// `roleName`: the role the session has a look of (C5a); `problem`: what the island knows is wrong.
    public static func line(roleName: String?, problem: RoleProblem?) -> Line? {
        switch problem {
        case .missing(let expected)?:
            return Line(text: "\(expected)（沒帶上）", problem: true, help: "用『\(expected)』開的，但這個 session 沒有帶上角色。")
        case .different(let expected, let actual)?:
            return Line(text: "\(expected)（實際是：\(actual ?? "不認得的角色")）", problem: true,
                        help: "用『\(expected)』開的，但這個 session 帶的是另一個角色。")
        case nil:
            return roleName.map { Line(text: $0, problem: false, help: nil) }
        }
    }
}
