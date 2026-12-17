import AppKit

/// What stops while the screen cannot be seen (ScreenLockWatcher.stopping): the island's clock, the
/// desktop cat's motions. `changedWhileSuspended` is set by the watcher: something that happens while
/// stopped (a session event) has the real state read again, for every one of them.
@MainActor
protocol Suspending: AnyObject {
    func suspend()
    func resume()
    var changedWhileSuspended: () -> Void { get set }
}

extension BotClock: Suspending {}

/// Whether the screen can be seen: locked (screenIsLocked / screenIsUnlocked, distributed) or asleep
/// (screensDidSleep / screensDidWake) hides it. `onChange(true)` when it becomes hidden, `onChange(false)`
/// when neither holds any more. It starts from the real state (Cubi may start while locked), and
/// `recheck` reads that again for a notification that never came: distributed ones are not
/// guaranteed, and sleep and lock interleave many ways.
@MainActor
final class ScreenLockWatcher {
    struct Seen: Equatable {
        var locked: Bool
        var asleep: Bool
    }

    private(set) var seen: Seen
    var hidden: Bool { seen.locked || seen.asleep }
    private let current: () -> Seen
    private let onChange: (Bool) -> Void
    private var observers: [NSObjectProtocol] = []

    /// The centres and the state reader are the system's in the app; a test passes its own, so it
    /// never posts the real screenIsLocked (Cubi running on the same Mac would get it).
    init(workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
         distributed: NotificationCenter = DistributedNotificationCenter.default(),
         current: @escaping () -> Seen = ScreenLockWatcher.systemState,
         onChange: @escaping (Bool) -> Void) {
        self.current = current
        self.onChange = onChange
        seen = current()
        observe(workspace, NSWorkspace.screensDidSleepNotification, "screen-sleep") { $0.asleep = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification, "screen-wake") { $0.asleep = false }
        observe(distributed, .init("com.apple.screenIsLocked"), "locked") { $0.locked = true }
        observe(distributed, .init("com.apple.screenIsUnlocked"), "unlocked") { $0.locked = false }
    }

    /// `stopped` (the island's clock, and whatever else) stopped while the screen is hidden: from the
    /// state at the start, on every change; a change while stopped in any of them rechecks the real
    /// state, and that starts them all again (AppDelegate). One watcher for all: the cat has no events
    /// of its own, so a missed unlock is found through the island's.
    static func stopping(_ stopped: any Suspending...,
                         workspace: NotificationCenter = NSWorkspace.shared.notificationCenter,
                         distributed: NotificationCenter = DistributedNotificationCenter.default(),
                         current: @escaping () -> Seen = ScreenLockWatcher.systemState) -> ScreenLockWatcher {
        let watcher = ScreenLockWatcher(workspace: workspace, distributed: distributed, current: current) { hidden in
            for each in stopped { hidden ? each.suspend() : each.resume() }
        }
        if watcher.hidden {
            log(hidden: true, "launch-hidden")
            for each in stopped { each.suspend() }
        }
        for each in stopped { each.changedWhileSuspended = { [weak watcher] in watcher?.recheck() } }
        return watcher
    }

    /// Reads the real state again; when it differs from what the notifications said, it wins.
    func recheck() {
        let real = current()
        guard real != seen else { return }
        let was = hidden
        seen = real
        guard hidden != was else { return }
        Self.log(hidden: hidden, "recheck: a lock or sleep notification went missing")
        onChange(hidden)
    }

    /// One line each time the island's clock stops or starts, with why: cubi.log can be read against the
    /// times the screen was locked, slept or woke.
    static func log(hidden: Bool, _ reason: String) {
        CubiLog.write("screen: island clock \(hidden ? "stopped" : "resumed") (\(reason))")
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ reason: String,
                         _ change: @escaping @Sendable (inout Seen) -> Void) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update(reason, change) }
        })
    }

    private func update(_ reason: String, _ change: (inout Seen) -> Void) {
        let was = hidden
        change(&seen)
        guard hidden != was else { return }
        Self.log(hidden: hidden, reason)
        onChange(hidden)
    }

    nonisolated static func systemState() -> Seen {
        Seen(locked: (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false,
             asleep: CGDisplayIsAsleep(CGMainDisplayID()) != 0)
    }
}
