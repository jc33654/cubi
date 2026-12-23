import SwiftUI
import CubiKit

/// What one catalog row shows: text only, so the live page and the `--catalog-sample` picture draw the same
/// thing and the sample cannot reach an install (it has no model, no entry, no id to install).
struct CatalogRowDisplay: Equatable {
    struct Confirm: Equatable {
        var title: String
        var lines: [String]
        var consequence: String
        var yes: String
    }
    var name: String
    var status: String
    var button: String?
    var buttonEnabled = true
    var failure: String?
    var success: String?
    var confirm: Confirm?
}

/// The block's first line: when Cubi goes to GitHub, and when it last did.
enum CatalogHeader {
    static let notice = "Cubi 不會自己查新版本。按「檢查更新」才會連到 api.github.com 查；按了安裝或更新，才會從 github.com 下載（GitHub 會轉到 release-assets.githubusercontent.com）。"
    static let check = "檢查更新"

    static func lastChecked(_ date: Date, timeZone: TimeZone = .current) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = timeZone
        format.dateFormat = "M/d HH:mm"
        return "上次檢查：" + format.string(from: date)
    }
}

/// Where the 從 Cubi 安裝 block gets its rows: the app's model, an offline one (`--render-settings`), or the sample.
enum PluginCatalogSource {
    case model(PluginCatalogModel)
    case sample
}

private struct PluginCatalogSourceKey: EnvironmentKey {
    static let defaultValue: PluginCatalogSource? = nil
}

extension EnvironmentValues {
    var pluginCatalog: PluginCatalogSource? {
        get { self[PluginCatalogSourceKey.self] }
        set { self[PluginCatalogSourceKey.self] = newValue }
    }
}

extension CatalogRowDisplay {
    /// The row for a catalog plugin, from what is installed, the latest release, and where an install stands.
    static func make(name: String, installed: PluginInstall.Installed?, latest: PluginCatalogModel.Latest?,
                     phase: PluginCatalogModel.Phase?, message: PluginCatalogModel.Message?, repo: String) -> CatalogRowDisplay {
        var row = CatalogRowDisplay(name: name, status: "")
        switch message {
        case .failure(let text): row.failure = text
        case .success(let text): row.success = text
        case nil: break
        }
        switch phase ?? .idle {
        case .downloading(let v):
            row.status = "正在下載並驗證 v\(v)…"
            (row.button, row.buttonEnabled) = (idleStatus(installed ?? .notInstalled, v).button, false)
            return row
        case .installing(let v):
            row.status = "正在安裝 v\(v)…"
            (row.button, row.buttonEnabled) = (idleStatus(installed ?? .notInstalled, v).button, false)
            return row
        case .confirming(let v, let tool):
            row.status = idleStatus(installed ?? .notInstalled, v).status
            row.confirm = confirm(name: name, installed: installed ?? .notInstalled, v, tool)
            return row
        case .idle: break
        }
        switch latest ?? .notChecked {
        case .notChecked: row.status = notCheckedStatus(installed ?? .notInstalled)
        case .checking: row.status = "正在查最新版本…"
        case .failed:
            row.status = "查不到最新版本"
            // The red line goes on from the status, not over it again.
            let why = PluginInstall.Failure.latestUnknown.text(repo: repo)
            row.failure = row.failure ?? (why.hasPrefix(row.status + "：") ? String(why.dropFirst(row.status.count + 1)) : why)
            row.button = "再查一次"
        case .found(let v):
            (row.status, row.button) = idleStatus(installed ?? .notInstalled, v)
        }
        return row
    }

    /// What is on this Mac, before GitHub has been asked.
    private static func notCheckedStatus(_ installed: PluginInstall.Installed) -> String {
        let notChecked = "還沒有查最新版本"
        switch installed {
        case .notInstalled: return "未安裝 · \(notChecked)"
        case .unknown: return "已安裝（版本不明：不是從 Cubi 裝的）· \(notChecked)"
        case .current(let h): return "已安裝 v\(h) · \(notChecked)"
        case .changed(let h): return "已安裝 v\(h)，檔案在安裝後被改過 · \(notChecked)"
        }
    }

    private static func idleStatus(_ installed: PluginInstall.Installed, _ v: PluginVersion) -> (status: String, button: String?) {
        let noDowngrade = "GitHub 上的最新版是 v\(v)，Cubi 不降版"
        switch installed {
        case .notInstalled: return ("未安裝 · 最新版 v\(v)", "安裝 v\(v)…")
        case .unknown: return ("已安裝（版本不明：不是從 Cubi 裝的）· 最新版 v\(v)", "用 v\(v) 取代…")
        case .current(let h) where h == v: return ("已安裝 v\(h)（最新）", nil)
        case .current(let h) where h < v: return ("已安裝 v\(h) · 有新版 v\(v)", "更新到 v\(v)…")
        case .current(let h): return ("已安裝 v\(h) · \(noDowngrade)", nil)
        case .changed(let h) where h == v: return ("已安裝 v\(h)，但檔案在安裝後被改過", "換回原樣…")
        case .changed(let h) where h < v: return ("已安裝 v\(h)，檔案在安裝後被改過 · 有新版 v\(v)", "更新到 v\(v)…")
        case .changed(let h): return ("已安裝 v\(h)，檔案在安裝後被改過 · \(noDowngrade)", nil)
        }
    }

    private static func confirm(name: String, installed: PluginInstall.Installed, _ v: PluginVersion, _ tool: ToolPlugin) -> Confirm {
        let lines = ["簽章已驗證：這個檔案是用 Cubi 認得的鑰匙簽的。", "它要的（套件自己在 manifest 宣告的內容）："]
            + shown(tool).map { "・" + $0 }
            + ["Cubi 不檢查套件會不會連網；上面列的是套件自己宣告的內容。"]
        let swap = "會先停掉它的背景服務，換好後照原本的開關。舊版移到垃圾桶。"
        switch installed {
        case .notInstalled:
            return Confirm(title: "安裝 \(name) v\(v)？", lines: lines, consequence: "裝好之後，套件與背景服務都是關的。", yes: "安裝")
        case .unknown:
            return Confirm(title: "Cubi 不知道目前裝的是哪一版，會換成驗證過的 v\(v)。如果目前裝的比較新，這等於降版。",
                           lines: lines, consequence: swap, yes: "取代")
        case .changed(let h) where h == v:
            return Confirm(title: "會把套件換回原樣（驗證過的 v\(v)），你改過的檔會移到垃圾桶。", lines: lines, consequence: swap, yes: "換回原樣")
        case .changed(let h):
            return Confirm(title: "把 \(name) 從 v\(h) 更新到驗證過的 v\(v)？", lines: lines,
                           consequence: swap + "你在安裝後改過的檔也會移到垃圾桶。", yes: "更新")
        case .current(let h):
            return Confirm(title: "把 \(name) 從 v\(h) 更新到驗證過的 v\(v)？", lines: lines, consequence: swap, yes: "更新")
        }
    }

    /// The declarations as shown, and nothing that could break or reverse a line (`visible`). Commands that
    /// run the same two words followed by nothing but their own name (and `$1`…`$9`), as sprint's 29 do, share
    /// one line when there are three or more; any other command keeps its whole line. Compared on the
    /// manifest's argv, never on the shown text, where a quoted word may hold spaces.
    static func shown(_ tool: ToolPlugin) -> [String] {
        func sharedStart(_ name: String, _ run: [String]) -> [String]? {
            guard run.count >= 3, run[2] == name, run.dropFirst(3).allSatisfy({ $0.wholeMatch(of: /\$[1-9]/) != nil }) else { return nil }
            return Array(run.prefix(2))
        }
        var members: [[String]: [String]] = [:]
        for (name, command) in tool.commands {
            if let start = sharedStart(name, command.run) { members[start, default: []].append(name) }
        }
        var out: [String] = []
        var merged: Set<[String]> = []
        for d in PluginInstall.declarations(tool) {
            guard d.keys == ["commands.*.run"], let name = commandName(d.text), let command = tool.commands[name],
                  let start = sharedStart(name, command.run), let group = members[start], group.count >= 3 else {
                out.append(d.text); continue
            }
            // The shown start is this line's text up to the name: the same quoting and `$plugin` as every other line.
            let tail = " " + command.run.dropFirst(2).joined(separator: " ")
            guard d.text.hasSuffix(tail) else { out.append(d.text); continue }
            if merged.insert(start).inserted {
                let shownStart = d.text[d.text.index(after: d.text.firstIndex(of: "：")!)...].dropLast(tail.count)
                let takesArgs = group.contains { tool.commands[$0]!.run.count > 3 }
                out.append("指令 \(group.count) 個，都是 \(shownStart) <指令名>\(takesArgs ? " [參數]" : "")：\(group.sorted().joined(separator: "、"))")
            }
        }
        return out.map(visible)
    }

    /// `指令 <name>：…` → name.
    private static func commandName(_ text: String) -> String? {
        guard text.hasPrefix("指令 "), let colon = text.firstIndex(of: "：") else { return nil }
        return String(text[text.index(text.startIndex, offsetBy: 3)..<colon])
    }

    /// Line breaks, tabs and other control or format characters (a right-to-left override, U+202E) written out.
    static func visible(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case _ where [.control, .format].contains(scalar.properties.generalCategory):
                out += "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

/// Settings → 插件 → 從 Cubi 安裝.
struct PluginCatalogSection: View {
    let source: PluginCatalogSource

    private var hasEntries: Bool {
        if case .model(let model) = source { return !model.entries.isEmpty }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Said only when it is so: with nothing in the catalog there is nothing to check.
            if hasEntries {
                HStack {
                    Text(CatalogHeader.notice).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    switch source {
                    case .sample:
                        Text(PluginCatalogSample.lastChecked).foregroundStyle(.secondary).fixedSize()
                    case .model(let model):
                        if let at = model.checkedAt { Text(CatalogHeader.lastChecked(at)).foregroundStyle(.secondary).fixedSize() }
                        Button(CatalogHeader.check) { Task { await model.refresh() } }.disabled(model.offline || model.isChecking)
                    }
                }
                .font(.system(size: 11))
            }
            switch source {
            case .sample:
                ForEach(Array(PluginCatalogSample.rows.enumerated()), id: \.offset) { CatalogRow(row: $0.element, act: {}, answer: { _ in }) }
            case .model(let model):
                if model.entries.isEmpty {
                    Text("目前沒有可以從 Cubi 安裝或更新的套件。").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                ForEach(model.entries, id: \.id) { entry in
                    let row = CatalogRowDisplay.make(name: entry.name, installed: model.installed[entry.id], latest: model.latest[entry.id],
                                                     phase: model.phase[entry.id], message: model.message[entry.id], repo: entry.repo)
                    CatalogRow(row: row,
                               act: { Task { model.latest[entry.id] == .failed ? await model.refresh() : await model.install(entry.id) } },
                               answer: { model.answer(entry.id, $0) })
                }
            }
        }
        .task { if case .model(let model) = source { model.appeared() } }
        .onDisappear { if case .model(let model) = source { model.disappeared() } }
    }
}

private struct CatalogRow: View {
    let row: CatalogRowDisplay
    let act: () -> Void
    let answer: (Bool) -> Void

    var body: some View {
        DashCard(title: row.name, icon: "shippingbox", help: row.status) {
            if let button = row.button, row.confirm == nil { Button(button, action: act).disabled(!row.buttonEnabled) }
        } content: {
            Text(row.status).font(.system(size: 12))
            if let failure = row.failure { Text(failure).font(.system(size: 11)).foregroundStyle(Dash.danger).fixedSize(horizontal: false, vertical: true) }
            if let success = row.success { Text(success).font(.system(size: 11)).foregroundStyle(Dash.good) }
            if let confirm = row.confirm {
                VStack(alignment: .leading, spacing: 4) {
                    Text(confirm.title).font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(confirm.lines.enumerated()), id: \.offset) {
                        Text($0.element).font(.system(size: 11)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(confirm.consequence).font(.system(size: 11)).foregroundStyle(.secondary)
                    HStack {
                        Button("取消") { answer(false) }
                        // No Return shortcut: installing takes a click, and two rows waiting would share one key.
                        Button(confirm.yes) { answer(true) }
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
            }
        }
    }
}
