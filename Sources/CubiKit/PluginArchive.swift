import Foundation

/// Unpacking a plugin's zip (0.4 B2b) after its signature checked out. ditto keeps every write inside the
/// folder it is given, but some things it does quietly and leaves no trace of: a name twice (the last one
/// wins), two names differing only in case (one file on APFS), a symbolic link (made, and written through
/// if it can). So the entries the central directory lists are checked before unpacking, and the unpacked
/// tree after it, with lstat: it must hold exactly those files and nothing else. ditto unpacks by the local
/// headers, so a file left out of the central directory gets past the first check; the tree check stops it.
///
/// Known limit: sizes in the zip can lie. The actual size is only checked once ditto has finished, so a zip
/// bomb would fill the disk first. Only a zip whose signature verified (PluginCatalog.verify, the author's
/// private key) ever reaches this: call it after that, never before.
public enum PluginArchive {
    public struct Limits: Sendable {
        public var files: Int
        public var bytes: Int
        public static let standard = Limits(files: 500, bytes: 50 << 20)
        public init(files: Int, bytes: Int) { self.files = files; self.bytes = bytes }
    }

    public enum Failure: Error, Equatable, Sendable {
        /// Not a zip this reads (or ZIP64, which no plugin needs).
        case unreadable
        /// A name that is not a plain relative path under `<id>/`: `..`, absolute, `\`, control
        /// characters, not NFC, AppleDouble (`._x`, `__MACOSX`), or outside the plugin's folder.
        case badName(String)
        /// The same name twice, or two that differ only in case.
        case duplicate(String)
        /// Anything but a folder or a regular file (a symbolic link, a device…), or a file with other links.
        case notAPlainFile(String)
        case tooMany
        case tooLarge
        case unpackFailed
        /// The unpacked tree is not exactly the listed files.
        case treeDiffers(String)
    }

    struct Entry: Equatable {
        var name: String
        var size: UInt64
        var mode: UInt16
        var isDirectory: Bool { name.hasSuffix("/") }
    }

    /// Unpacks `zip` (already verified) into `into`, an empty folder, and returns `<into>/<id>`.
    public static func unpack(_ zip: URL, id: String, into folder: URL, limits: Limits = .standard) -> Result<URL, Failure> {
        guard let data = try? Data(contentsOf: zip), let entries = centralDirectory(data) else { return .failure(.unreadable) }
        if let failure = check(entries, id: id, limits: limits) { return .failure(failure) }
        guard (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true else { return .failure(.unpackFailed) }
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", "--norsrc", "--noextattr", "--noqtn", "--noacl", zip.path, folder.path]
        ditto.standardOutput = FileHandle.nullDevice
        ditto.standardError = FileHandle.nullDevice
        guard (try? ditto.run()) != nil else { return .failure(.unpackFailed) }
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { return .failure(.unpackFailed) }
        let files = Set(entries.filter { !$0.isDirectory }.map(\.name))
        if let failure = checkTree(folder, id: id, files: files, limits: limits) { return .failure(failure) }
        return .success(folder.appendingPathComponent(id, isDirectory: true))
    }

    /// The names, before anything is written.
    static func check(_ entries: [Entry], id: String, limits: Limits) -> Failure? {
        guard entries.count <= limits.files else { return .tooMany }
        var seen = Set<String>(), folded = Set<String>(), total: UInt64 = 0
        for e in entries {
            let path = e.isDirectory ? String(e.name.dropLast()) : e.name
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            guard !path.isEmpty, parts.first.map(String.init) == id,
                  parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix("._") && $0 != "__MACOSX" }),
                  !e.name.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F || $0 == "\\" }),
                  // Scalar by scalar: String's == holds NFD and NFC spellings equal.
                  e.name.unicodeScalars.elementsEqual(e.name.precomposedStringWithCanonicalMapping.unicodeScalars) else { return .badName(e.name) }
            let type = e.mode & 0o170000
            guard type == 0 || type == (e.isDirectory ? 0o040000 : 0o100000) else { return .notAPlainFile(e.name) }
            guard seen.insert(path).inserted, folded.insert(path.lowercased()).inserted else { return .duplicate(e.name) }
            total += e.size
            guard total <= UInt64(limits.bytes) else { return .tooLarge }
        }
        return nil
    }

    /// What ditto made: only `<id>/` at the top, only folders and regular files with one link, exactly
    /// the listed files, within the size limit.
    static func checkTree(_ folder: URL, id: String, files: Set<String>, limits: Limits) -> Failure? {
        guard (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) == [id] else { return .treeDiffers("最上層") }
        var found = Set<String>(), total = 0
        var pending = [id]
        while let relative = pending.popLast() {
            var info = stat()
            guard lstat(folder.appendingPathComponent(relative).path, &info) == 0 else { return .treeDiffers(relative) }
            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent(relative).path) else {
                    return .treeDiffers(relative)
                }
                pending += names.map { relative + "/" + $0 }
            case S_IFREG where info.st_nlink == 1:
                found.insert(relative)
                total += Int(info.st_size)
                guard total <= limits.bytes else { return .tooLarge }
            default:
                return .notAPlainFile(relative)
            }
        }
        if let extra = found.subtracting(files).sorted().first { return .treeDiffers(extra) }
        if let missing = files.subtracting(found).sorted().first { return .treeDiffers(missing) }
        return nil
    }

    /// The central directory: each entry's name (UTF-8), uncompressed size and Unix mode. nil for anything
    /// it cannot read with every offset in bounds, and for ZIP64.
    static func centralDirectory(_ d: Data) -> [Entry]? {
        let b = [UInt8](d)
        func u16(_ i: Int) -> Int? { i >= 0 && i + 2 <= b.count ? Int(b[i]) | Int(b[i + 1]) << 8 : nil }
        func u32(_ i: Int) -> Int? { guard let lo = u16(i), let hi = u16(i + 2) else { return nil }; return lo | hi << 16 }
        // The end record is in the last 22 + 65535 bytes (its comment is at most 65535 long).
        guard b.count >= 22, let end = stride(from: b.count - 22, through: max(0, b.count - 22 - 65_535), by: -1)
            .first(where: { u32($0) == 0x0605_4b50 }),
              let count = u16(end + 10), let start = u32(end + 16), count != 0xFFFF, start != 0xFFFF_FFFF else { return nil }
        var entries: [Entry] = [], at = start
        for _ in 0..<count {
            guard u32(at) == 0x0201_4b50, let size = u32(at + 24), size != 0xFFFF_FFFF, let nameLength = u16(at + 28),
                  let extra = u16(at + 30), let comment = u16(at + 32), let external = u32(at + 38),
                  at + 46 + nameLength <= b.count,
                  let name = String(bytes: b[(at + 46)..<(at + 46 + nameLength)], encoding: .utf8) else { return nil }
            entries.append(Entry(name: name, size: UInt64(size), mode: UInt16(truncatingIfNeeded: external >> 16)))
            at += 46 + nameLength + extra + comment
        }
        return entries
    }
}
