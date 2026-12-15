import Foundation

/// The role cards, kept in `roles.json` in `directory`: {"version": 1, "roles": […]}. `directory` is a folder
/// of the roles' own (the app gives ~/.cubi/roles), made 0700 on every save as SessionLaunch's
/// ~/.cubi/launch is, so never pass a folder that holds anything else.
/// The file is the user's alone (0600) and written whole or not at all. A file this
/// Cubi cannot read (broken, a newer version, a card that does not hold up) is never written over:
/// loading says why, and saving refuses until it is dealt with.
public struct RoleStore: Sendable {
    public static let fileName = "roles.json"
    public static let version = 1

    public let directory: URL
    public var url: URL { directory.appendingPathComponent(Self.fileName) }

    public init(directory: URL) {
        self.directory = directory
    }

    public enum Failure: Error, Equatable {
        case unreadable
        case malformed
        case newerVersion(Int)
        /// A card in the file, by its place in the list, and what is wrong with it.
        case invalid(index: Int, [RoleCard.Problem])
        case writeFailed
    }

    private struct File: Codable {
        var version: Int
        var roles: [RoleCard]
    }

    /// The roles in the file; none when there is no file yet.
    public func load() throws(Failure) -> [RoleCard] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        guard let data = try? Data(contentsOf: url) else { throw .unreadable }
        guard let head = try? JSONDecoder().decode(Head.self, from: data) else { throw .malformed }
        guard head.version <= Self.version else { throw .newerVersion(head.version) }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { throw .malformed }
        for (i, role) in file.roles.enumerated() {
            let problems = role.problems(among: Array(file.roles[..<i]))
            if !problems.isEmpty { throw .invalid(index: i, problems) }
        }
        return file.roles
    }

    /// Writes `roles` as the whole list. Refuses a list that does not hold up, and an existing file it
    /// cannot read: that one stays as it is.
    public func save(_ roles: [RoleCard]) throws(Failure) {
        for (i, role) in roles.enumerated() {
            let problems = role.problems(among: Array(roles[..<i]))
            if !problems.isEmpty { throw .invalid(index: i, problems) }
        }
        _ = try load()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(File(version: Self.version, roles: roles)) else { throw .writeFailed }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        } catch { throw .writeFailed }
        let temp = directory.appendingPathComponent(".\(Self.fileName).cubi-\(ProcessInfo.processInfo.processIdentifier)")
        try? fm.removeItem(at: temp)
        guard fm.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw .writeFailed }
        guard rename(temp.path, url.path) == 0 else {
            try? fm.removeItem(at: temp)
            throw .writeFailed
        }
    }

    private struct Head: Decodable {
        var version: Int
    }
}
