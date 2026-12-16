// Per-session overrides of a robot's shape and colour, chosen by the user from the island.
// Keyed by session id and remembered (the app persists them), so a session keeps its look when it
// comes back and across launches. Capped: when there are too many, the ones not currently live go
// first, oldest choice first.

public enum BotShape: String, CaseIterable, Sendable, Codable {
    case square, circle, triangle, hexagon

    public var displayName: String {
        switch self {
        case .square: return "方塊"
        case .circle: return "圓形"
        case .triangle: return "三角"
        case .hexagon: return "六角"
        }
    }
}

public struct BotLook: Sendable, Equatable, Codable {
    /// The shape the user picked from the island; nil: none picked (the session's role's, else the square).
    /// Picking 方塊 stores `.square`: over a role's shape it is a choice, not the absence of one.
    public var shape: BotShape?
    /// Index into `SessionPalette.colors` the user picked; nil: no colour picked (see `autoColor`).
    public var colorIndex: Int?
    /// true: the user picked 自動, the session's own automatic colour, over a role's colour. Absent in
    /// looks saved before roles (12-16), which read as nothing picked: the same, as those had no role.
    public var autoColor: Bool?

    public init(shape: BotShape? = nil, colorIndex: Int? = nil, autoColor: Bool? = nil) {
        self.shape = shape
        self.colorIndex = colorIndex
        self.autoColor = autoColor
    }

    public var isDefault: Bool { shape == nil && colorIndex == nil && autoColor != true }
}

/// A role's look, copied the first time its session showed up with it: deleting or changing the role
/// afterwards leaves it as it was (the session keeps the look it began with).
public struct RoleLook: Sendable, Equatable, Codable {
    public var name: String
    public var shape: BotShape
    /// nil: the session's own automatic colour (RoleCard.colorIndex).
    public var colorIndex: Int?

    public init(_ card: RoleCard) {
        name = card.name
        shape = card.shape
        colorIndex = card.colorIndex
    }
}

/// What a robot is drawn as: what the user picked, else its role's look, else the square in the
/// session's own automatic colour.
public struct ResolvedLook: Sendable, Equatable {
    public var shape: BotShape
    /// nil: the session's own automatic colour.
    public var colorIndex: Int?

    public init(shape: BotShape, colorIndex: Int?) {
        self.shape = shape
        self.colorIndex = colorIndex
    }
}

public struct BotLooks: Sendable, Equatable, Codable {
    public static let limit = 200

    public private(set) var bySession: [String: BotLook] = [:]
    /// Session ids, most recently changed first; the order `prune` evicts in.
    public private(set) var recent: [String] = []
    /// The look of the role each session was opened in, copied once (`adoptRole`).
    public private(set) var roles: [String: RoleLook] = [:]

    public init() {}

    enum CodingKeys: String, CodingKey { case bySession, recent, roles }

    /// Looks saved before roles have no `roles`: none.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bySession = try c.decode([String: BotLook].self, forKey: .bySession)
        recent = try c.decode([String].self, forKey: .recent)
        roles = try c.decodeIfPresent([String: RoleLook].self, forKey: .roles) ?? [:]
    }

    public func look(for sessionID: String) -> BotLook { bySession[sessionID] ?? BotLook() }

    public func roleLook(for sessionID: String) -> RoleLook? { roles[sessionID] }

    /// Whether the user picked a shape or a colour for it (what 回到角色的外觀 takes back).
    public func hasChoice(for sessionID: String) -> Bool { !look(for: sessionID).isDefault }

    /// The user's pick, else the role's, else the square in the session's own automatic colour.
    public func resolved(for sessionID: String) -> ResolvedLook {
        let pick = look(for: sessionID), role = roles[sessionID]
        let colour: Int? = pick.autoColor == true ? nil : pick.colorIndex ?? role?.colorIndex
        return ResolvedLook(shape: pick.shape ?? role?.shape ?? .square,
                            colorIndex: colour.map { max(0, min(SessionPalette.colors.count - 1, $0)) })
    }

    public mutating func setShape(_ shape: BotShape?, for sessionID: String) {
        var l = look(for: sessionID)
        l.shape = shape
        store(l, for: sessionID)
    }

    /// A colour picked; nil: no colour picked (自動 is `setAutoColor`).
    public mutating func setColorIndex(_ index: Int?, for sessionID: String) {
        var l = look(for: sessionID)
        l.colorIndex = index.map { max(0, min(SessionPalette.colors.count - 1, $0)) }
        l.autoColor = nil
        store(l, for: sessionID)
    }

    /// 自動 picked: the session's own automatic colour, whatever its role's.
    public mutating func setAutoColor(for sessionID: String) {
        var l = look(for: sessionID)
        l.colorIndex = nil
        l.autoColor = true
        store(l, for: sessionID)
    }

    /// 回到角色的外觀: the user's picks go, the role's look stays.
    public mutating func clearChoice(for sessionID: String) {
        store(BotLook(), for: sessionID)
    }

    /// Copies `card`'s look for the session unless it has one already (never overwritten). Whether it did.
    @discardableResult
    public mutating func adoptRole(_ card: RoleCard, for sessionID: String) -> Bool {
        guard roles[sessionID] == nil else { return false }
        roles[sessionID] = RoleLook(card)
        recent.removeAll { $0 == sessionID }
        recent.insert(sessionID, at: 0)
        return true
    }

    public mutating func remove(_ sessionID: String) {
        bySession.removeValue(forKey: sessionID)
        roles.removeValue(forKey: sessionID)
        recent.removeAll { $0 == sessionID }
    }

    /// Over the limit, drop looks of sessions that are not live, least recently changed first.
    /// Live sessions are never dropped. A session counts once, whether it has a pick, a role's look or both.
    public mutating func prune(keeping live: Set<String>, limit: Int = BotLooks.limit) {
        var excess = Set(bySession.keys).union(roles.keys).count - limit
        guard excess > 0 else { return }
        for id in recent.reversed() where excess > 0 && !live.contains(id) {
            remove(id)
            excess -= 1
        }
        // A saved `recent` that lost track of some keys must not leave the cap unreachable.
        for id in Set(bySession.keys).union(roles.keys).sorted() where excess > 0 && !live.contains(id) {
            remove(id)
            excess -= 1
        }
    }

    private mutating func store(_ look: BotLook, for sessionID: String) {
        recent.removeAll { $0 == sessionID }
        if look.isDefault {
            bySession.removeValue(forKey: sessionID)
        } else {
            bySession[sessionID] = look
        }
        if bySession[sessionID] != nil || roles[sessionID] != nil { recent.insert(sessionID, at: 0) }
    }
}

/// When a session's role look is copied: the first event that carries a role id (not only its start, so
/// a session Cubi only sees after a restart gets it too), once. The roles are read only when it may be
/// needed, and a session whose role was read and is not there is not asked again; a role file that
/// could not be read is tried again next time (once it is fixed, the session still gets its look).
public struct RoleLookAdoption: Sendable {
    public enum Lookup: Sendable { case roles([RoleCard]), unreadable }

    /// Sessions whose role id was looked up in a role file that read, and was not there.
    public private(set) var notFound: Set<String> = []
    /// Sessions already logged as finding the role file unreadable: it is read again on each of their
    /// events (a session sends many), but said once.
    public private(set) var loggedUnreadable: Set<String> = []

    public init() {}

    /// Whether this event needs the roles read.
    public func wants(sessionID: String, roleID: String?, looks: BotLooks) -> Bool {
        roleID != nil && looks.roleLook(for: sessionID) == nil && !notFound.contains(sessionID)
    }

    /// The role to copy, from what reading the roles gave: nil when it is not there (remembered) or the
    /// file could not be read (not remembered).
    /// Whether an unreadable role file is worth a log line for this session: the first time only.
    public mutating func firstUnreadable(sessionID: String) -> Bool {
        loggedUnreadable.insert(sessionID).inserted
    }

    public mutating func card(from lookup: Lookup, sessionID: String, roleID: String) -> RoleCard? {
        guard case .roles(let cards) = lookup else { return nil }
        if let card = cards.first(where: { $0.id == roleID }) { return card }
        notFound.insert(sessionID)
        return nil
    }
}
