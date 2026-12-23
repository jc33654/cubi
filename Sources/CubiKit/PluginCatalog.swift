import CryptoKit
import Foundation

/// The plugins Cubi itself offers to install, and the check a download must pass before anything is
/// unpacked (0.4 B2). Trust comes from this list being compiled into Cubi, which is signed: each entry
/// names its plugin's Ed25519 public key. A release carries `<asset>.sig`, the signature only (64 bytes,
/// base64); what was signed is never read from the download but rebuilt here from the entry's id, the
/// release's version and the SHA-256 of the bytes in hand.
public enum PluginCatalog {
    public struct Entry: Sendable, Equatable {
        public let id: String
        public let name: String
        /// `owner/repo` on GitHub.
        public let repo: String
        /// The release asset, e.g. `sprint.zip`; its signature is `<asset>.sig`.
        public let asset: String
        /// Ed25519 public key, raw (32 bytes).
        public let publicKey: Data
        /// Older releases are refused even with a valid signature (a new install fed an old one).
        public let minimumVersion: PluginVersion

        public init(id: String, name: String, repo: String, asset: String, publicKey: Data, minimumVersion: PluginVersion) {
            self.id = id
            self.name = name
            self.repo = repo
            self.asset = asset
            self.publicKey = publicKey
            self.minimumVersion = minimumVersion
        }
    }

    /// Each key is the public half of the one its plugin's author made (`scripts/plugin-key.swift generate`,
    /// docs/plugin-signing.md); each minimum is the first release that carries a `.sig`.
    public static let entries: [Entry] = [
        Entry(id: "lan-nudge", name: "LAN Nudge", repo: "jc33654/cubi-lan-nudge", asset: "lan-nudge.zip",
              publicKey: Data(base64Encoded: "lABpe9FbtrpwmjxWyP5YZxMxbuBk3zm1z5h0ws/Iq6Q=")!, minimumVersion: PluginVersion("0.1.2")!),
        Entry(id: "sprint", name: "Sprint", repo: "jc33654/cubi-sprint", asset: "sprint.zip",
              publicKey: Data(base64Encoded: "LVv42uxI57CuLVK0hDI3TEogrUF3ceZvgLnaop1xos0=")!, minimumVersion: PluginVersion("0.2.0")!),
    ]

    public enum Failure: Error, Equatable, Sendable {
        /// The `.sig` is not one line of base64 for 64 bytes.
        case malformedSignature
        /// The entry's public key is not a 32-byte Ed25519 key.
        case malformedKey
        /// Signed by another key, or for another id, version or file.
        case signatureMismatch
        case belowMinimum(PluginVersion)
    }

    /// What the plugin's author signed: the format's name, the id, the version, the zip's SHA-256 (hex).
    public static func statement(id: String, version: PluginVersion, sha256: String) -> Data {
        Data("cubi-plugin-v1\n\(id)\n\(version)\n\(sha256)\n".utf8)
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// The download is genuine: `signature` (the `.sig` file's text) verifies `zip` as `entry`'s plugin at
    /// `version`, by `entry`'s key, and `version` is not below the entry's minimum. Returns the zip's SHA-256.
    public static func verify(zip: Data, signature: String, version: PluginVersion, entry: Entry) -> Result<String, Failure> {
        // One trailing newline is allowed; base64 decoding refuses any other whitespace or line.
        var text = Substring(signature)
        if text.hasSuffix("\n") { text = text.dropLast() }
        guard let raw = Data(base64Encoded: String(text)), raw.count == 64 else {
            return .failure(.malformedSignature)
        }
        guard let key = try? Curve25519.Signing.PublicKey(rawRepresentation: entry.publicKey) else { return .failure(.malformedKey) }
        let sha = sha256Hex(zip)
        guard key.isValidSignature(raw, for: statement(id: entry.id, version: version, sha256: sha)) else {
            return .failure(.signatureMismatch)
        }
        guard version >= entry.minimumVersion else { return .failure(.belowMinimum(entry.minimumVersion)) }
        return .success(sha)
    }
}

/// `major.minor.patch`, each `0` or 1–9 ASCII digits not starting with `0` (semver's rule), nothing else:
/// no `v`, no suffix, no spaces or newlines. One tag, one version: `0.01.2` is refused, not read as 0.1.2.
public struct PluginVersion: Comparable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        let numbers = parts.compactMap { part -> Int? in
            guard (1...9).contains(part.count), part.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) }),
                  part == "0" || !part.hasPrefix("0") else { return nil }
            return Int(part)
        }
        guard numbers.count == 3 else { return nil }
        (major, minor, patch) = (numbers[0], numbers[1], numbers[2])
    }

    /// A release tag: `v` and a version, e.g. `v0.1.2`.
    public init?(tag: String) {
        guard tag.hasPrefix("v") else { return nil }
        self.init(String(tag.dropFirst()))
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (a: PluginVersion, b: PluginVersion) -> Bool {
        (a.major, a.minor, a.patch) < (b.major, b.minor, b.patch)
    }
}
