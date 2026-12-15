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
    }

    private var window: NSWindow?
    private let recent: RecentProjects

    init(recent: RecentProjects) {
        self.recent = recent
    }

    func show(directory: String? = nil, terminal: TerminalKind? = nil, from: From? = nil) {
        window?.close()
        let recentPaths = recent.paths
        let view = NewSessionView(recent: recentPaths, directory: directory ?? recentPaths.first ?? "", terminal: terminal, from: from,
                                  continuing: .none,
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

    static func render(sample: Sample, dark: Bool, to url: URL) -> Bool {
        let home = CubiPaths.home
        let recent = sample == .empty ? [] : ["Projects/alpha", "Projects/beta"].map { home.appendingPathComponent($0).path }
        let blocked = "/"
        let view = NewSessionView(recent: recent, directory: sample == .refused ? blocked : recent.first ?? "", terminal: nil, from: nil,
                                  continuing: .none, refused: sample == .refused ? DirectoryGuard.refusal(blocked)?.message : nil,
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
    /// Why the folder cannot be used; shown under it, and 開始 waits. Given only for a picture.
    @State var refused: String? = nil
    let onStart: (LaunchRequest) -> Void
    let onCancel: () -> Void

    private var choices: [String] {
        directory.isEmpty || recent.contains(directory) ? recent : [directory] + recent
    }

    /// The session it was opened from can only be continued in its own project (the same folder
    /// however it is written: a trailing slash from 瀏覽… is not another one).
    private var canContinueSession: Bool {
        from.map { ($0.directory as NSString).standardizingPath == (directory as NSString).standardizingPath } ?? false
    }

    // The settings window's look (DashboardStyle): grey ground, a card per part. A role row goes first
    // in 開啟方式 later; the window grows with it.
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
                SettingRow(title: "接續") {
                    Picker("接續", selection: $continuing) {
                        Text("新對話").tag(SessionLaunch.Resume.none)
                        if let from, canContinueSession {
                            Text("接續這個 session（\(from.name)）").tag(SessionLaunch.Resume.session(from.id))
                        }
                        Text("接續這個專案上次的對話（claude --continue）").tag(SessionLaunch.Resume.last)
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
                    .disabled(directory.isEmpty)
            }
        }
        .padding(20)
        .background(Dash.background)
        .onChange(of: directory) {
            refused = nil
            // Another project: that session is not there to continue.
            if case .session = continuing, !canContinueSession { continuing = .none }
        }
    }

    private func start() {
        if let refusal = DirectoryGuard.refusal(directory) {
            refused = refusal.message
            return
        }
        onStart(LaunchRequest(directory: directory, prompt: prompt, resume: continuing, terminal: terminal ?? .automatic))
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
