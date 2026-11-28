import Testing
import Foundation
@testable import CubiKit

// Inputs: ServiceProtocol.presentSeconds' ends for the total, NudgeMotion's and CompanionMotion's own
// lengths, and the effect names (ServiceProtocol.effects plus the face).

private typealias M = NudgeMotion
private typealias C = CompanionMotion
private let lengths = [ServiceProtocol.presentSeconds.lowerBound, 4, ServiceProtocol.presentSeconds.upperBound]
    .map { M.faceLength(total: $0, reduceMotion: false) } + [C.faceLength]

@Test func theFaceChangesSmoothlyOnEveryLength() {
    let rest = BotPose()
    // Nothing jumps from one millisecond to the next: no part of it blinks on or off.
    for length in lengths {
        var last = M.face(at: -0.001, length: length, reduceMotion: false)
        for i in 0...Int((length + 1) * 1000) {
            let now = M.face(at: Double(i) / 1000, length: length, reduceMotion: false)
            #expect(abs(now.rainbow.reach - last.rainbow.reach) <= 0.05)
            #expect(abs(now.rainbow.detach - last.rainbow.detach) <= 0.05)
            #expect(abs(now.rainbow.splash - last.rainbow.splash) <= 0.05)
            #expect(abs(now.pose.mouthOpen - last.pose.mouthOpen) <= 0.05)
            // The body, ears and tail move, never jump.
            for (a, b) in [(now.pose.bodyDX, last.pose.bodyDX), (now.pose.bodyDY, last.pose.bodyDY),
                           (now.pose.scaleX, last.pose.scaleX), (now.pose.scaleY, last.pose.scaleY),
                           (now.pose.cat?.earsBack ?? -1, last.pose.cat?.earsBack ?? -1),
                           (now.pose.cat?.tail ?? -1, last.pose.cat?.tail ?? -1),
                           (now.pose.tilt, last.pose.tilt)] {
                #expect(abs(a - b) <= 0.02)
            }
            #expect(now.rainbow.detach <= now.rainbow.reach)
            // The resting eyes all along: it means it.
            #expect(now.pose.eyeShape == rest.eyeShape && now.pose.eyeOpen == rest.eyeOpen
                    && now.pose.eyeWidth == rest.eyeWidth && now.pose.eyeHeight == rest.eyeHeight)
            // Out of an open mouth only.
            if now.rainbow.reach > 0 && now.rainbow.detach == 0 { #expect(now.pose.mouthOpen > 0) }
            last = now
        }
    }
}

@Test func theFaceIsOverWithinItsLength() {
    for length in lengths {
        let end = M.face(at: length + 1e-9, length: length, reduceMotion: false)
        #expect(end.rainbow.reach == 1 && end.rainbow.detach == 1 && end.rainbow.splash == 1)
        #expect(end.pose.mouthOpen == 0)
        // It starts and ends as Cubi Cat at rest: what comes before and after it (the card's
        // entrance, the giant one rolling) carries on without a jump.
        var resting = BotPose()
        resting.cat = CatPose()
        #expect(M.face(at: 0, length: length, reduceMotion: false).pose == resting)
        #expect(end.pose == resting)
        // Midway it pours: mouth open, stream down, head tipped anticlockwise.
        let mid = M.face(at: min(length, M.faceFull) * 0.6, length: length, reduceMotion: false)
        #expect(mid.rainbow.reach == 1 && mid.pose.mouthOpen > 0)
        #expect(abs(mid.pose.tilt - M.faceTilt) < 1e-9 && M.faceTilt < 0)
    }
    // The card leaves the face what the entrance and the fade do not take.
    #expect(M.faceLength(total: 4, reduceMotion: false) == 4 - M.bounceLength - M.fadeLength)
    #expect(M.faceLength(total: 4, reduceMotion: true) == 4 - M.fadeLength)
}

@Test func theFaceHoldsStillWithReduceMotion() {
    let still = M.face(at: 0, length: 3, reduceMotion: true)
    for t in [0.0, 0.2, 1, 2.9, 30] {
        #expect(M.face(at: t, length: 3, reduceMotion: true) == still)
    }
    #expect(still.pose.eyeShape == BotPose().eyeShape && still.pose.mouthOpen == 1)
    #expect(still.pose.eyeWidth == BotPose().eyeWidth && still.pose.tilt == M.faceTilt)
    #expect(still.rainbow.reach == 1 && still.rainbow.detach == 0 && still.rainbow.splash == 1 && still.rainbow.phase == 0)
}

@Test func onlyCubiCatHasEarsAndOnlyTheFaceAMouth() {
    #expect(BotPose().cat == nil && BotPose().mouthOpen == 0)
    for effect in ServiceProtocol.effects {
        for t in [0.0, 0.3, 5] {
            let p = M.pose(effect: effect, at: t, reduceMotion: false)
            #expect(p.cat == nil && p.mouthOpen == 0)
            #expect(C.react(effect: effect, at: t, reduceMotion: false).pose.cat != nil)
        }
    }
    #expect(M.face(at: 1, length: 3, reduceMotion: false).pose.cat != nil)
}

@Test func theCompanionRestsSlowlyAndStillWithReduceMotion() {
    // At most one blink in any second, and the tail never whips.
    for start in stride(from: 0.0, through: C.stretchEvery * 2, by: 0.25) {
        var closings = 0, wasOpen = true, lastTail = C.idle(at: start, reduceMotion: false).cat?.tail ?? 0
        for i in 0..<1000 {
            let p = C.idle(at: start + Double(i) / 1000, reduceMotion: false)
            let open = p.eyeOpen > 0.5 && p.eyeShape == .pill
            if wasOpen && !open { closings += 1 }
            wasOpen = open
            let tail = p.cat?.tail ?? 0
            #expect(abs(tail - lastTail) <= 0.01)
            lastTail = tail
        }
        #expect(closings <= 1)
    }
    let still = C.idle(at: 0, reduceMotion: true)
    for t in [0.1, C.stretchAt + 0.8, 100] { #expect(C.idle(at: t, reduceMotion: true) == still) }
    // Startled ears on the zap, laid back, still with Reduce Motion too.
    #expect(C.react(effect: "zap", at: 0.2, reduceMotion: true).pose.cat?.earsBack == 1)
    #expect(C.react(effect: "zap", at: M.zapLength + 1, reduceMotion: false).pose.cat == CatPose())
}
