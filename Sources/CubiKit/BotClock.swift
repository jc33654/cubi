import Foundation

/// How often the island's robots are drawn while something about them moves: all of them on one
/// clock, in one pass (each drawn alone cost a window update apiece), at `sleeping` while only
/// sleepers breathe and `active` while anything else moves (thinking's dots, working, waiting's
/// bounce, tired past 90 %, a happy or error moment, a blink, eyes on their way). Standing still,
/// none, until the first of them moves by itself (`wake`) or something about them changes.
/// Decided 12-07 (15 and 30 a second, from the island's measured CPU); named to be tuned alone.
public enum BotFrames {
    public static let sleeping = 1.0 / 15
    public static let active = 1.0 / 30

    /// The clock's interval for `models`: nil when none of them moves.
    public static func interval(_ models: [BotModel]) -> Double? {
        let moving = models.filter(\.moving)
        guard !moving.isEmpty else { return nil }
        return moving.allSatisfy { $0.state == .sleeping } ? sleeping : active
    }

    /// How long until the first of them moves by itself (its next blink): nil for none.
    public static func wake(_ models: [BotModel]) -> Double? {
        models.map { $0.nextChange - $0.time }.filter(\.isFinite).min().map { max(0, $0) }
    }
}

/// An island robot's clock: it follows real time, so a blink or a state's moment comes when it should
/// however long nothing was drawn. Times in seconds.
public struct BotPacer: Sendable {
    /// Its first frame steps this far (as before, at 60 frames a second).
    public static let firstStep = 1.0 / 60
    /// The most one frame steps: after the Mac slept or the island was hidden, it carries on from
    /// where it was rather than jumping over a moment (any wait the clock schedules is far shorter).
    public static let maxStep = 10.0

    private var clock: Double?

    public init() {}

    /// How far to step the model for a frame or a change at `now`: nil when it is already there
    /// (a second frame at the same moment never steps it twice).
    public mutating func step(to now: Double) -> Double? {
        guard let last = clock else {
            clock = now
            return Self.firstStep
        }
        guard now > last else { return nil }
        clock = now
        return min(Self.maxStep, now - last)
    }
}

/// What the island's clock decides (BotClock is only its shell for SwiftUI): it ticks once a moment
/// however many robots' timelines ask; after a tick, from the robots' models, whether to switch its
/// interval (BotFrames.interval) and, stopping, when to wake (BotFrames.wake); a decision is applied
/// after the view update, and not if something changed since or it is already so; a change makes a
/// stopped clock tick again. Times in seconds.
public struct BotClockPlan: Sendable {
    /// Seconds between ticks; nil while stopped. It starts ticking, so the first picture steps them.
    public private(set) var interval: Double? = BotFrames.active
    private var changes = 0
    private var lastTick: Double?
    /// The screen is locked or asleep: nothing ticks until `resume`. Changes are still counted (the
    /// robots' models keep up), a switch decided before is not made, and the first tick after steps
    /// every robot to then, so the picture is the latest and nothing missed is played.
    public private(set) var suspended = false

    /// A switch decided at a tick: the new interval, how long until waking when it stops, and the
    /// changes seen when it was decided.
    public struct Switch: Equatable, Sendable {
        public let interval: Double?
        public let wake: Double?
        let seen: Int
    }

    public init() {}

    /// A tick at `now`: true for the first time this moment is ticked (step the robots then).
    public mutating func ticks(at now: Double) -> Bool {
        guard !suspended, lastTick != now else { return false }
        lastTick = now
        return true
    }

    /// After the robots were stepped to a tick: the switch to make, or nil to tick on as now.
    public func decide(_ models: [BotModel]) -> Switch? {
        let next = BotFrames.interval(models)
        guard next != interval else { return nil }
        return Switch(interval: next, wake: next == nil ? BotFrames.wake(models) : nil, seen: changes)
    }

    /// Makes `next`: false when something changed since it was decided, or it already holds.
    public mutating func apply(_ next: Switch) -> Bool {
        guard !suspended, next.seen == changes, next.interval != interval else { return false }
        interval = next.interval
        return true
    }

    /// Something about a robot changed (or one came, went or came back): true when a stopped clock
    /// starts ticking again.
    public mutating func changed() -> Bool {
        changes += 1
        guard !suspended, interval == nil else { return false }
        interval = BotFrames.active
        return true
    }

    /// The screen went locked or asleep: stopped until `resume`.
    public mutating func suspend() {
        suspended = true
        interval = nil
    }

    /// Seen again: true when it was suspended and ticks again from now.
    public mutating func resume() -> Bool {
        guard suspended else { return false }
        suspended = false
        interval = BotFrames.active
        return true
    }
}
