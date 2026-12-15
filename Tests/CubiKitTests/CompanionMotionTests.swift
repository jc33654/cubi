import Testing
import Foundation
@testable import CubiKit

// Cubi Cat on the desktop going from rest into a present and back. Inputs: the effect names
// (ServiceProtocol.effects), ServiceProtocol.presentSeconds' ends with faceMinSeconds between, and
// CompanionMotion's and NudgeMotion's own lengths for where to start and look.

private typealias C = CompanionMotion
private typealias M = NudgeMotion
private let lengths = [ServiceProtocol.presentSeconds.lowerBound, ServiceProtocol.faceMinSeconds, ServiceProtocol.presentSeconds.upperBound]
// Starts on the resting clock: at its very beginning, mid-blink, mid-stretch.
private let starts = [0.0, C.blinkEvery + C.blinkLength / 2, C.stretchAt + C.stretchLength / 2]

@Test func theCompanionGoesIntoAPresentAndBackWithoutAJump() {
    for effect in ServiceProtocol.effects.sorted() {
        for length in lengths {
            for start in starts {
                let reaction = C.Reaction(effect: effect, start: start, length: length)
                var last = C.pose(at: start - 0.05, reaction: reaction, reduceMotion: false)
                for i in -49...Int((length + 0.05) * 1000) {
                    let t = start + Double(i) / 1000
                    let now = C.pose(at: t, reaction: reaction, reduceMotion: false)
                    let (p, q) = (now.pose, last.pose)
                    // Ears, tail, head, mouth and the body's place never jump, in or out of it.
                    for (a, b) in [(p.cat?.tail ?? -9, q.cat?.tail ?? -9), (p.cat?.earsBack ?? -9, q.cat?.earsBack ?? -9),
                                   (p.tilt, q.tilt), (p.mouthOpen, q.mouthOpen), (p.bodyDX, q.bodyDX), (p.bodyDY, q.bodyDY)] {
                        #expect(abs(a - b) <= 0.02, "\(effect) \(length)s from \(start): at \(t)")
                    }
                    // Its size neither, but for the knock's own three knocks.
                    let knocking = effect == "knock" && t - start >= 0 && t - start < M.knocks.last! + M.knockLength + 0.01
                    if !knocking {
                        #expect(abs(p.scaleX - q.scaleX) <= 0.02 && abs(p.scaleY - q.scaleY) <= 0.02, "\(effect) \(length)s from \(start): at \(t)")
                    }
                    // What shows of the rainbow: the stream (between its back and its front) and the puddle.
                    let stream = (now.rainbow.reach - now.rainbow.detach, last.rainbow.reach - last.rainbow.detach)
                    #expect(abs(now.rainbow.splash - last.rainbow.splash) <= 0.05 && abs(stream.0 - stream.1) <= 0.05)
                    last = now
                }
                // Resting before it and from the moment its seconds are up: what is on the screen
                // then is the companion as it always is, the puddle gone.
                for t in [start - 0.001, start + length, start + length + 1] {
                    let now = C.pose(at: t, reaction: reaction, reduceMotion: false)
                    #expect(now.pose == C.idle(at: t, reduceMotion: false) && now.rainbow == M.Rainbow())
                }
            }
        }
    }
}

@Test func theCompanionPlaysThePresentWhileItLasts() {
    // Midway it is the reaction itself, not a blend: the zap's crossed eyes, the face pouring.
    let zap = C.Reaction(effect: "zap", start: 3, length: 4)
    let mid = C.pose(at: 3 + 0.6, reaction: zap, reduceMotion: false).pose
    #expect(mid.eyeShape == .cross && mid.cat?.earsBack == 1)
    let face = C.Reaction(effect: "face", start: 0, length: ServiceProtocol.faceMinSeconds)
    let pouring = C.pose(at: M.faceFull * 0.6, reaction: face, reduceMotion: false)
    #expect(pouring.rainbow.reach == 1 && pouring.pose.mouthOpen > 0)
    // The face is over before the blend back: the stream has left the mouth, the puddle shrinks.
    let leaving = C.pose(at: face.length - C.blend / 2, reaction: face, reduceMotion: false)
    #expect(leaving.rainbow.detach == 1 && leaving.rainbow.splash > 0 && leaving.rainbow.splash < 1)
    // Startled ears come back up after the zap, not at once.
    let after = C.react(effect: "zap", at: M.zapLength + C.settleLength / 2, reduceMotion: false).pose.cat!
    #expect(after.earsBack > 0 && after.earsBack < 1)
}

@Test func itsEyesFollowThePointerAnywhere() {
    // Inputs: CompanionMotion.lookReach and points around the eyes at, inside and past it.
    let r = C.lookReach
    #expect(C.look(dx: 0, dy: 0) == (0, 0) && C.look(dx: 0.5, dy: -0.5) == (0, 0))
    // Past the reach: all the way, toward it (y up, as BotPose.lookY).
    #expect(C.look(dx: r * 5, dy: 0) == (1, 0) && C.look(dx: 0, dy: -r * 5) == (0, -1))
    let corner = C.look(dx: -r * 3, dy: r * 3)
    #expect(corner.x < 0 && corner.y > 0 && abs(corner.x * corner.x + corner.y * corner.y - 1) < 1e-9)
    // Nearer, less; never past 1, anywhere on a screen.
    #expect(abs(C.look(dx: r / 2, dy: 0).x - 0.5) < 1e-9)
    for dx in stride(from: -3000.0, through: 3000, by: 250) {
        for dy in stride(from: -2000.0, through: 2000, by: 250) {
            let l = C.look(dx: dx, dy: dy)
            #expect(l.x * l.x + l.y * l.y <= 1 + 1e-9)
        }
    }
    // Watching the keyboard is down, within reach of the eyes.
    #expect(C.keyboardLook.y < 0 && abs(C.keyboardLook.y) <= 1)
}

@Test func typingFlicksTheTailWithoutAJump() {
    // Not typing, it rests as it always did; typing (eased in by the window), the tail flicks besides.
    for t in stride(from: 0.0, through: 20, by: 0.37) {
        #expect(C.idle(at: t, reduceMotion: false, typing: 0) == C.idle(at: t, reduceMotion: false))
    }
    let flicks = stride(from: 0.0, through: C.flickPeriod, by: 0.01).map {
        (C.idle(at: $0, reduceMotion: false, typing: 1).cat!.tail - C.idle(at: $0, reduceMotion: false).cat!.tail)
    }
    #expect(flicks.max()! > 0.3 && flicks.min()! < -0.3)
    // Head down a little, eyes narrowed (BotPose: bodyDY down is positive).
    let typing = C.idle(at: 1, reduceMotion: false, typing: 1)
    #expect(typing.bodyDY > 0 && typing.eyeOpen < 1 && typing.eyeOpen > 0.5)
    // Easing in over a third of a second (as the window does), nothing jumps.
    var last = C.idle(at: 3, reduceMotion: false, typing: 0).cat!.tail
    for i in 1...1000 {
        let t = 3 + Double(i) / 1000
        let tail = C.idle(at: t, reduceMotion: false, typing: min(1, Double(i) / 300)).cat!.tail
        #expect(abs(tail - last) <= 0.01)
        last = tail
    }
    // Still with Reduce Motion, typing or not.
    #expect(C.idle(at: 5, reduceMotion: true, typing: 1) == C.idle(at: 0, reduceMotion: true))
}

@Test func atRestItHoldsStillBetweenItsMoves() {
    // Inputs: CompanionMotion's own times. Between the sway (swayAt, tailPeriod long), the next blink
    // (every blinkEvery) and the stretch (stretchAt), nothing about it changes: one moment looks
    // like the next. Never swaying, the tail rests where it is put, but for the stretch.
    let from = C.swayAt + C.tailPeriod + 0.1, to = C.stretchAt
    #expect(from < to && to < 2 * C.blinkEvery && from > C.blinkEvery + C.blinkLength)
    let still = C.idle(at: from, reduceMotion: false)
    for t in stride(from: from, to: to, by: 0.01) {
        #expect(C.idle(at: t, reduceMotion: false) == still, "at \(t)")
        #expect(C.idle(at: t, reduceMotion: false, sway: .never) == still, "never at \(t)")
    }
    for t in stride(from: 0.0, to: 60, by: 0.01) {
        let stretching = t.truncatingRemainder(dividingBy: C.stretchEvery) - C.stretchAt
        guard stretching < 0 || stretching >= C.stretchLength else { continue }
        #expect(C.idle(at: t, reduceMotion: false, sway: .never).cat?.tail == 0.15, "never at \(t)")
    }
}

@Test func theTailSwaysNowAndThenEasingInAndOut() {
    // Inputs: CompanionMotion.swayEvery, swayAt and tailPeriod. Sometimes: from nothing at the
    // start of each sway, all the way halfway through, back to nothing at its end; none between.
    for k in 0..<3 {
        let start = Double(k) * C.swayEvery + C.swayAt
        #expect(C.swaying(at: start, .sometimes) == 0)
        #expect(abs(C.swaying(at: start + C.tailPeriod / 2, .sometimes) - 1) < 1e-9)
        #expect(abs(C.swaying(at: start + C.tailPeriod, .sometimes)) < 1e-9)   // a hair before its end in floating point
        #expect(C.swaying(at: start - 0.5, .sometimes) == 0)
    }
    for t in stride(from: 0.0, to: 30, by: 0.37) {
        #expect(C.swaying(at: t, .always) == 1 && C.swaying(at: t, .never) == 0)
    }
    // Swaying all the time, the tail goes as far as it always did either way of where it rests.
    let tails = stride(from: C.stretchEvery, to: C.stretchEvery + C.stretchAt, by: 0.01).map { C.idle(at: $0, reduceMotion: false, sway: .always).cat!.tail }
    #expect(abs(tails.max()! - (0.15 + 0.2)) < 1e-3 && abs(tails.min()! - (0.15 - 0.2)) < 1e-3)
}

@Test func aBlendGoesAllTheWayFromOnePoseToTheOther() {
    // Inputs: the resting pose and the zap's at its middle (CompanionMotion, NudgeMotion.zapLength).
    let rest = C.idle(at: 1, reduceMotion: false)
    let zap = C.react(effect: "zap", at: M.zapLength / 2, reduceMotion: false).pose
    #expect(rest != zap)
    #expect(C.mix(rest, zap, 0) == rest && C.mix(rest, zap, 1) == zap)
    let half = C.mix(rest, zap, 0.5)
    #expect(abs(half.cat!.earsBack - (rest.cat!.earsBack + zap.cat!.earsBack) / 2) < 1e-9)
    #expect(abs(half.tilt - (rest.tilt + zap.tilt) / 2) < 1e-9)
}

@Test func withReduceMotionTheCompanionShowsThePresentStill() {
    let rest = C.idle(at: 0, reduceMotion: true)
    for effect in ServiceProtocol.effects.sorted() {
        let reaction = C.Reaction(effect: effect, start: 2, length: 4)
        let still = C.react(effect: effect, at: 0, length: 4 - C.blend, reduceMotion: true)
        // No blending in or out: the reaction's own frame from its first moment. Only the zap's and
        // the shake's expression changes once over it (ears back for their length), never moving.
        let startled = ["zap": M.zapLength, "shake": M.shakeLength][effect] ?? .infinity
        for t in [2.0, 2.1, 3, 5.99] where t - 2 < startled {
            let now = C.pose(at: t, reaction: reaction, reduceMotion: true)
            #expect(now.pose == still.pose && now.rainbow == still.rainbow)
        }
        for t in [0.0, 1.99, 6, 30] { #expect(C.pose(at: t, reaction: reaction, reduceMotion: true).pose == rest) }
    }
    // The zap's ears stay back for its length with Reduce Motion, then up: no easing.
    #expect(C.react(effect: "zap", at: M.zapLength - 0.01, reduceMotion: true).pose.cat?.earsBack == 1)
    #expect(C.react(effect: "zap", at: M.zapLength, reduceMotion: true).pose.cat == CatPose())
}
