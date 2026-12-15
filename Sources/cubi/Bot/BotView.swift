import SwiftUI
import CubiKit

extension BotModel {
    /// Eyes toward the pointer: both in screen coordinates, the robot's centre and the mouse. True
    /// when that moved where they look (BotModel.setMouseLook).
    @discardableResult
    mutating func look(at mouse: CGPoint, from centre: CGPoint) -> Bool {
        setMouseLook(x: tanh((mouse.x - centre.x) / 260), y: tanh((mouse.y - centre.y) / 200))
    }
}

/// The clock robots are drawn on: SwiftUI's shell around BotClockPlan, which decides. One tick steps
/// every robot's clock to then (once a moment however many robots' timelines ask) and they are all
/// drawn on it; it ticks at BotFrames.sleeping while only sleepers move, at BotFrames.active while
/// anything else does, and stops when none moves, ticking again for the first of them to move by
/// itself (its next blink) or for a change (`changed`).
@MainActor
@Observable
final class BotClock {
    /// Seconds between ticks; nil while stopped (the plan's, observed by the robots' views).
    private(set) var interval: Double? = BotFrames.active
    /// When the ticks are counted from: every robot's timeline ticks on the same moments, so they
    /// are all drawn in the same window update.
    @ObservationIgnored private(set) var start = Date()
    /// The robots on this clock (the island's wing; the settings window's one).
    @ObservationIgnored var bots: () -> [BotRuntime]
    @ObservationIgnored private var plan = BotClockPlan()
    @ObservationIgnored private var wake: Task<Void, Never>?
    /// A change while suspended: is the screen really still locked or asleep? An unlock or wake
    /// notification can go missing, and the island must not stay frozen (ScreenLockWatcher.recheck).
    @ObservationIgnored var changedWhileSuspended: () -> Void = {}

    init(bots: @escaping () -> [BotRuntime] = { [] }) {
        self.bots = bots
    }

    /// One tick at `date`: every robot to then, and a switch of interval if the plan decides one
    /// (made after this view update, not during it).
    func tick(_ date: Date) {
        guard plan.ticks(at: date.timeIntervalSinceReferenceDate) else { return }
        let bots = bots()
        for bot in bots { bot.advance(to: date) }
        guard let next = plan.decide(bots.map(\.model)) else { return }
        DispatchQueue.main.async { [weak self] in self?.make(next) }
    }

    /// Something about a robot changed (or one came, went or came back): tick again.
    func changed() {
        wake?.cancel()
        wake = nil
        let restarts = plan.changed()
        if plan.suspended { return changedWhileSuspended() }
        if restarts { show() }
    }

    /// The screen went locked or asleep (ScreenLockWatcher): no ticks until `resume`.
    func suspend() {
        wake?.cancel()
        wake = nil
        plan.suspend()
        interval = plan.interval
    }

    /// Seen again: ticking from now, the first tick stepping every robot to the latest.
    func resume() {
        if plan.resume() { show() }
    }

    private func make(_ next: BotClockPlan.Switch) {
        guard plan.apply(next) else { return }
        show()
        wake?.cancel()
        wake = next.wake.map { seconds in
            Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(Int((seconds * 1000).rounded(.up)))) } catch { return }
                self?.changed()
            }
        }
    }

    private func show() {
        start = Date()
        interval = plan.interval
    }
}

/// One Cubi on `clock`: drawn on its ticks (each tick steps every robot on the clock, once per
/// moment however many of them ask), or as it stands while the clock is stopped or `paused` (the
/// island hidden, the settings window in the back). Each robot has its own timeline, so each one's
/// picture is redrawn on a tick; all of them tick on the same moments (`BotClock.start`).
struct BotFace: View {
    let bot: BotRuntime
    let clock: BotClock
    var paused = false

    var body: some View {
        Group {
            if !paused, let interval = clock.interval {
                TimelineView(.periodic(from: clock.start, by: interval)) { timeline in
                    let _ = clock.tick(timeline.date)
                    picture(bot.model.pose)
                }
            } else {
                picture(bot.model.pose)
            }
        }
        .accessibilityLabel(Text(bot.name))
    }

    private func picture(_ pose: BotPose) -> some View {
        Canvas { context, size in
            BotPainter.draw(pose, color: bot.color, shape: bot.shape, in: &context, size: size)
        }
    }
}

/// One Cubi on a clock of its own (the settings window's): drawn while it moves, at BotFrames' rates.
struct BotView: View {
    let bot: BotRuntime
    var paused: Bool
    @State private var clock: BotClock

    init(bot: BotRuntime, paused: Bool) {
        self.bot = bot
        self.paused = paused
        _clock = State(initialValue: BotClock(bots: { [bot] }))
    }

    var body: some View {
        BotFace(bot: bot, clock: clock, paused: paused)
            .onAppear { bot.onChange = { [clock] in clock.changed() } }
    }
}
