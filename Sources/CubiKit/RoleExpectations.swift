import Foundation

/// Sessions Cubi opened in a role, waiting for their SessionStart: did the role come back with it
/// (`client.cubi_role`, read as `roleID`)? The app keeps one of these, records each launch in a role,
/// asks on every SessionStart, and writes the answer to the log (no role text in it).
public struct RoleExpectations: Sendable {
    public struct Expectation: Equatable, Sendable {
        /// The folder claude was started in.
        public var directory: String
        public var roleID: String
        /// The session being continued (接續這個 session); nil for a new conversation.
        public var resuming: String?
        public var at: Double

        public init(directory: String, roleID: String, resuming: String?, at: Double) {
            self.directory = directory
            self.roleID = roleID
            self.resuming = resuming
            self.at = at
        }
    }

    public enum Verdict: Equatable, Sendable {
        case carried(String)
        case missing(expected: String)
        case different(expected: String, got: String)

        /// For the log: ids only, never a role's name or text.
        public var logText: String {
            switch self {
            case .carried(let id): "carried \(id)"
            case .missing(let expected): "MISSING expected \(expected)"
            case .different(let expected, let got): "DIFFERENT expected \(expected) got \(got)"
            }
        }
    }

    /// How long a launch waits for its SessionStart. A trust dialog left open longer is logged as
    /// not started: this only goes to the log.
    public static let timeout: Double = 60

    public private(set) var waiting: [Expectation] = []

    public init() {}

    public mutating func record(_ expectation: Expectation) {
        waiting.append(expectation)
    }

    /// Takes back a launch that never reached a terminal.
    public mutating func discard(_ expectation: Expectation) {
        if let i = waiting.firstIndex(of: expectation) { waiting.remove(at: i) }
    }

    /// The SessionStart of a session Cubi opened in a role, if this is one: the earliest launch
    /// still waiting in that folder. A new conversation starts with source "startup" and a session id
    /// Cubi has not seen (`isNew`, asked before the event is applied); a continued one with "resume",
    /// its own id or a new one (claude may start a copy). "clear", "compact" and "fork" — another
    /// session in the same folder — never match.
    public mutating func match(sessionID: String, directory: String?, source: String?, isNew: Bool, roleID: String?, at: Double) -> Verdict? {
        guard let directory else { return nil }
        let folder = Self.folder(directory)
        guard let i = waiting.firstIndex(where: { e in
            guard Self.folder(e.directory) == folder, at >= e.at, at - e.at <= Self.timeout else { return false }
            if let resuming = e.resuming { return source == "resume" && (isNew || sessionID == resuming) }
            return source == "startup" && isNew
        }) else { return nil }
        let expected = waiting.remove(at: i).roleID
        guard let roleID else { return .missing(expected: expected) }
        return roleID == expected ? .carried(expected) : .different(expected: expected, got: roleID)
    }

    /// The launches whose SessionStart did not come in time; they are no longer waited for.
    public mutating func expire(now: Double) -> [Expectation] {
        let late = waiting.filter { now - $0.at > Self.timeout }
        waiting.removeAll { now - $0.at > Self.timeout }
        return late
    }

    /// The same folder however it is written (a trailing slash, `.` or `..`); symlinks are resolved by
    /// the caller, which may touch the file system.
    static func folder(_ path: String) -> String { (path as NSString).standardizingPath }
}
