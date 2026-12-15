import Testing
import Foundation
import AppKit
@testable import cubi
@testable import CubiKit

// The island's clock stops while the screen is locked or asleep: ScreenLockWatcher on notification
// centres of its own (never the real screenIsLocked: a Cubi running on this Mac would get it) and a
// state reader of its own, wired to a BotClock as AppDelegate wires it.

@MainActor
private final class Rig {
    let workspace = NotificationCenter(), distributed = NotificationCenter()
    var real: ScreenLockWatcher.Seen
    let clock = BotClock()
    let bot = BotRuntime(id: "s1", name: "a", color: RGB(r: 0.3, g: 0.5, b: 0.9))
    private(set) var watcher: ScreenLockWatcher!

    /// Wired as AppDelegate wires the island's clock (ScreenLockWatcher.stopping).
    init(locked: Bool = false) {
        real = .init(locked: locked, asleep: false)
        watcher = ScreenLockWatcher.stopping(clock, workspace: workspace, distributed: distributed, current: { [unowned self] in real })
        let clock = clock
        clock.bots = { [bot] in [bot] }
        bot.onChange = { clock.changed() }
    }

    var stopped: Bool { clock.interval == nil }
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
