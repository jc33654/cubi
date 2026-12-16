import Foundation

/// Sessions Cubi opened in a role, waiting for their SessionStart: did the role come back with it
/// (`client.cubi_role`, read as `roleID`)? The app keeps one of these, records each launch in a role,
/// asks on every SessionStart, and settles each launch when its time is up.
///
/// Better no mark than a wrong one: a session in the folder without the role may be someone else's
/// (claude typed in another tab), so it is only a candidate until the time is up. One with the role
/// settles the launch at once and the candidates go; at the end, exactly one candidate is the answer,
/// more than one is not known. Two launches waiting in one folder at once are `ambiguous`: whatever
/// they end in, it is not marked.
public struct RoleExpectations: Sendable {
    /// A session that showed up in the launch's folder without the launch's role.
    public struct Candidate: Equatable, Sendable {
        public var sessionID: String
        /// The valid role id it came with, if any (one that is not this launch's).
        public var roleID: String?

        public init(sessionID: String, roleID: String?) {
            self.sessionID = sessionID
            self.roleID = roleID
        }
    }

    public struct Expectation: Equatable, Sendable {
        /// The folder claude was started in.
        public var directory: String
        public var roleID: String
        /// The role's name when the session was opened (what a mark would say).
        public var roleName: String
        /// The session being continued (接續這個 session); nil for a new conversation.
        public var resuming: String?
        public var at: Double
        /// Another launch waited in the same folder at the same time: never marked.
        public fileprivate(set) var ambiguous = false
        public fileprivate(set) var candidates: [Candidate] = []

        public init(directory: String, roleID: String, roleName: String? = nil, resuming: String?, at: Double) {
            self.directory = directory
            self.roleID = roleID
            self.roleName = roleName ?? roleID
            self.resuming = resuming
            self.at = at
        }
    }

    public enum Verdict: Equatable, Sendable {
        /// At a SessionStart: the session came with the role; the launch is settled.
        case carried(String)
        /// At a SessionStart: a session in the folder without this role (`got`: the one it had); it waits.
        case candidate(expected: String, got: String?)
        /// When the time is up: the one candidate came with no role.
        case missing(expected: String)
        /// When the time is up: the one candidate came with another role.
        case different(expected: String, got: String)
        /// When the time is up: more than one candidate, which one was the launch is not known.
        case several(expected: String, count: Int)
        /// When the time is up: no session showed up.
        case notStarted(expected: String)

        /// For the log: ids only, never a role's name or text.
        public var logText: String {
            switch self {
            case .carried(let id): "carried \(id)"
            case .candidate(let expected, let got): "candidate for \(expected) (came with \(got ?? "none")), waiting"
            case .missing(let expected): "MISSING expected \(expected)"
            case .different(let expected, let got): "DIFFERENT expected \(expected) got \(got)"
            case .several(let expected, let count): "not known: \(count) sessions without \(expected)"
            case .notStarted(let expected): "no session started for \(expected)"
            }
        }
    }

    /// A launch whose time is up, and what it came to; `sessionID`: the one candidate's, if that is the answer.
    public struct Settled: Equatable, Sendable {
        public var expectation: Expectation
        public var verdict: Verdict
        public var sessionID: String?
    }

    /// How long a launch waits for its SessionStart. A trust dialog left open longer is logged as
    /// not started: this only goes to the log.
    public static let timeout: Double = 60

    public private(set) var waiting: [Expectation] = []

    public init() {}

    /// Another launch still waiting in the same folder makes both ambiguous.
    public mutating func record(_ expectation: Expectation) {
        var e = expectation
        let folder = Self.folder(e.directory)
        for i in waiting.indices where Self.folder(waiting[i].directory) == folder && e.at - waiting[i].at <= Self.timeout {
            waiting[i].ambiguous = true
            e.ambiguous = true
        }
        waiting.append(e)
    }

    /// Takes back a launch that never reached a terminal.
    public mutating func discard(_ expectation: Expectation) {
        if let i = waiting.firstIndex(where: { $0.directory == expectation.directory && $0.roleID == expectation.roleID && $0.at == expectation.at }) {
            waiting.remove(at: i)
        }
    }

    /// A SessionStart, if it is one a launch is waiting for. A new conversation starts with source
    /// "startup" and a session id Cubi has not seen (`isNew`, asked before the event is applied); a
    /// continued one with "resume", its own id or a new one (claude may start a copy). "clear",
    /// "compact" and "fork" — another session in the same folder — never match. With the launch's
    /// role, the launch in that folder for that role is settled; without it, the session is a
    /// candidate of the earliest launch waiting there.
    public mutating func match(sessionID: String, directory: String?, source: String?, isNew: Bool, roleID: String?, at: Double) -> Verdict? {
        guard let directory else { return nil }
        let folder = Self.folder(directory)
        func fits(_ e: Expectation) -> Bool {
            guard Self.folder(e.directory) == folder, at >= e.at, at - e.at <= Self.timeout else { return false }
            if let resuming = e.resuming { return source == "resume" && (isNew || sessionID == resuming) }
            return source == "startup" && isNew
        }
        if let roleID, let i = waiting.firstIndex(where: { fits($0) && $0.roleID == roleID }) {
            return .carried(waiting.remove(at: i).roleID)
        }
        guard let i = waiting.firstIndex(where: fits) else { return nil }
        if !waiting[i].candidates.contains(where: { $0.sessionID == sessionID }) {
            waiting[i].candidates.append(Candidate(sessionID: sessionID, roleID: roleID))
        }
        return .candidate(expected: waiting[i].roleID, got: roleID)
    }

    /// The launches whose time is up, each with what it came to; they are no longer waited for.
    public mutating func expire(now: Double) -> [Settled] {
        let late = waiting.filter { now - $0.at > Self.timeout }
        waiting.removeAll { now - $0.at > Self.timeout }
        return late.map { e in
            switch e.candidates.count {
            case 0: return Settled(expectation: e, verdict: .notStarted(expected: e.roleID), sessionID: nil)
            case 1:
                let c = e.candidates[0]
                let verdict: Verdict = c.roleID.map { .different(expected: e.roleID, got: $0) } ?? .missing(expected: e.roleID)
                return Settled(expectation: e, verdict: verdict, sessionID: c.sessionID)
            default: return Settled(expectation: e, verdict: .several(expected: e.roleID, count: e.candidates.count), sessionID: nil)
            }
        }
    }

    /// The same folder however it is written (a trailing slash, `.` or `..`); symlinks are resolved by
    /// the caller, which may touch the file system.
    static func folder(_ path: String) -> String { (path as NSString).standardizingPath }
}
