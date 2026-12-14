import Foundation
import Testing
@testable import CubiKit

// Plugin zips made here by Python's own zipfile module (/usr/bin/python3 -I: no site-packages, no .pyc
// written), so a hostile entry is spelled exactly as a hostile zip would hold it. Unpacked with the real
// /usr/bin/ditto into a fresh temp folder.

private let python = "/usr/bin/python3"
private let maker = """
import io, json, stat, struct, sys, zipfile
spec = json.load(sys.stdin)
buf = io.BytesIO()
with zipfile.ZipFile(buf, "w") as f:
    for e in spec["entries"]:
        i = zipfile.ZipInfo(e["name"])
        if "link" in e:
            i.external_attr = (stat.S_IFLNK | 0o777) << 16
            f.writestr(i, e["link"])
        else:
            i.external_attr = (stat.S_IFREG | 0o644) << 16
            f.writestr(i, e.get("text", ""))
data = buf.getvalue()
hide = [n.encode() for n in spec.get("hide", [])]
if hide:
    # Keep every local entry; drop the hidden ones from the central directory (and its counts).
    end = data.rfind(b"PK\\x05\\x06")
    size, start = struct.unpack("<II", data[end + 12:end + 20])
    records, i = [], start
    while i < start + size:
        n, x, c = struct.unpack("<HHH", data[i + 28:i + 34])
        records.append(data[i:i + 46 + n + x + c])
        i += 46 + n + x + c
    kept = [r for r in records if r[46:46 + struct.unpack("<H", r[28:30])[0]] not in hide]
    directory = b"".join(kept)
    tail = bytearray(data[end:])
    struct.pack_into("<HHII", tail, 8, len(kept), len(kept), len(directory), start)
    data = data[:start] + directory + bytes(tail)
open(spec["out"], "wb").write(data)
"""

private struct Scratch {
    let root: URL
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("archive-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// A zip of `entries`: (name, text) for a file, (name, nil, target) for a symbolic link. Names in
    /// `hide` keep their local entry but are left out of the central directory.
    func zip(_ entries: [(String, String?, String?)], hide: [String] = []) throws -> URL {
        try #require(FileManager.default.isExecutableFile(atPath: python), "these tests need \(python) to build their zips")
        let out = root.appendingPathComponent(UUID().uuidString + ".zip")
        let list = entries.map { e -> [String: String] in e.2.map { ["name": e.0, "link": $0] } ?? ["name": e.0, "text": e.1 ?? ""] }
        let input = try JSONSerialization.data(withJSONObject: ["out": out.path, "entries": list, "hide": hide] as [String: Any])
        let p = Process(), stdin = Pipe()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = ["-I", "-c", maker]
        p.standardInput = stdin
        try p.run()
        stdin.fileHandleForWriting.write(input)
        try stdin.fileHandleForWriting.close()
        p.waitUntilExit()
        try #require(p.terminationStatus == 0)
        return out
    }

    func folder() throws -> URL {
        let f = root.appendingPathComponent("into-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        return f
    }

    func isEmpty(_ f: URL) -> Bool { (try? FileManager.default.contentsOfDirectory(atPath: f.path))?.isEmpty == true }
    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

@Test func aPlainPluginZipUnpacksToItsOwnFolder() throws {
    let s = try Scratch(); defer { s.cleanUp() }
    let zip = try s.zip([("lan-nudge/manifest.json", "{}", nil), ("lan-nudge/bin/helper", "x", nil)])
    let into = try s.folder()
    let result = PluginArchive.unpack(zip, id: "lan-nudge", into: into)
    #expect(result == .success(into.appendingPathComponent("lan-nudge", isDirectory: true)))
    #expect(FileManager.default.fileExists(atPath: into.appendingPathComponent("lan-nudge/bin/helper").path))
}

/// The three things ditto does without a trace: a name twice, names differing only in case, a link.
@Test func whatDittoWouldDoQuietlyIsRefusedBeforeAnythingIsWritten() throws {
    let s = try Scratch(); defer { s.cleanUp() }
    let cases: [([(String, String?, String?)], PluginArchive.Failure)] = [
        ([("lan-nudge/a.txt", "1", nil), ("lan-nudge/a.txt", "2", nil)], .duplicate("lan-nudge/a.txt")),
        ([("lan-nudge/A.txt", "1", nil), ("lan-nudge/a.txt", "2", nil)], .duplicate("lan-nudge/a.txt")),
        ([("lan-nudge/l", nil, "../outside"), ("lan-nudge/l/written.txt", "x", nil)], .notAPlainFile("lan-nudge/l")),
    ]
    for (entries, failure) in cases {
        let into = try s.folder()
        #expect(try PluginArchive.unpack(try s.zip(entries), id: "lan-nudge", into: into) == .failure(failure))
        #expect(s.isEmpty(into))
    }
}

/// ditto unpacks by the local headers, entry after entry; the check before unpacking sees only the central
/// directory. A file left out of it is still unpacked, and the tree check after is what catches it.
@Test func aFileTheCentralDirectoryDoesNotListIsCaughtInTheUnpackedTree() throws {
    let s = try Scratch(); defer { s.cleanUp() }
    let zip = try s.zip([("lan-nudge/ok.txt", "ok", nil), ("lan-nudge/hidden.txt", "x", nil)], hide: ["lan-nudge/hidden.txt"])
    let data = try Data(contentsOf: zip)
    #expect(PluginArchive.centralDirectory(data)?.map(\.name) == ["lan-nudge/ok.txt"])
    #expect(try PluginArchive.unpack(zip, id: "lan-nudge", into: try s.folder()) == .failure(.treeDiffers("lan-nudge/hidden.txt")))
}

@Test func namesThatAreNotPlainPathsUnderThePluginsFolderAreRefused() throws {
    let s = try Scratch(); defer { s.cleanUp() }
    for name in ["lan-nudge/../../escaped.txt", "/tmp/escaped.txt", "lan-nudge/./x", "lan-nudge//x", "lan-nudge/a\\b",
                 "lan-nudge/e\u{301}.txt", "lan-nudge/._x", "__MACOSX/lan-nudge/x", "other/x", "lan-nudgex/y", "lan-nudge/tab\there"] {
        let into = try s.folder()
        let result = PluginArchive.unpack(try s.zip([("lan-nudge/ok.txt", "ok", nil), (name, "x", nil)]), id: "lan-nudge", into: into)
        #expect(result == .failure(.badName(name)), "\(name.debugDescription)")
        #expect(s.isEmpty(into))
    }
}

@Test func tooManyOrTooLargeIsRefusedFromTheListAlone() throws {
    let s = try Scratch(); defer { s.cleanUp() }
    let zip = try s.zip([("sprint/a", String(repeating: "x", count: 100), nil), ("sprint/b", "y", nil)])
    #expect(try PluginArchive.unpack(zip, id: "sprint", into: try s.folder(), limits: .init(files: 1, bytes: 1000)) == .failure(.tooMany))
    #expect(try PluginArchive.unpack(zip, id: "sprint", into: try s.folder(), limits: .init(files: 10, bytes: 50)) == .failure(.tooLarge))
}

@Test func whatIsNotAZipOrNotAnEmptyFolderIsRefused() throws {
    let s = try Scratch(); defer { s.cleanUp() }
    let zip = try s.zip([("sprint/a", "x", nil)])
    let truncated = s.root.appendingPathComponent("truncated.zip")
    try Data(try Data(contentsOf: zip).prefix(30)).write(to: truncated)
    #expect(try PluginArchive.unpack(truncated, id: "sprint", into: try s.folder()) == .failure(.unreadable))
    let used = try s.folder()
    try Data("x".utf8).write(to: used.appendingPathComponent("already"))
    #expect(try PluginArchive.unpack(zip, id: "sprint", into: used) == .failure(.unpackFailed))
}

/// The tree check alone, on folders made here: what ditto could leave that the list does not say.
@Test func theUnpackedTreeMustBeExactlyTheListedFiles() throws {
    let s = try Scratch(); defer { s.cleanUp() }
    let fm = FileManager.default
    func tree(_ make: (URL) throws -> Void) throws -> URL {
        let f = try s.folder()
        try fm.createDirectory(at: f.appendingPathComponent("p"), withIntermediateDirectories: true)
        try Data("a".utf8).write(to: f.appendingPathComponent("p/a"))
        try make(f)
        return f
    }
    let limits = PluginArchive.Limits.standard
    #expect(try PluginArchive.checkTree(try tree { _ in }, id: "p", files: ["p/a"], limits: limits) == nil)
    #expect(try PluginArchive.checkTree(try tree { try fm.createSymbolicLink(atPath: $0.appendingPathComponent("p/l").path, withDestinationPath: "/") },
                                    id: "p", files: ["p/a"], limits: limits) == .notAPlainFile("p/l"))
    #expect(try PluginArchive.checkTree(try tree { try fm.linkItem(at: $0.appendingPathComponent("p/a"), to: $0.appendingPathComponent("p/b")) },
                                    id: "p", files: ["p/a", "p/b"], limits: limits) == .notAPlainFile("p/a")
            || (try PluginArchive.checkTree(try tree { try fm.linkItem(at: $0.appendingPathComponent("p/a"), to: $0.appendingPathComponent("p/b")) },
                                       id: "p", files: ["p/a", "p/b"], limits: limits) == .notAPlainFile("p/b")))
    #expect(try PluginArchive.checkTree(try tree { try Data().write(to: $0.appendingPathComponent("p/extra")) },
                                    id: "p", files: ["p/a"], limits: limits) == .treeDiffers("p/extra"))
    #expect(try PluginArchive.checkTree(try tree { _ in }, id: "p", files: ["p/a", "p/gone"], limits: limits) == .treeDiffers("p/gone"))
    #expect(try PluginArchive.checkTree(try tree { try Data().write(to: $0.appendingPathComponent("top")) },
                                    id: "p", files: ["p/a"], limits: limits) == .treeDiffers("最上層"))
    #expect(try PluginArchive.checkTree(try tree { _ in }, id: "p", files: ["p/a"], limits: .init(files: 10, bytes: 0)) == .tooLarge)
}
