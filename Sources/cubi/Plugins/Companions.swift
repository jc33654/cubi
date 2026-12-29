import AppKit
import CubiKit

/// The services' companions (Cubi Cat on the desktop, a service's `companion`): one per plugin that
/// asked, where the user left it (CompanionPlace), above ordinary windows but not in full-screen
/// Spaces, never taking focus. What the present's routing hands them comes through CompanionStage.
/// It lives as long as the app and stands for every cat on the screen watcher (ScreenLockWatcher.stopping
/// keeps it from launch): a cat called up while the screen cannot be seen starts held, and a cat put
/// away is gone from it, never woken by an unlock.
@MainActor
final class Companions: CompanionStage, Suspending {
    /// Where each plugin's companion was left: the origin of the square it stands in.
    static let anchorsKey = "companionAnchors"

    var open: (String) -> Void = { _ in }
    var onGone: (String) -> Void = { _ in }
    /// The watcher's: a change while held has the screen's real state read again.
    var changedWhileSuspended: () -> Void = {}

    private(set) var pets: [String: Pet] = [:]
    /// The screen cannot be seen: every cat is held, and a new one starts held.
    private(set) var suspended = false
    private var paces: [String: Paced] = [:]
    private var observers: [NSObjectProtocol] = []
    /// Where they were left: Cubi's settings, or a test's own (a fixed name, never the real ones).
    private let defaults: UserDefaults?
    private var anchors: [String: String]
    /// false: the cats are made and moved but their windows never ordered in (a test).
    private let showsWindows: Bool
    /// Reduce Motion, asked when a cat is made and when the system says it changed: the system's, or a
    /// test's own (its cats then move or stand whatever the machine it runs on is set to).
    private let reduceMotion: () -> Bool

    private struct Paced {
        var pace = CompanionPace()
        var latest: (name: String, show: Bool, color: Int?)?
        var waiting: Task<Void, Never>?
    }

    /// `defaults` nil: where they were left is kept only while this runs (a probe).
    init(defaults: UserDefaults? = .standard, showsWindows: Bool = true,
         reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        self.defaults = defaults
        self.showsWindows = showsWindows
        self.reduceMotion = reduceMotion
        anchors = defaults?.dictionary(forKey: Self.anchorsKey) as? [String: String] ?? [:]
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                                           object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let reduce = self.reduceMotion()
                self.pets.values.forEach { $0.setReduceMotion(reduce) }
            }
        })
    }

    // MARK: - The screen (Suspending)

    func suspend() {
        suspended = true
        pets.values.forEach { $0.suspend() }
    }

    func resume() {
        suspended = false
        pets.values.forEach { $0.resume() }
    }

    // MARK: - What the services ask

    /// A service's `companion` line, at most once a second per plugin (CompanionPace).
    func ask(_ id: String, name: String, show: Bool, color: Int?) {
        var paced = paces[id] ?? Paced()
        paced.latest = (name, show, color)
        if let wait = paced.pace.ask(at: .now) {
            paced.waiting = paced.waiting ?? Task { @MainActor [weak self] in
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled, let self, var later = self.paces[id], let latest = later.latest else { return }
                later.pace.applied(at: .now)
                later.waiting = nil
                self.paces[id] = later
                self.apply(id, latest)
            }
        } else {
            apply(id, (name, show, color))
        }
        paces[id] = paced
    }

    private func apply(_ id: String, _ asked: (name: String, show: Bool, color: Int?)) {
        guard asked.show else { return hide(id) }
        let color = SessionPalette.colors[asked.color.flatMap { SessionPalette.colors.indices.contains($0) ? $0 : nil } ?? 7]
        if let pet = pets[id] {
            pet.recolor(color)
            return
        }
        let saved = anchors[id].map(NSPointFromString)
        let pet = Pet(id: id, name: asked.name, color: color, reduceMotion: reduceMotion())
        pet.place(saved: saved, taken: pets.values.map(\.rect))
        pet.onMoved = { [weak self] in self?.remember(id, $0) }
        pet.onDoubleClick = { [weak self] in self?.open(id) }
        pets[id] = pet
        // Held first when the screen cannot be seen now, then started: it watches and moves only once it can be seen.
        if suspended { pet.suspend() }
        pet.show(window: showsWindows)
        // Kept in its new place if it had to move (its display gone): it does not jump back later.
        if let saved, saved != pet.origin { remember(id, pet.origin) }
    }

    /// Gone at once: its service ended or hid it.
    func hide(_ id: String) {
        paces[id]?.waiting?.cancel()
        paces[id] = nil
        guard let pet = pets.removeValue(forKey: id) else { return }
        pet.close()
        onGone(id)
    }

    // MARK: - Presents

    func isOnScreen(_ id: String) -> Bool {
        guard let panel = pets[id]?.panel else { return false }
        return panel.isVisible && panel.isOnActiveSpace
    }

    func react(_ id: String, to request: ServiceProtocol.Present, bubble: Bool, confirm: (() -> Void)?) {
        pets[id]?.react(to: request, bubble: bubble, confirm: confirm)
    }

    func wait(_ id: String, for request: ServiceProtocol.Present, confirm: @escaping () -> Void) {
        pets[id]?.showBubble(request, confirm: confirm)
    }

    func clearBubble(_ id: String) { pets[id]?.clearBubble() }

    // MARK: - Places

    func prune(keeping installed: Set<String>) {
        let kept = anchors.filter { installed.contains($0.key) }
        guard kept.count != anchors.count else { return }
        anchors = kept
        defaults?.set(anchors, forKey: Self.anchorsKey)
    }

    private func remember(_ id: String, _ origin: CGPoint) {
        anchors[id] = NSStringFromPoint(origin)
        defaults?.set(anchors, forKey: Self.anchorsKey)
    }

    /// A display came or went: each companion kept whole on a screen, its display gone the main
    /// screen's corner clear of the others, and that place kept.
    private func screensChanged() {
        for (id, pet) in pets.sorted(by: { $0.key < $1.key }) {
            let before = pet.origin
            pet.place(saved: before, taken: pets.filter { $0.key != id }.map(\.value.rect))
            if pet.origin != before { remember(id, pet.origin) }
        }
    }
}
