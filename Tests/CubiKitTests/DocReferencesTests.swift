import Testing
import Foundation

// The plugin docs point into the code by file and symbol (`PluginInstall.swift#confirm`), never by
// line number: a line number drifts with every edit above it and nothing notices. Every reference
// must name one file that exists and a symbol declared in it; a line number is refused outright.
// Inputs: the docs and the Swift files themselves.

private let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
/// Every doc under docs/plugins that could point into the code: Markdown, the schema, bridge.d.ts.
private func scanned() -> [String] {
    let base = repo.appendingPathComponent("docs/plugins")
    var found: [String] = []
    let walk = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)
    while let url = walk?.nextObject() as? URL {
        if ["md", "json", "ts"].contains(url.pathExtension) { found.append("docs/plugins/" + url.path.dropFirst(base.path.count + 1)) }
    }
    return found.sorted()
}

/// Swift files a doc may point at, by path from the repo: Sources, Tests, scripts and Package.swift.
private func swiftFiles() -> [String] {
    var found = ["Package.swift"]
    for top in ["Sources", "Tests", "scripts"] {
        let base = repo.appendingPathComponent(top)
        let walk = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)
        while let url = walk?.nextObject() as? URL {
            if url.pathExtension == "swift" { found.append(top + "/" + url.path.dropFirst(base.path.count + 1)) }
        }
    }
    return found
}

/// Whether `name` is declared in `code`, as a whole word: after a declaration keyword (modifiers
/// before it do not matter), as `init`, or as a later name in a `case a, b` list.
private func declares(_ code: String, _ name: String) throws -> Bool {
    if name == "init" { return code.contains(#/\binit\s*[(<?!]/#.wordBoundaryKind(.simple)) }
    let word = NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z0-9_])"
    if code.contains(try Regex(#"\b(func|var|let|case|struct|class|enum|protocol|typealias|actor)\s+"# + word).wordBoundaryKind(.simple)) { return true }
    return code.contains(try Regex(#"(?m)^[ \t]*(?:indirect[ \t]+)?case[ \t]+[A-Za-z_][^\n]*,[ \t]*"# + word))
}

/// `\b` here is ASCII word characters only: Unicode's word boundaries keep `PluginInstall.Failure` one word.
private func wholeWord(_ code: String, _ name: String) throws -> Bool {
    code.contains(try Regex(#"\b"# + NSRegularExpression.escapedPattern(for: name) + #"\b"#).wordBoundaryKind(.simple))
}

/// Every problem in one doc, as `doc:line: what`. Also how many references it checked.
private func problems(in doc: String, files: [String]) throws -> (problems: [String], checked: Int) {
    /// `File.swift`, `Sources/…/File.swift` or either with `#Symbol`, `#Type.member` or, for top-level
    /// code with no declaration to name (main.swift), `#--flag`: the flag as a string literal there.
    let reference = #/^((?:[A-Za-z0-9_+.-]+\/)*[A-Za-z0-9_+]+\.swift)(?:#([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*|--[a-z0-9][a-z0-9-]*))?$/#
    /// A line number after a file name, anywhere in the text (not `github.com:443`: only these extensions).
    let lineNumber = #/\.(swift|py|js|ts|sh|json|html|md):\d+/#
    /// A bare continuation in backticks: `:41` or `:41-47`.
    let bareLine = #/^:\d+(-\d+)?$/#
    let backticked = #/`([^`]+)`/#
    /// A Swift file and symbol written outside backticks, which nothing above would look at.
    let unquoted = #/[A-Za-z0-9_+]+\.swift#/#
    let text = try String(contentsOf: repo.appendingPathComponent(doc), encoding: .utf8)
    var problems: [String] = [], checked = 0
    for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        let at = "\(doc):\(index + 1)"
        for match in line.matches(of: lineNumber) { problems.append("\(at): 行號引用 \(line[match.range])") }
        for match in line.replacing(backticked, with: "``").matches(of: unquoted) {
            problems.append("\(at): 引用沒有放在反引號裡 \(match.output)")
        }
        for span in line.matches(of: backticked) {
            let inner = String(span.output.1)
            if inner.contains(bareLine) { problems.append("\(at): 只寫行號的接續引用 `\(inner)`"); continue }
            guard let ref = inner.wholeMatch(of: reference) else {
                // Anything else naming a Swift file is a reference written wrong, never skipped unseen.
                if inner.contains(".swift"), !inner.contains(lineNumber) { problems.append("\(at): 引用格式不對 `\(inner)`") }
                continue
            }
            checked += 1
            let path = String(ref.output.1)
            let matching = path.contains("/") ? files.filter { $0 == path } : files.filter { $0.split(separator: "/").last.map(String.init) == path }
            guard matching.count == 1 else {
                problems.append("\(at): `\(inner)`：\(matching.isEmpty ? "找不到這個檔" : "檔名不只一個（\(matching.joined(separator: "、"))），要寫完整路徑")")
                continue
            }
            guard let symbol = ref.output.2.map(String.init) else { continue }
            let code = try String(contentsOf: repo.appendingPathComponent(matching[0]), encoding: .utf8)
            if symbol.hasPrefix("--") {
                if !code.contains("\"\(symbol)\"") { problems.append("\(at): `\(inner)`：\(matching[0]) 裡沒有 \"\(symbol)\"") }
                continue
            }
            let parts = symbol.split(separator: ".").map(String.init)
            if let missing = try parts.dropLast().first(where: { try !wholeWord(code, $0) }) {
                problems.append("\(at): `\(inner)`：\(matching[0]) 裡沒有 \(missing)")
            } else if let last = parts.last, try !declares(code, last) {
                problems.append("\(at): `\(inner)`：\(matching[0]) 裡沒有宣告 \(last)")
            }
        }
    }
    return (problems, checked)
}

@Test func theDocsPointIntoTheCodeByFileAndSymbolNeverByLine() throws {
    let files = swiftFiles()
    #expect(files.count > 50)
    let docs = scanned()
    #expect(docs.contains("docs/plugins/reference.md") && docs.contains("docs/plugins/install.md"))
    for doc in docs {
        let (found, checked) = try problems(in: doc, files: files)
        if doc.hasSuffix("/reference.md") || doc.hasSuffix("/install.md") {
            #expect(checked > 0, "\(doc) 裡沒有任何引用：掃描範圍或格式寫錯了")
        }
        for problem in found { Issue.record(Comment(rawValue: problem)) }
    }
}
