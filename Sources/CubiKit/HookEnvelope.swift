import Foundation

/// Terminal identity the relay attaches from its own environment (hooks carry none themselves).
public struct HookClient: Sendable, Equatable, Codable {
    public var termProgram: String?
    public var bundleID: String?
    public var termSessionID: String?
    public var tty: String?
    /// true when the relay was run with `--restricted`: a session Cubi started in Claude Code's
    /// restricted mode. Absent (nil) for every other session.
    public var restricted: Bool?
    /// The role the session was opened in: the relay copies `CUBI_ROLE` from its environment. Absent
    /// (nil) when the session was not opened in a role.
    public var role: LenientRoleID?

    enum CodingKeys: String, CodingKey {
        case termProgram = "term_program"
        case bundleID = "bundle_id"
        case termSessionID = "term_session_id"
        case tty
        case restricted
        case role = "cubi_role"
    }

    public init(termProgram: String? = nil, bundleID: String? = nil, termSessionID: String? = nil, tty: String? = nil, restricted: Bool? = nil,
                role: String? = nil) {
        self.termProgram = termProgram
        self.bundleID = bundleID
        self.termSessionID = termSessionID
        self.tty = tty
        self.restricted = restricted
        self.role = role.map(LenientRoleID.init)
    }

    /// The role id, when there is one and it is a valid one (`RoleCard.isValidID`).
    public var roleID: String? { role?.id }

    /// Whether an approval for this session may offer "always allow": there must be a rule to
    /// add (`suggestions` from the request), and the session must not be a restricted one, which
    /// runs without the user's allow rules on purpose.
    public func offersAlwaysAllow(suggestions: JSONValue) -> Bool {
        suggestions.array?.isEmpty == false && restricted != true
    }
}

/// `client.cubi_role`. Any program can set `CUBI_ROLE`, so it is not trusted: anything that is not a
/// valid role id (not a string, too long, other characters) is read as no role, and never makes the
/// envelope unreadable — the session's events would be lost with it. Only this field decodes by hand;
/// the rest of `HookClient` keeps the synthesized decoding.
public struct LenientRoleID: Codable, Equatable, Sendable {
    public let id: String?

    public init(_ id: String?) {
        self.id = id.flatMap { RoleCard.isValidID($0) ? $0 : nil }
    }

    public init(from decoder: Decoder) throws {
        self.init(try? decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }
}

/// One line from cubi-hook: see docs/protocol.md.
public struct HookEnvelope: Sendable, Equatable, Codable {
    public var v: Int
    public var agent: String
    public var event: String?
    public var tool: String?
    public var pid: Int32
    public var ppid: Int32
    public var client: HookClient
    public var payload: JSONValue

    public init(v: Int = CubiInfo.protocolVersion, agent: String, event: String?, tool: String? = nil,
                pid: Int32 = 0, ppid: Int32 = 0, client: HookClient = HookClient(), payload: JSONValue) {
        self.v = v
        self.agent = agent
        self.event = event
        self.tool = tool
        self.pid = pid
        self.ppid = ppid
        self.client = client
        self.payload = payload
    }

    public static func parse(_ data: Data) throws -> HookEnvelope {
        try JSONDecoder().decode(HookEnvelope.self, from: data)
    }
}
