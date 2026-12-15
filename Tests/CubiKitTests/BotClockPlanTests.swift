import Testing
import Foundation
@testable import CubiKit

// The island's clock: BotFrames' rates, BotClockPlan's decisions (one tick a moment, stopping,
// waking, a stale switch not made, a change restarting it) and a run of it over the robots' models
// as BotClock runs it. Inputs: BotState's cases; the model's own lengths and BotFrames' rates; a
// display's 120 frames a second.

private let frame = 1.0 / 120

/// A model in `state`, settled (eyes where they go) and between blinks.
private func settled(_ state: BotState, context: Double = 0) -> BotModel {
    var m = BotModel()
    m.contextPercent = context
    m.setState(state)
    for _ in 0..<240 { m.update(dt: frame, random: { 0.5 }) }
    return m
}

@Test func theIslandsClockTicksAsFastAsItsBusiestRobotNeeds() {
    let idle = settled(.idle), sleeping = settled(.sleeping), working = settled(.working)
    var blinking = idle
    blinking.update(dt: idle.nextChange - idle.time, random: { 0.5 })
    var happy = BotModel()
    happy.setState(.happy)
    happy.update(dt: frame, random: { 0.5 })
    // None moving: stopped. Only sleepers: their rate. Anything else moving: the active rate.
    #expect(BotFrames.interval([]) == nil && BotFrames.interval([idle, idle]) == nil)
    #expect(BotFrames.interval([sleeping]) == BotFrames.sleeping && BotFrames.interval([sleeping, idle]) == BotFrames.sleeping)
    #expect(BotFrames.interval([sleeping, working]) == BotFrames.active)
    #expect(BotFrames.interval([idle, blinking]) == BotFrames.active && BotFrames.interval([idle, happy]) == BotFrames.active)
    #expect(BotFrames.interval([settled(.tired, context: 95)]) == BotFrames.active && BotFrames.interval([settled(.tired, context: 50)]) == nil)
    // Slower asleep than awake, both slower than the display's 120 a second.
    #expect(BotFrames.sleeping > BotFrames.active && BotFrames.active > frame)
    // Stopped, it wakes for the first robot to move by itself: the earliest next blink.
    var later = idle
    later.update(dt: 0.5, random: { 0.5 })
    let wake = BotFrames.wake([later, idle]) ?? -1
    #expect(abs(wake - min(later.nextChange - later.time, idle.nextChange - idle.time)) < 1e-9)
    var done = BotModel()
    done.setState(.happy)
    done.update(dt: 1, random: { 0.5 })
    #expect(BotFrames.wake([done]) == nil)
}

/// The island's clock over `seconds` for robots in `states`, as BotClock runs it: BotClockPlan
/// decides, a switch is made right after the tick, a stopped clock wakes after the plan's `wake` (by
/// `changed`, as BotClock's wake task does). `changeAt`: one robot turns `to` then (and the clock is
/// told, as BotRuntime.setState tells it).
private func island(_ states: [BotState], seconds: Double, changeAt: Double? = nil, to: BotState = .waiting)
    -> (ticks: [Double], blinksSeen: Int, blinksDue: Int) {
    var models = states.map { s -> BotModel in var m = BotModel(); m.setState(s); return m }
    var plan = BotClockPlan()
    var t = 0.0, ticks: [Double] = [], seen = 0, due = 0, open = models.map { _ in true }, changed = false
    var wakeAt: Double?
    while t < seconds {
        if plan.ticks(at: t) {
            for i in models.indices { models[i].update(dt: t - models[i].time, random: { 0.5 }) }
            ticks.append(t)
            for i in models.indices {
                let isOpen = models[i].pose.eyeOpen > 0.99
                if open[i] && !isOpen { seen += 1 }
                open[i] = isOpen
            }
            if let next = plan.decide(models), plan.apply(next) { wakeAt = next.wake.map { t + max($0, 1e-6) } }
        }
        var next = plan.interval.map { t + $0 } ?? wakeAt ?? seconds
        if let at = changeAt, !changed, next > at {
            next = at
            changed = true
            models[0].update(dt: at - models[0].time, random: { 0.5 })
            models[0].setState(to)
            _ = plan.changed()
            wakeAt = nil
        } else if plan.interval == nil, let w = wakeAt, next >= w {
            _ = plan.changed()
            wakeAt = nil
        }
        t = next
    }
    // Every blink that started in the run: each idle robot's model blinks whatever is drawn.
    var dense = states.map { s -> BotModel in var m = BotModel(); m.setState(s); return m }, denseOpen = dense.map { _ in true }
    var u = 0.0
    while u < seconds {
        for i in dense.indices {
            dense[i].update(dt: frame, random: { 0.5 })
            let isOpen = dense[i].pose.eyeOpen > 0.99
            if denseOpen[i] && !isOpen { due += 1 }
            denseOpen[i] = isOpen
        }
        u += frame
    }
    return (ticks, seen, due)
}

@Test func theIslandsClockStopsWhenAllIsStillAndStartsAgain() {
    // Ten idle robots for a minute: every blink is drawn, the clock stopped between them.
    let idle = island(Array(repeating: .idle, count: 10), seconds: 60)
    #expect(idle.blinksSeen == idle.blinksDue && idle.blinksDue > 100, "\(idle.blinksSeen) of \(idle.blinksDue)")
    let gaps = zip(idle.ticks.dropFirst(), idle.ticks).map { $0 - $1 }
    #expect(gaps.contains { $0 > 0.3 }, "it stops between blinks")
    #expect(Double(idle.ticks.count) / 60 < 1 / BotFrames.active, "\(idle.ticks.count) ticks")
    // Only sleepers: always ticking, at their rate.
    let asleep = island(Array(repeating: .sleeping, count: 10), seconds: 10)
    #expect(abs(Double(asleep.ticks.count) / 10 - 1 / BotFrames.sleeping) <= 1)
    // Stopped, then a session turns waiting: ticking again at once and from then on at the active rate.
    let woken = island([.happy, .idle], seconds: 6, changeAt: 3)
    let before = woken.ticks.filter { $0 > 1.5 && $0 < 3 }.count, after = woken.ticks.filter { $0 >= 3 && $0 < 4 }.count
    #expect(woken.ticks.contains(3))
    #expect(after >= Int(1 / BotFrames.active) - 1 && before < after, "\(before) before, \(after) after")
}

@Test func theClockPlanTicksOnceAMomentStopsWakesAndRestarts() {
    var plan = BotClockPlan()
    #expect(plan.interval == BotFrames.active)
    // Ten robots' timelines asking at one moment: one tick.
    let first = plan.ticks(at: 5), second = plan.ticks(at: 5), later = plan.ticks(at: 5 + BotFrames.active)
    #expect(first && !second && later)
    // All still: stop, and wake for the earliest next blink.
    let idle = settled(.idle)
    guard let stop = plan.decide([idle, idle]) else { Issue.record("still robots stop the clock"); return }
    #expect(stop.interval == nil && stop.wake == BotFrames.wake([idle]))
    let made = plan.apply(stop)
    #expect(made && plan.interval == nil)
    let again = plan.apply(stop)
    #expect(!again)
    // Stopped with nothing that wakes it (happy, done): it stays stopped until told of a change; a
    // robot back from the 晚安 zone must tell it (BotRuntime.resting), or a sleeper there never moves.
    var done = BotModel()
    done.setState(.happy)
    done.update(dt: 1, random: { 0.5 })
    var stopped = BotClockPlan()
    if let s = stopped.decide([done]) { _ = stopped.apply(s) }
    #expect(stopped.interval == nil && BotFrames.wake([done]) == nil)
    let restarted = stopped.changed()
    #expect(restarted && stopped.interval == BotFrames.active)
    let alreadyOn = stopped.changed()
    #expect(!alreadyOn)
    // Only sleepers: their slower rate.
    let toSleep = stopped.decide([settled(.sleeping), done])
    #expect(toSleep?.interval == BotFrames.sleeping)
    // A switch decided before a change is not made after it (the change wins).
    var racing = BotClockPlan()
    let stale = racing.decide([idle])
    _ = racing.changed()
    let applied = stale.map { racing.apply($0) } ?? true
    #expect(!applied && racing.interval == BotFrames.active)
}

@Test func aSuspendedClockNeitherTicksNorRestartsAndResumesFromNow() {
    var plan = BotClockPlan()
    let first = plan.ticks(at: 1)
    #expect(first)
    plan.suspend()
    let whileSuspended = plan.ticks(at: 2)
    #expect(plan.suspended && plan.interval == nil && !whileSuspended)
    // A change is counted but does not start it.
    let restarted = plan.changed()
    #expect(!restarted && plan.interval == nil)
    // A switch decided while suspended (seen = the current count, so only `suspended` refuses it).
    let late = plan.decide([settled(.sleeping)])
    let applied = late.map { plan.apply($0) } ?? true
    #expect(late != nil && !applied && plan.interval == nil)
    plan.suspend()
    #expect(plan.suspended)
    let resumed = plan.resume()
    #expect(resumed && !plan.suspended && plan.interval == BotFrames.active)
    let afterResume = plan.ticks(at: 3)
    #expect(afterResume)
    let again = plan.resume()
    #expect(!again)
}
