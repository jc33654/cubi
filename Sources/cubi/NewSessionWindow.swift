import AppKit
import SwiftUI
import CubiKit

/// The "open a new session" dialog: project directory, optional first message, what to continue
/// (nothing, the session it was opened from, or the project's last conversation), terminal. One
/// window, recreated each time so the prefill is fresh.
@MainActor
final class NewSessionWindow {
    /// The session the dialog was opened from: it can be continued, in its own project.
    struct From {
        let id: String
        let name: String
        let directory: String
        /// The role it was opened in (`client.roleID`).
        var roleID: String? = nil
    }

    private var window: NSWindow?
    private let recent: RecentProjects

    init(recent: RecentProjects) {
        self.recent = recent
    }

    func show(directory: String? = nil, terminal: TerminalKind? = nil, from: From? = nil) {
        window?.close()
        let recentPaths = recent.paths
        let roles = Self.loadRoles()
        let view = NewSessionView(recent: recentPaths, directory: directory ?? recentPaths.first ?? "", terminal: terminal, from: from,
                                  continuing: .none, roles: roles.cards, rolesUnreadable: roles.unreadable,
                                  onStart: { [weak self] request in
                                      self?.recent.note(request.directory)
                                      self?.window?.close()
                                      Task { if let error = await SessionLauncher.launch(request) { SessionLauncher.alert(error) } }
                                  },
                                  onCancel: { [weak self] in self?.window?.close() })
        let w = Self.window(for: view)
        w.title = "開新 session"
        w.isReleasedWhenClosed = false
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// As wide as this; as tall as what is in it (a row more, the window grows with it).
    static let width: CGFloat = 520

    /// Settings → 角色's roles, read each time the dialog opens. Not readable: none, and the row says so
    /// (a session can still be opened, without a role).
    private static func loadRoles() -> (cards: [RoleCard], unreadable: Bool) {
        do {
            return (try RoleStore(directory: RolesModel.directory).load(), false)
        } catch {
            CubiLog.write("new session: roles not readable (\(error))")
            return ([], true)
        }
    }

    /// The window for `view`, the dialog's and the picture's alike.
    static func window(for view: NewSessionView) -> NSWindow {
        let hosting = NSHostingView(rootView: view.frame(width: width))
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: hosting.fittingSize), styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.contentView = hosting
        return w
    }

    /// `--render-new-session`: the dialog as it opens, off screen and never in front. Made-up folders
    /// under $HOME (no RecentProjects, no defaults read); the terminal's 自動 is this Mac's. `refused`:
    /// / chosen and 開始 pressed, DirectoryGuard's own words under it (/ is always there and always turned down).
    enum Sample { case filled, empty, refused }

    /// `--roles`: none at all; two made-up ones (never the user's), 不帶角色 chosen; one chosen; opened
    /// from a session that was opened in one, continuing it; or the project's last conversation continued.
    /// `none-continuing`, `none-last`: those two continued with no roles at all. `unreadable`: the role
    /// file would not load (unread, malformed or from a newer Cubi), so no roles and where to look.
    enum RoleSample: String {
        case none, unselected, selected, continuing, last, unreadable
        case noneContinuing = "none-continuing", noneLast = "none-last"

        /// `--roles <value>` in `arguments` (`firstIndex`: not the first argument); none when absent.
        /// nil, and the reason on stderr, for a value it does not know.
        init?(arguments: [String]) {
            guard let i = arguments.firstIndex(of: "--roles") else { self = .none; return }
            guard i + 1 < arguments.count, let sample = RoleSample(rawValue: arguments[i + 1]) else {
                FileHandle.standardError.write(Data("cubi: --roles takes none, unselected, selected, continuing, last, none-continuing, none-last or unreadable\n".utf8))
                return nil
            }
            self = sample
        }
    }

    static let sampleRoles = [
        RoleCard(id: "reviewer", name: "審查員", summary: "挑錯、不改碼", duties: "Review only.", model: .opus),
        RoleCard(id: "writer", name: "文件", duties: "Write docs.", model: .inherit),
    ]

    static func render(sample: Sample, dark: Bool, to url: URL) -> Bool {
        guard let roleSample = RoleSample(arguments: CommandLine.arguments) else { return false }
        let home = CubiPaths.home
        let recent = sample == .empty ? [] : ["Projects/alpha", "Projects/beta"].map { home.appendingPathComponent($0).path }
        let blocked = "/"
        let roles = [.none, .noneContinuing, .noneLast, .unreadable].contains(roleSample) ? [] : sampleRoles
        let continuingSession = roleSample == .continuing || roleSample == .noneContinuing
        let from = continuingSession ? recent.first.map { From(id: "s-1", name: "alpha", directory: $0, roleID: "reviewer") } : nil
        let view = NewSessionView(recent: recent, directory: sample == .refused ? blocked : recent.first ?? "", terminal: nil, from: from,
                                  continuing: roleSample == .last || roleSample == .noneLast ? .last : from.map { .session($0.id) } ?? .none,
                                  roles: roles, rolesUnreadable: roleSample == .unreadable,
                                  role: roleSample == .selected ? "reviewer" : nil,
                                  refused: sample == .refused ? DirectoryGuard.refusal(blocked)?.message : nil,
                                  onStart: { _ in }, onCancel: {})
        let w = window(for: view)
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        guard let hosting = w.contentView else { return false }
        w.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        w.orderBack(nil)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return false }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        do {
            try png.write(to: url)
            print("wrote \(url.path) (\(rep.pixelsWide)×\(rep.pixelsHigh))")
            return true
        } catch {
            FileHandle.standardError.write(Data("cubi: cannot write \(url.path): \(error)\n".utf8))
            return false
        }
    }
}

struct NewSessionView: View {
    let recent: [String]
    @State var directory: String
    @State var prompt = ""
    /// nil = automatic.
    @State var terminal: TerminalKind?
    let from: NewSessionWindow.From?
    @State var continuing: SessionLaunch.Resume
    let roles: [RoleCard]
    /// Settings → 角色's file could not be read: no roles, and 角色 says so.
    let rolesUnreadable: Bool
    /// nil = 不帶角色. Never remembered: each dialog starts without one.
    @State var role: String? = nil
    /// Why the folder cannot be used; shown under it, and 開始 waits. Given only for a picture.
    @State var refused: String? = nil
    let onStart: (LaunchRequest) -> Void
    let onCancel: () -> Void

    private var choices: [String] {
        directory.isEmpty || recent.contains(directory) ? recent : [directory] + recent
    }

    /// What the fields decide (NewSessionForm), asked afresh from them each time.
    private var form: NewSessionForm {
        NewSessionForm(directory: directory, prompt: prompt, continuing: continuing, terminal: terminal,
                       from: from.map { (id: $0.id, directory: $0.directory) }, fromRoleID: from?.roleID, roles: roles, role: role,
                       rolesUnreadable: rolesUnreadable)
    }

    // The settings window's look (DashboardStyle): grey ground, a card per part.
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DashCard(title: "專案", icon: "folder") {
                HStack {
                    Picker("專案", selection: $directory) {
                        if choices.isEmpty { Text("（按「瀏覽…」選一個目錄）").tag("") }
                        ForEach(choices, id: \.self) { Text(PathFormat.abbreviatingHome($0, home: CubiPaths.home.path)).tag($0) }
                    }
                    .labelsHidden()
                    Button("瀏覽…") { browse() }
                }
                if let refused {
                    Text(refused).font(.callout).foregroundStyle(Dash.danger).fixedSize(horizontal: false, vertical: true)
                }
            }
            DashCard(title: "第一句話", icon: "text.bubble", help: "選填。開好之後馬上送出這一句。") {
                TextEditor(text: $prompt)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(height: 80)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Dash.background))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Dash.border))
            }
            DashCard(title: "開啟方式", icon: "terminal") {
                roleRow
                SettingRow(title: "接續") {
                    Picker("接續", selection: $continuing) {
                        ForEach(form.resumeChoices, id: \.self) { Text(resumeTitle($0)).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                SettingRow(title: "終端") {
                    Picker("終端", selection: $terminal) {
                        Text("自動（\(TerminalKind.automatic.displayName)）").tag(TerminalKind?.none)
                        ForEach(TerminalKind.allCases, id: \.self) { Text($0.displayName).tag(Optional($0)) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
            HStack {
                Text("⌘↩ 開始").font(.caption).foregroundStyle(.tertiary)
                Spacer()
                Button("取消", action: onCancel).keyboardShortcut(.cancelAction)
                Button("開始") { start() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(!form.canStart)
            }
        }
        .padding(20)
        .background(Dash.background)
        .onChange(of: directory) {
            refused = nil
            continuing = form.continuingAfterDirectoryChange
        }
        .onChange(of: continuing) { role = nil }
    }

    /// 角色: a menu of the roles, locked while a conversation is continued (it keeps its own); with no
    /// roles, where to add one. Each menu is as wide as what it shows, all ending on the same right edge,
    /// the line under 角色 too (decided 12-16: not one width for all three).
    @ViewBuilder private var roleRow: some View {
        switch form.roleRow {
        case .noRoles:
            SettingRow(title: "角色") { Text("還沒有角色，到 設定 › 角色 新增").foregroundStyle(.secondary) }
        case .unreadable:
            SettingRow(title: "角色") { Text("角色檔讀不出來，到 設定 › 角色 看").foregroundStyle(.secondary) }
        case .menu(let locked, let note):
            SettingRow(title: "角色") {
                Picker("角色", selection: locked ? .constant(form.launchRole?.id) : $role) {
                    Text("不帶角色").tag(String?.none)
                    ForEach(roles) { Text($0.name).tag(Optional($0.id)) }
                }
                .labelsHidden().fixedSize()
                .disabled(locked)
            }
            if let note {
                Text(note).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func resumeTitle(_ resume: SessionLaunch.Resume) -> String {
        switch resume {
        case .none: "新對話"
        case .session: "接續這個 session（\(from?.name ?? "")）"
        case .last: "接續這個專案上次的對話（claude --continue）"
        }
    }

    private func start() {
        switch form.submit(guard: { DirectoryGuard.refusal($0) }, automatic: .automatic) {
        case .failure(let refusal): refused = refusal.message
        case .success(let request): onStart(request)
        }
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "選這個目錄"
        if !directory.isEmpty { panel.directoryURL = URL(fileURLWithPath: directory) }
        if panel.runModal() == .OK, let url = panel.url { directory = url.path }
    }
}
