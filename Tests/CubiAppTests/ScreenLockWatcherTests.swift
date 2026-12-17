import Testing
import Foundation
import AppKit
@testable import cubi
@testable import CubiKit

// The island's clock stops while the screen is locked or asleep: ScreenLockWatcher on notification
// centres of its own (never the real screenIsLocked: a Cubi running on this Mac would get it) and a
// state reader of its own, wired to a BotClock as AppDelegate wires it.

/// The cat on the watcher, as the app will put it there: something that lives as long as the app and
/// passes the screen's state on to the cat's motions (the companions, to come).
@MainActor
private final class CatOnWatcher: Suspending {
    let cat: CompanionLayers
    var changedWhileSuspended: () -> Void = {}
    init(_ cat: CompanionLayers) { self.cat = cat }
    func suspend() { cat.suspend() }
    func resume() { cat.resume() }
}

@MainActor
private final class Rig {
    let workspace = NotificationCenter(), distributed = NotificationCenter()
    var real: ScreenLockWatcher.Seen
    let clock = BotClock()
    let bot = BotRuntime(id: "s1", name: "a", color: RGB(r: 0.3, g: 0.5, b: 0.9))
    private(set) var watcher: ScreenLockWatcher!

    /// The desktop cat's motions, when it is wired too (`withCat`).
    let cat = CompanionLayers(color: RGB(r: 0.95, g: 0.77, b: 0.2), scale: 2)

    /// Wired as AppDelegate wires the island's clock (ScreenLockWatcher.stopping); `withCat`, the cat's
    /// motions on the same watcher.
    init(locked: Bool = false, withCat: Bool = false) {
        real = .init(locked: locked, asleep: false)
        let read = { [unowned self] in real }
        watcher = withCat
            ? ScreenLockWatcher.stopping(clock, CatOnWatcher(cat), workspace: workspace, distributed: distributed, current: read)
            : ScreenLockWatcher.stopping(clock, workspace: workspace, distributed: distributed, current: read)
        let clock = clock
        clock.bots = { [bot] in [bot] }
        bot.onChange = { clock.changed() }
    }

    var stopped: Bool { clock.interval == nil }
    /// The cat held by the screen: suspended, nothing waiting, nothing on its layers.
    var catStopped: Bool { cat.suspended && cat.upcoming.isEmpty && cat.layers.allSatisfy { ($0.animationKeys() ?? []).isEmpty } }
    /// The cat going: shown, not suspended, each motion waiting for its next start.
    var catGoing: Bool { cat.running && !cat.suspended && Set(cat.upcoming.keys) == Set(CompanionKeyframes.Motion.allCases) }
    func lock() { distributed.post(name: .init("com.apple.screenIsLocked"), object: nil) }
    func unlock() { distributed.post(name: .init("com.apple.screenIsUnlocked"), object: nil) }
    func sleep() { workspace.post(name: NSWorkspace.screensDidSleepNotification, object: nil) }
    func wake() { workspace.post(name: NSWorkspace.screensDidWakeNotification, object: nil) }
}

/// cubi.log's size now: the lines a test looks for come after it.
private func logSize() -> Int {
    ((try? FileManager.default.attributesOfItem(atPath: CubiLog.path))?[.size] as? NSNumber)?.intValue ?? 0
}

/// The island clock's lines written since `from` (CubiLog writes on its own queue: waits for `count`
/// of them, 2 s at most), from "screen:" on.
private func clockLines(since from: Int, count: Int) async throws -> [String] {
    var lines: [String] = []
    for _ in 0..<40 {
        let data = (try? Data(contentsOf: URL(fileURLWithPath: CubiLog.path))) ?? Data()
        lines = String(decoding: data.dropFirst(from), as: UTF8.self).split(separator: "\n")
            .compactMap { line in line.range(of: "screen: island clock").map { String(line[$0.lowerBound...]) } }
        if lines.count >= count { break }
        try await Task.sleep(for: .milliseconds(50))
    }
    return lines
}

@MainActor
@Suite(.serialized)
struct ScreenLockWatcherTests {
    @Test func lockedOrAsleepStopsTheClockAndBothGoneStartsIt() async throws {
        let from = logSize()
        let r = Rig()
        r.lock()
        #expect(r.stopped)
        r.unlock()
        #expect(r.clock.interval == BotFrames.active)
        r.sleep()
        #expect(r.stopped)
        r.wake()
        #expect(r.clock.interval == BotFrames.active)
        #expect(try await clockLines(since: from, count: 4) == ["screen: island clock stopped (locked)", "screen: island clock resumed (unlocked)",
                                                                "screen: island clock stopped (screen-sleep)", "screen: island clock resumed (screen-wake)"])
    }

    @Test func lockAndSleepInterleavedStayHiddenUntilBothAreGone() async throws {
        let from = logSize()
        let r = Rig()
        r.lock()
        r.sleep()
        r.unlock()
        #expect(r.stopped)
        r.wake()
        #expect(r.clock.interval == BotFrames.active)
        // One stop and one start: the second cause and the first lifted change nothing.
        #expect(try await clockLines(since: from, count: 2) == ["screen: island clock stopped (locked)", "screen: island clock resumed (screen-wake)"])
    }

    @Test func startedWhileLockedItStartsStopped() async throws {
        let from = logSize()
        let r = Rig(locked: true)
        #expect(r.watcher.hidden && r.stopped)
        r.unlock()
        #expect(r.clock.interval == BotFrames.active)
        #expect(try await clockLines(since: from, count: 2) == ["screen: island clock stopped (launch-hidden)", "screen: island clock resumed (unlocked)"])
    }

    @Test func aChangeWhileHiddenRechecksAndAMissedUnlockDoesNotFreezeIt() async throws {
        let from = logSize()
        let r = Rig()
        r.real = .init(locked: true, asleep: false)
        r.lock()
        #expect(r.stopped)
        // Still locked: a change rechecks and stays stopped.
        r.bot.setState(.working)
        #expect(r.stopped)
        // The unlock notification never comes; the next change finds it unlocked.
        r.real = .init(locked: false, asleep: false)
        r.bot.setState(.idle)
        #expect(r.clock.interval == BotFrames.active)
        #expect(try await clockLines(since: from, count: 2) == ["screen: island clock stopped (locked)",
                                                                "screen: island clock resumed (recheck: a lock or sleep notification went missing)"])
    }

    /// Two on one watcher (the island's clock and the cat): both stop and both start, and the log has
    /// one line each time, as with the clock alone.
    @Test func theCatStopsAndStartsWithTheIslandsClock() async throws {
        let from = logSize()
        let r = Rig(withCat: true)
        r.cat.start()
        r.lock()
        #expect(r.stopped && r.catStopped)
        r.unlock()
        #expect(r.clock.interval == BotFrames.active && r.catGoing)
        r.sleep()
        #expect(r.stopped && r.catStopped)
        r.wake()
        #expect(r.clock.interval == BotFrames.active && r.catGoing)
        #expect(try await clockLines(since: from, count: 4) == ["screen: island clock stopped (locked)", "screen: island clock resumed (unlocked)",
                                                                "screen: island clock stopped (screen-sleep)", "screen: island clock resumed (screen-wake)"])
        r.cat.stop()
    }

    /// Why one watcher for both (the reviewer's R1): the cat has no events of its own. The unlock
    /// notification never comes; a session event on the island rechecks, finds it unlocked, and the cat
    /// is woken with the clock.
    @Test func aMissedUnlockFoundThroughTheIslandWakesTheCatToo() {
        let r = Rig(withCat: true)
        r.cat.start()
        r.real = .init(locked: true, asleep: false)
        r.lock()
        #expect(r.stopped && r.catStopped)
        r.real = .init(locked: false, asleep: false)
        r.bot.setState(.working)
        #expect(r.clock.interval == BotFrames.active)
        #expect(r.catGoing)
        r.cat.stop()
    }

    /// Cubi started while locked: the cat is held from the start; shown meanwhile, it waits for the
    /// unlock, and only then moves.
    @Test func startedWhileLockedTheCatIsHeldUntilTheUnlock() {
        let r = Rig(locked: true, withCat: true)
        #expect(r.watcher.hidden && r.stopped && r.cat.suspended)
        r.cat.start()
        #expect(r.catStopped)
        r.unlock()
        #expect(r.clock.interval == BotFrames.active && r.catGoing)
        r.cat.stop()
    }

    /// A cat that is not shown stays still when the screen comes back.
    @Test func aCatNotShownStaysStillWhenTheScreenComesBack() {
        let r = Rig(withCat: true)
        r.lock()
        r.unlock()
        #expect(r.clock.interval == BotFrames.active)
        #expect(!r.cat.running && r.cat.upcoming.isEmpty)
    }

    @Test func whileStoppedNothingIsSteppedButChangesKeepAndTheFirstTickAfterIsTheLatest() {
        let r = Rig()
        r.clock.tick(Date())
        r.real = .init(locked: true, asleep: false)
        r.lock()
        let before = r.bot.model.time
        r.clock.tick(Date().addingTimeInterval(1))
        #expect(r.bot.model.time == before)
        r.bot.setState(.working)                                  // recorded while hidden
        #expect(r.bot.model.state == .working)
        let changedAt = r.bot.model.time
        r.real = .init(locked: false, asleep: false)
        r.unlock()
        r.clock.tick(Date().addingTimeInterval(2))
        #expect(r.bot.model.state == .working && r.bot.model.time > changedAt)
    }
}
