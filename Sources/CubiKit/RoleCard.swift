import Foundation

/// A role a session can be opened in (0.4): its duties are appended to Claude Code's own system prompt
/// (`--append-system-prompt`), and the island draws its sessions in the role's look. Only what a role
/// is and how it looks: a role never carries permissions or tools. Kept by RoleStore.
public struct RoleCard: Codable, Equatable, Sendable, Identifiable {
    /// Made once when the role is created and never changed: sessions find their role by it
    /// (`CUBI_ROLE`), so it is plain enough for a command line and an environment variable.
    public var id: String
    public var name: String
    /// One line for the role list and the new-session window.
    public var summary: String
    /// What a session in this role is for, appended to the system prompt as it is.
    public var duties: String
    public var model: RoleModel
    public var shape: BotShape
    /// An index into SessionPalette; nil: the session's own automatic colour.
    public var colorIndex: Int?

    public init(id: String, name: String, summary: String = "", duties: String, model: RoleModel = .inherit,
                shape: BotShape = .square, colorIndex: Int? = nil) {
        self.id = id
        self.name = name
        self.summary = summary
        self.duties = duties
        self.model = model
        self.shape = shape
        self.colorIndex = colorIndex
    }

    public static let idLimit = 40
    public static let nameLimit = 40
    public static let summaryLimit = 200
    /// The duties go on the command line (or into the launch script when too long to type).
    public static let dutiesLimit = 8000

    public enum Problem: Equatable, Sendable {
        case badID
        case emptyName
        case nameTooLong
        /// Claude Code's agent names cannot hold one; kept out so a role can become one later.
        case colonInName
        case summaryTooLong
        case emptyDuties
        case dutiesTooLong
        case colorOutOfRange
        case nameTaken
        case idTaken
    }

    /// What is wrong with this card among `others` (the rest of the roles, without this one).
    public func problems(among others: [RoleCard] = []) -> [Problem] {
        var found: [Problem] = []
        if !Self.isValidID(id) { found.append(.badID) }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { found.append(.emptyName) }
        if name.count > Self.nameLimit { found.append(.nameTooLong) }
        if name.contains(":") { found.append(.colonInName) }
        if summary.count > Self.summaryLimit { found.append(.summaryTooLong) }
        if duties.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { found.append(.emptyDuties) }
        if duties.count > Self.dutiesLimit { found.append(.dutiesTooLong) }
        if let colorIndex, !SessionPalette.colors.indices.contains(colorIndex) { found.append(.colorOutOfRange) }
        if !trimmed.isEmpty, others.contains(where: { Self.sameName($0.name, name) }) { found.append(.nameTaken) }
        if others.contains(where: { $0.id == id }) { found.append(.idTaken) }
        return found
    }

    /// Lower-case letters, digits and hyphens, 1 to `idLimit` long: what `CUBI_ROLE` may hold. Anything
    /// else (from a hook's environment, say) is not a role.
    public static func isValidID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= idLimit else { return false }
        return id.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
    }

    /// A new id not in `taken`: "role-" and eight hex digits from `random`.
    public static func newID(taken: Set<String>, random: () -> UInt32 = { UInt32.random(in: .min ... .max) }) -> String {
        while true {
            let id = "role-" + String(format: "%08x", random())
            if !taken.contains(id) { return id }
        }
    }

    static func sameName(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == b.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// The model a role's sessions start on (`--model`); `inherit`: none given, whatever Claude Code would use.
/// The raw values are stored in roles.json.
public enum RoleModel: String, Codable, CaseIterable, Sendable {
    case inherit, sonnet, opus, haiku, fable
}
