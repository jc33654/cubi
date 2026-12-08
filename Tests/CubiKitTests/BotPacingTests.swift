import Testing
import Foundation
@testable import CubiKit

// When an island robot needs drawing (BotModel.moving, nextChange) and how its clock and drawing go
// (BotPacer). Inputs: BotState.allCases; the model's own lengths (BotModel.happyLength, errorLength,
// lookStep) and BotPacer's steps; a display's 120 frames a second; a made-up cycle of "random" numbers
// (the same the dense and the sparse run draw from); one hour for a sleeping Mac.

private let frame = 1.0 / 120

/// A model in `state`, settled (eyes where they go) and between blinks.
private func settled(_ state: BotState, context: Double = 0) -> BotModel {
    var m = BotModel()
    m.contextPercent = context
    m.setState(state)
    for _ in 0..<240 { m.update(dt: frame, random: { 0.5 }) }
    return m
}

@Test func eachStateSaysWhetherItMoves() {
    // Moving all the time, as they are drawn now.
    for state in [BotState.thinking, .working, .waiting, .sleeping] {
        var m = settled(state)
        for _ in 0..<600 {
            #expect(m.moving, "\(state)")
            m.update(dt: frame, random: { 0.5 })
        }
    }
    // Tired: still below 90 % (between blinks), pulsing from 90 %.
    #expect(settled(.tired, context: 92).moving)
    var tired = settled(.tired, context: 50)
    #expect(!tired.moving)
    tired.contextPercent = 90
    #expect(tired.moving)
    // Happy and error: their moment, then still (error blinks again later, happy never).
    var happy = BotModel()
    happy.setState(.happy)
    happy.update(dt: frame, random: { 0.5 })
    #expect(happy.moving)
    for _ in 0..<Int(BotModel.happyLength / frame) + 2 { happy.update(dt: frame, random: { 0.5 }) }
    #expect(!happy.moving && happy.nextChange == .infinity)
    var error = BotModel()
    error.update(dt: 3, random: { 0.5 })
    error.setState(.error)
    error.update(dt: frame, random: { 0.5 })
    #expect(error.moving)
    for _ in 0..<Int(BotModel.errorLength / frame) + 2 { error.update(dt: frame, random: { 0.5 }) }
    #expect(!error.moving && error.nextChange.isFinite && error.nextChange > error.time)
    // Idle: still between blinks, its next change is its next blink, moving through it.
    var idle = settled(.idle)
    #expect(!idle.moving)
    let blink = idle.nextChange
    #expect(blink > idle.time && blink.isFinite)
    idle.update(dt: blink - idle.time, random: { 0.5 })
    #expect(idle.moving)
}

@Test func theEyesMoveOnlyWhenWhereTheyLookChangesAndThenStop() {
    var m = settled(.idle)
    // The same place (the island asks every poll whether the pointer moved or not): nothing new.
    let same = m.setMouseLook(x: 0, y: 0)
    #expect(!same && !m.moving)
    let tiny = m.setMouseLook(x: BotModel.lookStep / 2, y: 0)
    #expect(!tiny && !m.moving)
    // Somewhere else: moving until they are there (the easing as it always was, about 0.9 s), then still.
    let moved = m.setMouseLook(x: 0.8, y: -0.4)
    #expect(moved && m.moving)
    var frames = 0
    while m.moving && frames < 600 {
        m.update(dt: frame, random: { 0.5 })
        frames += 1
    }
    #expect(frames < 180 && !m.moving, "\(frames) frames")
    #expect(m.pose.lookX == 0.8 && m.pose.lookY == -0.4)
}

/// A run of `seconds`: `sparse` draws only while moving and jumps to the next change otherwise (as
/// BotPacer does), else every frame. Returns when each blink started and how often `random` was asked.
private func run(_ seconds: Double, sparse: Bool) -> (blinks: [Double], randoms: Int, frames: Int) {
    let cycle = [0.13, 0.91, 0.42, 0.05, 0.77, 0.3, 0.66, 0.18, 0.99, 0.5]
    var draws = 0, frames = 0, blinks: [Double] = [], wasOpen = true
    var m = BotModel()
    let random = { () -> Double in defer { draws += 1 }; return cycle[draws % cycle.count] }
    while m.time < seconds {
        let dt = sparse && !m.moving ? max(frame, m.nextChange - m.time) : frame
        m.update(dt: min(dt, seconds - m.time + frame), random: random)
        frames += 1
        let open = m.pose.eyeOpen > 0.99
        if wasOpen && !open { blinks.append(m.time) }
        wasOpen = open
    }
    return (blinks, draws, frames)
}

@Test func drawingOnlyWhileMovingBlinksAsDrawingEveryFrameDoes() {
    let dense = run(120, sparse: false), sparse = run(120, sparse: true)
    #expect(dense.blinks.count == sparse.blinks.count && dense.blinks.count > 20)
    // Each wait between blinks is the same to within a frame or two: a blink is seen on the first frame
    // at or after its time and the next is timed from its end, so a run drawn at another pace (as on a
    // 60 Hz display) drifts by under a frame a blink, as it always has.
    func gaps(_ times: [Double]) -> [Double] { zip(times.dropFirst(), times).map { $0 - $1 } }
    for (a, b) in zip(gaps(dense.blinks), gaps(sparse.blinks)) { #expect(abs(a - b) <= 2 * frame, "\(a) \(b)") }
    // The random numbers are asked as often (a blink's end draws the next), so the blinks stay the same.
    #expect(dense.randoms == sparse.randoms)
    // And far fewer frames: idle, a few each blink.
    #expect(Double(sparse.frames) < Double(dense.frames) * 0.15, "\(sparse.frames) of \(dense.frames)")
}

@Test func thePacersClockFollowsRealTime() {
    var p = BotPacer()
    let first = p.step(to: 100)
    #expect(first == BotPacer.firstStep)
    // Asked twice for one moment (a frame and a change at once): stepped once.
    let again = p.step(to: 100), back = p.step(to: 99)
    #expect(again == nil && back == nil)
    let on = p.step(to: 102.5)
    #expect(on == 2.5)
    // After the Mac slept an hour: the most one step, not an hour.
    let slept = p.step(to: 102.5 + 3600)
    #expect(slept == BotPacer.maxStep)
}

@Test func aStateChangeBetweenFramesPlaysFromThen() {
    // Still since a while (no frames), the session turns happy: its clock is brought to now first,
    // so the happy moment starts now and the next frame shows it from its start.
    var p = BotPacer(), m = settled(.idle)
    _ = p.step(to: 0)
    if let dt = p.step(to: 3.7) { m.update(dt: dt, random: { 0.5 }) }
    m.setState(.happy)
    if let dt = p.step(to: 3.7 + frame) { m.update(dt: dt, random: { 0.5 }) }
    #expect(m.pose.sparks > 0.95 && m.moving)
    // An hour asleep, then an error: it shakes in full on the first frames after.
    if let dt = p.step(to: 3.7 + 3600) { m.update(dt: dt, random: { 0.5 }) }
    m.setState(.error)
    if let dt = p.step(to: 3.7 + 3600 + 0.05) { m.update(dt: dt, random: { 0.5 }) }
    #expect(m.pose.bodyDX != 0 && m.moving)
}

@Test func whatIsCalledStillLooksTheSameOnTheNextFrame() {
    // Every state, drawn at 120 a second for 6 s from the change into it, the pointer moving now and
    // then (both ways, then only up and down): whenever the model says it is still, the next frame
    // is the same picture (but for the frame a blink is due in: it starts on the first step past it).
    let states: [(BotState, Double)] = [(.idle, 0), (.thinking, 0), (.working, 0), (.waiting, 0), (.error, 0),
                                       (.sleeping, 0), (.happy, 0), (.tired, 50), (.tired, 95)]
    let pointer: [Int: (Double, Double)] = [240: (0.6, -0.3), 420: (0.6, 0.5), 600: (-0.2, 0.5)]
    for (state, context) in states {
        var m = settled(.idle)
        m.contextPercent = context
        m.setState(state)
        for i in 0..<720 {
            if let p = pointer[i] { m.setMouseLook(x: p.0, y: p.1) }
            let still = !m.moving, due = m.time + frame >= m.nextChange
            let before = m.pose
            m.update(dt: frame, random: { 0.5 })
            if still && !due { #expect(m.pose == before, "\(state) \(context)%: changed while still, frame \(i)") }
        }
    }
}

@Test func theEyesGoAllTheWayOnEitherAxisWithoutAJump() {
    var m = settled(.idle)
    // Only up and down: still a change to draw.
    let upDown = m.setMouseLook(x: 0, y: 0.7)
    #expect(upDown && m.moving)
    // Far on one axis, a hair on the other: each frame's step only shrinks (but the last, under a
    // pixel), the eyes only come nearer, and they end exactly there: when the near axis arrives, the
    // far one is not jumped across.
    m = settled(.idle)
    _ = m.setMouseLook(x: 0.0015, y: 0.9)
    var last = m.pose, lastStep = Double.infinity, lastDistance = Double.infinity, frames = 0
    while m.moving && frames < 600 {
        m.update(dt: frame, random: { 0.5 })
        let p = m.pose
        let step = abs(p.lookX - last.lookX) + abs(p.lookY - last.lookY)
        let distance = abs(0.0015 - p.lookX) + abs(0.9 - p.lookY)
        // The last step puts them there: under a pixel (2 lookSteps), never a jump across the way.
        if p.eyeOpen == last.eyeOpen { #expect(step <= max(lastStep, 2 * BotModel.lookStep) + 1e-12, "frame \(frames): \(step) after \(lastStep)") }
        #expect(distance <= lastDistance + 1e-12)
        last = p
        lastStep = step
        lastDistance = distance
        frames += 1
    }
    #expect(!m.moving && m.pose.lookX == 0.0015 && m.pose.lookY == 0.9)
    // Thinking looks up and to the right wherever the pointer is: moving it is nothing new to draw.
    var thinking = settled(.thinking)
    let ignored = thinking.setMouseLook(x: -0.8, y: -0.8)
    #expect(!ignored)
}

@Test func atRestARobotIsDrawnALittleAndMovingOnesAsBefore() {
    // Frames a second at 120 a second while moving, none while still (BotPacer): idle is a few, the
    // moving states every frame.
    func perSecond(_ state: BotState) -> Double {
        var m = settled(state), frames = 0, t = 0.0
        while t < 60 {
            let dt = m.moving ? frame : max(frame, m.nextChange - m.time)
            m.update(dt: dt, random: { 0.5 })
            t += dt
            frames += 1
        }
        return Double(frames) / 60
    }
    #expect(perSecond(.idle) < 12)
    #expect(perSecond(.tired) < 12)
    for state in [BotState.thinking, .working, .waiting, .sleeping] { #expect(perSecond(state) > 119, "\(state)") }
}
