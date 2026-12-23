import CryptoKit
import Foundation
import Testing
@testable import CubiKit

// The catalog's check, with real keys made here by CryptoKit (the same calls a plugin's author signs
// with) and a made-up zip body; the ids, repos and versions are the shapes the plan uses (sprint,
// lan-nudge, 0.1.2).

private struct Signer {
    let key = Curve25519.Signing.PrivateKey()
    var publicKey: Data { key.publicKey.rawRepresentation }

    func entry(id: String = "lan-nudge", minimum: String = "0.1.2") -> PluginCatalog.Entry {
        PluginCatalog.Entry(id: id, name: "LAN Nudge", repo: "jc33654/cubi-lan-nudge", asset: "lan-nudge.zip",
                            publicKey: publicKey, minimumVersion: PluginVersion(minimum)!)
    }

    /// What the author's `sign` writes: base64 of the 64-byte signature and a newline.
    func sig(_ zip: Data, id: String = "lan-nudge", version: String = "0.1.2") throws -> String {
        let statement = PluginCatalog.statement(id: id, version: PluginVersion(version)!, sha256: PluginCatalog.sha256Hex(zip))
        return try key.signature(for: statement).base64EncodedString() + "\n"
    }
}

private let zip = Data("PK\u{3}\u{4} a made-up zip body".utf8)

@Test func aGenuineReleaseVerifiesAndGivesItsSHA256() throws {
    let s = Signer()
    let result = PluginCatalog.verify(zip: zip, signature: try s.sig(zip), version: PluginVersion("0.1.2")!, entry: s.entry())
    #expect(result == .success(PluginCatalog.sha256Hex(zip)))
    #expect(PluginCatalog.sha256Hex(zip).count == 64)
}

@Test func anythingSignedForSomethingElseIsRefused() throws {
    let s = Signer(), other = Signer()
    let v = PluginVersion("0.1.2")!
    // Another key.
    #expect(PluginCatalog.verify(zip: zip, signature: try other.sig(zip), version: v, entry: s.entry()) == .failure(.signatureMismatch))
    // Another plugin's signature by the same key: the id is in what was signed.
    #expect(PluginCatalog.verify(zip: zip, signature: try s.sig(zip, id: "sprint"), version: v, entry: s.entry()) == .failure(.signatureMismatch))
    // An older release's signature passed off as this version.
    #expect(PluginCatalog.verify(zip: zip, signature: try s.sig(zip, version: "0.1.1"), version: v, entry: s.entry()) == .failure(.signatureMismatch))
    // One byte of the zip changed.
    var changed = zip
    changed[changed.startIndex] ^= 1
    #expect(PluginCatalog.verify(zip: changed, signature: try s.sig(zip), version: v, entry: s.entry()) == .failure(.signatureMismatch))
}

@Test func aSignatureFileThatIsNotOneLineOf64BytesIsRefused() throws {
    let s = Signer()
    let good = try s.sig(zip)
    let v = PluginVersion("0.1.2")!
    let raw = Data(base64Encoded: good.trimmingCharacters(in: .newlines))!
    for bad in ["", "not base64!", raw.prefix(63).base64EncodedString(), (raw + Data([0])).base64EncodedString(),
                good + "\n", good + good, " " + good, good.replacingOccurrences(of: "\n", with: "\r\n")] {
        #expect(PluginCatalog.verify(zip: zip, signature: bad, version: v, entry: s.entry()) == .failure(.malformedSignature), "\(bad.debugDescription)")
    }
    // Without its trailing newline it is still the same signature.
    #expect(PluginCatalog.verify(zip: zip, signature: good.trimmingCharacters(in: .newlines), version: v, entry: s.entry()) != .failure(.malformedSignature))
}

@Test func aKeyThatIsNot32BytesIsRefused() throws {
    let s = Signer()
    let entry = PluginCatalog.Entry(id: "lan-nudge", name: "LAN Nudge", repo: "jc33654/cubi-lan-nudge", asset: "lan-nudge.zip",
                                    publicKey: s.publicKey.prefix(31), minimumVersion: PluginVersion("0.1.2")!)
    #expect(PluginCatalog.verify(zip: zip, signature: try s.sig(zip), version: PluginVersion("0.1.2")!, entry: entry) == .failure(.malformedKey))
}

@Test func aValidSignatureBelowTheMinimumIsRefused() throws {
    let s = Signer()
    let result = PluginCatalog.verify(zip: zip, signature: try s.sig(zip, version: "0.1.1"), version: PluginVersion("0.1.1")!,
                                      entry: s.entry(minimum: "0.1.2"))
    #expect(result == .failure(.belowMinimum(PluginVersion("0.1.2")!)))
}

// The catalog Cubi ships. The keys are written out a second time here, copied from what each author
// published, so a change to either copy fails.
@Test func theShippedCatalogIsExactlyTheTwoPluginsAsPublished() {
    let shipped = PluginCatalog.entries.map {
        [$0.id, $0.name, $0.repo, $0.asset, $0.publicKey.base64EncodedString(), $0.minimumVersion.description]
    }
    #expect(shipped == [
        ["lan-nudge", "LAN Nudge", "jc33654/cubi-lan-nudge", "lan-nudge.zip", "lABpe9FbtrpwmjxWyP5YZxMxbuBk3zm1z5h0ws/Iq6Q=", "0.1.2"],
        ["sprint", "Sprint", "jc33654/cubi-sprint", "sprint.zip", "LVv42uxI57CuLVK0hDI3TEogrUF3ceZvgLnaop1xos0=", "0.2.0"],
    ])
}

@Test func everyCatalogKeyIsA32ByteEd25519KeyAndNoIdRepeats() {
    #expect(!PluginCatalog.entries.isEmpty)
    for entry in PluginCatalog.entries {
        #expect(entry.publicKey.count == 32, "\(entry.id)")
        #expect((try? Curve25519.Signing.PublicKey(rawRepresentation: entry.publicKey)) != nil, "\(entry.id)")
    }
    #expect(Set(PluginCatalog.entries.map(\.id)).count == PluginCatalog.entries.count)
}

@Test func versionsAreThreeRunsOfASCIIDigitsAndCompareAsNumbers() {
    for good in ["0.1.2", "0.0.0", "10.0.0", "1.20.300", "999999999.0.1"] { #expect(PluginVersion(good)?.description == good) }
    for bad in ["", "1.2", "1.2.3.4", "v1.2.3", "1.2.3-beta", "1.2.3\n", " 1.2.3", "1..3", "1.2.x", "+1.2.3", "-1.2.3",
                "01.2.3", "0.01.2", "00.0.0", "0.1.02",
                "\u{FF11}.2.3", "1.2.\u{0663}", "1234567890.0.0"] {
        #expect(PluginVersion(bad) == nil, "\(bad.debugDescription)")
    }
    #expect(PluginVersion(tag: "v0.1.2")?.description == "0.1.2")
    #expect(PluginVersion(tag: "0.1.2") == nil && PluginVersion(tag: "v0.1.2\n") == nil && PluginVersion(tag: "V0.1.2") == nil)
    #expect(PluginVersion("0.1.10")! > PluginVersion("0.1.9")!)
    #expect(PluginVersion("0.2.0")! > PluginVersion("0.1.99")!)
    #expect(PluginVersion("1.0.0")! == PluginVersion("1.0.0")!)
}
