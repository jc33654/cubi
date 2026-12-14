#!/usr/bin/env swift
// Signing keys for the plugins Cubi offers to install (0.4 B2). Run by the plugin's author on her own Mac:
//
//   swift scripts/plugin-key.swift generate <id> <key file>
//       A new Ed25519 key, written once to <key file> encrypted with a passphrase (asked twice on the
//       terminal, never echoed); prints only PUBLIC=<public key>, which goes into Cubi's catalog.
//   swift scripts/plugin-key.swift sign <id> <version> <zip> <zip.sha256> --key <key file> --repo <clone> --tag v<version>
//       Checks the zip against its .sha256 and, file by file, against <clone> at the tag; then asks for the
//       passphrase and prints the signature (base64) for <zip>.sig.
//   swift scripts/plugin-key.swift verify <id> <version> <zip> <sig file> <public key>
//
// No network. The only file it writes is the key file, by generate. The private key is never printed.
// The key file: lines `cubi-plugin-key-v1`, `id=…`, `iterations=…`, `salt=…` (authenticated as AES-GCM's
// additional data, so a lowered count, another salt or another plugin's file fails to open), then
// `nonce=…` and `data=…` (AES-256-GCM of the 32-byte private key, under PBKDF2-HMAC-SHA256 of the passphrase).

import CommonCrypto
import CryptoKit
import Darwin
import Foundation

let format = "cubi-plugin-key-v1"
let minimumIterations: UInt32 = 600_000
/// A damaged count far above this would keep PBKDF2 busy for hours: such a file does not open.
let maximumIterations: UInt32 = 10_000_000
let iterations: UInt32 = 600_000
let minimumPassphrase = 12
let cannotOpen = "通行碼不對或檔案壞了"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
func say(_ message: String) { FileHandle.standardError.write(Data((message + "\n").utf8)) }

/// Cubi's rule for plugin ids (PluginRemoval.isAcceptableID): a-z, 0-9 and `-`, a letter or digit first, 1–64.
func checkID(_ id: String) -> String {
    let s = Array(id.unicodeScalars)
    func ok(_ c: Unicode.Scalar) -> Bool { ("a"..."z").contains(c) || ("0"..."9").contains(c) }
    guard (1...64).contains(s.count), ok(s[0]), s.allSatisfy({ ok($0) || $0 == "-" }) else { fail("id 不對：\(id)") }
    return id
}
func checkVersion(_ v: String) -> String {
    let parts = v.split(separator: ".", omittingEmptySubsequences: false)
    // PluginVersion's rule in Cubi: each part `0` or digits not starting with `0`, so one tag is one version.
    guard parts.count == 3, parts.allSatisfy({ (1...9).contains($0.count) && $0.unicodeScalars.allSatisfy { ("0"..."9").contains($0) }
                                               && ($0 == "0" || !$0.hasPrefix("0")) }) else {
        fail("版本要是三段數字（不能有開頭的 0），例如 0.1.2：\(v)")
    }
    return v
}

/// The passphrase, from the terminal only (not argv, the environment or a pipe), not echoed.
func passphrase(_ prompt: String) -> [UInt8] {
    var buffer = [CChar](repeating: 0, count: 1024)
    defer { for i in buffer.indices { buffer[i] = 0 } }
    guard readpassphrase(prompt, &buffer, buffer.count, Int32(RPP_REQUIRE_TTY)) != nil else { fail("要在終端機裡執行（通行碼只從終端機讀）") }
    let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
    guard String(decoding: bytes, as: UTF8.self).count >= minimumPassphrase else { fail("通行碼至少要 \(minimumPassphrase) 個字") }
    return bytes
}

func derive(_ pass: [UInt8], salt: [UInt8], rounds: UInt32) -> SymmetricKey {
    var key = [UInt8](repeating: 0, count: 32)
    defer { for i in key.indices { key[i] = 0 } }
    let rc = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pass.map { CChar(bitPattern: $0) }, pass.count, salt, salt.count,
                                  CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &key, key.count)
    guard rc == kCCSuccess else { fail("金鑰衍生失敗（\(rc)）") }
    return SymmetricKey(data: key)
}

func header(id: String, rounds: UInt32, salt: [UInt8]) -> String {
    "\(format)\nid=\(id)\niterations=\(rounds)\nsalt=\(Data(salt).base64EncodedString())\n"
}

/// A directory inside a git work tree (it or a parent holds .git) is no place for a key.
func refuseGitWorkTree(_ file: String) {
    let parent = (file as NSString).deletingLastPathComponent
    guard let resolved = realpath(parent.isEmpty ? "." : parent, nil) else { fail("資料夾不存在：\(parent)（先建好，例如 mkdir -p -m 700 ~/.config/cubi/plugin-keys）") }
    var dir = String(cString: resolved)
    free(resolved)
    while true {
        if FileManager.default.fileExists(atPath: dir + "/.git") { fail("不能放在 git 工作樹裡（\(dir)）：換一個資料夾，例如 ~/.config/cubi/plugin-keys") }
        if dir == "/" { return }
        dir = (dir as NSString).deletingLastPathComponent
    }
}

func generate(id: String, file: String) {
    refuseGitWorkTree(file)
    // Said before the passphrase is asked for; the O_EXCL open below is what actually decides.
    if FileManager.default.fileExists(atPath: file) { fail("\(file) 已經存在，不覆蓋") }
    let first = passphrase("設定通行碼（至少 \(minimumPassphrase) 個字，不會顯示）：")
    guard passphrase("再輸入一次：") == first else { fail("兩次不一樣，沒有產生") }
    var random = SystemRandomNumberGenerator()
    let salt = (0..<16).map { _ in UInt8.random(in: .min ... .max, using: &random) }
    let key = Curve25519.Signing.PrivateKey()
    let head = header(id: id, rounds: iterations, salt: salt)
    guard let sealed = try? AES.GCM.seal(key.rawRepresentation, using: derive(first, salt: salt, rounds: iterations), authenticating: Data(head.utf8)) else {
        fail("加密失敗")
    }
    let body = head + "nonce=\(Data(sealed.nonce).base64EncodedString())\ndata=\((sealed.ciphertext + sealed.tag).base64EncodedString())\n"
    let fd = open(file, O_WRONLY | O_CREAT | O_EXCL, 0o600)
    guard fd >= 0 else { fail(errno == EEXIST ? "\(file) 已經存在，不覆蓋" : "建不了 \(file)：\(String(cString: strerror(errno)))") }
    let bytes = Array(body.utf8)
    guard write(fd, bytes, bytes.count) == bytes.count, fsync(fd) == 0, close(fd) == 0 else { fail("寫不進 \(file)") }
    print("PUBLIC=\(key.publicKey.rawRepresentation.base64EncodedString())")
    say("私鑰只在 \(file)（加密）。備份就是複製這個檔；通行碼不要跟它放在同一處。")
}

func openKey(id: String, file: String) -> Curve25519.Signing.PrivateKey {
    guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { fail(cannotOpen) }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    func value(_ i: Int, _ name: String) -> String? { lines.count > i && lines[i].hasPrefix(name + "=") ? String(lines[i].dropFirst(name.count + 1)) : nil }
    // The header is rebuilt from the id asked for, so another plugin's file does not open as this one.
    guard lines.count == 7, lines[0] == format, lines[6].isEmpty, value(1, "id") == id,
          let rounds = value(2, "iterations").flatMap({ UInt32($0) }), (minimumIterations...maximumIterations).contains(rounds),
          let salt = value(3, "salt").flatMap({ Data(base64Encoded: $0) }), salt.count == 16,
          let nonce = value(4, "nonce").flatMap({ Data(base64Encoded: $0) }).flatMap({ try? AES.GCM.Nonce(data: $0) }),
          let data = value(5, "data").flatMap({ Data(base64Encoded: $0) }), data.count == 48 else { fail(cannotOpen) }
    let pass = passphrase("通行碼（不會顯示）：")
    guard let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: data.prefix(32), tag: data.suffix(16)),
          let raw = try? AES.GCM.open(box, using: derive(pass, salt: Array(salt), rounds: rounds),
                                      authenticating: Data(header(id: id, rounds: rounds, salt: Array(salt)).utf8)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { fail(cannotOpen) }
    return key
}

func run(_ args: [String]) -> (status: Int32, out: Data) {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: args[0])
    p.arguments = Array(args.dropFirst())
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { fail("執行不了 \(args[0])") }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, data)
}

/// Where each file of a plugin's zip comes from in its repository, and what is built and so has no source.
func layout(_ id: String) -> (top: String, repoPrefix: String, built: Set<String>) {
    switch id {
    case "lan-nudge": ("lan-nudge/", "lan-nudge/", ["bin/lan-nudge-helper", "Licenses.txt"])
    case "sprint": ("sprint/", "", [])
    default: fail("不認得的套件 \(id)：這支腳本只知道 lan-nudge、sprint 的檔案怎麼對到 repo")
    }
}

func statement(id: String, version: String, sha: String) -> Data { Data("cubi-plugin-v1\n\(id)\n\(version)\n\(sha)\n".utf8) }
func sha256Hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

func sign(id: String, version: String, zipPath: String, shaPath: String, key file: String, repo: String, tag: String) {
    guard tag == "v" + version else { fail("--tag 要是 v\(version)") }
    guard let zip = FileManager.default.contents(atPath: zipPath) else { fail("讀不到 \(zipPath)") }
    let sha = sha256Hex(zip)
    let listed = (try? String(contentsOfFile: shaPath, encoding: .utf8))?.split(whereSeparator: \.isWhitespace).first.map(String.init)
    guard listed == sha else { fail("\(zipPath) 跟 \(shaPath) 對不上，不簽") }
    let commit = run(["/usr/bin/git", "-C", repo, "rev-parse", "--verify", "\(tag)^{commit}"])
    guard commit.status == 0 else { fail("\(repo) 裡沒有 \(tag)") }
    say("tag \(tag) 指到 \(String(decoding: commit.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))：確認是你剛推上去的那個")

    let (top, prefix, built) = layout(id)
    let entries = String(decoding: run(["/usr/bin/unzip", "-Z1", zipPath]).out, as: UTF8.self).split(separator: "\n").map(String.init)
    var different: [String] = [], unmatched: [String] = []
    for entry in entries where !entry.hasSuffix("/") {
        guard entry.hasPrefix(top), entry.rangeOfCharacter(from: CharacterSet(charactersIn: "*?[]\\")) == nil else { different.append(entry); continue }
        let rest = String(entry.dropFirst(top.count))
        let inZip = run(["/usr/bin/unzip", "-p", zipPath, entry])
        let inRepo = run(["/usr/bin/git", "-C", repo, "show", "\(tag):\(prefix)\(rest)"])
        if inRepo.status != 0 {
            if built.contains(rest) { unmatched.append(entry) } else { different.append(entry) }
        } else if inZip.status != 0 || inZip.out != inRepo.out {
            different.append(entry)
        }
    }
    guard different.isEmpty else { fail("跟 repo 的 \(tag) 不同（或 repo 裡沒有），不簽：\n  " + different.joined(separator: "\n  ")) }
    // unzip read the file from disk again: it must still be the bytes whose SHA-256 gets signed.
    guard FileManager.default.contents(atPath: zipPath).map(sha256Hex) == sha else { fail("\(zipPath) 在比對時被換掉了，不簽") }
    let files = entries.filter { !$0.hasSuffix("/") }.count
    say("逐檔比對過 \(files - unmatched.count) 個；沒有比對（建置產生的）：\(unmatched.isEmpty ? "無" : unmatched.joined(separator: "、"))")

    let key = openKey(id: id, file: file)
    say("這把鑰匙的公鑰：\(key.publicKey.rawRepresentation.base64EncodedString())（要跟 Cubi 目錄裡的一樣）")
    let message = statement(id: id, version: version, sha: sha)
    guard let signature = try? key.signature(for: message), key.publicKey.isValidSignature(signature, for: message) else { fail("簽章失敗") }
    say("\(id) \(version) \(sha)")
    print(signature.base64EncodedString())
}

func verify(id: String, version: String, zipPath: String, sigPath: String, publicKey: String) {
    guard let zip = FileManager.default.contents(atPath: zipPath),
          let sigText = try? String(contentsOfFile: sigPath, encoding: .utf8),
          let signature = Data(base64Encoded: sigText.hasSuffix("\n") ? String(sigText.dropLast()) : sigText), signature.count == 64,
          let raw = Data(base64Encoded: publicKey), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { fail("讀不懂 zip、簽章或公鑰") }
    guard key.isValidSignature(signature, for: statement(id: id, version: version, sha: sha256Hex(zip))) else { fail("簽章不符") }
    print("OK \(id) \(version) \(sha256Hex(zip))")
}

let a = CommandLine.arguments
func option(_ name: String) -> String {
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { fail("少了 \(name)") }
    return a[i + 1]
}
switch a.count > 1 ? a[1] : "" {
case "generate" where a.count == 4: generate(id: checkID(a[2]), file: a[3])
case "sign" where a.count == 12:
    sign(id: checkID(a[2]), version: checkVersion(a[3]), zipPath: a[4], shaPath: a[5], key: option("--key"), repo: option("--repo"), tag: option("--tag"))
case "verify" where a.count == 7: verify(id: checkID(a[2]), version: checkVersion(a[3]), zipPath: a[4], sigPath: a[5], publicKey: a[6])
default: fail("用法見 scripts/plugin-key.swift 開頭")
}
