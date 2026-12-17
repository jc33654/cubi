import Testing
import Foundation
@testable import CubiKit

// CompanionInputMotion: the squint times the blink never folds the eyes (it went negative added, 12-17
// bench run2); what the layers play while the user types is what CompanionMotion.idle(at:typing:) gives;
// the flick's pieces meet where one ends and the next begins; the eyes move only past lookStep.

/// The blink's keyframes and the points halfway between them (where straight lines are furthest out).
private func blinkSamples() -> [Double] {
    let k = CompanionKeyframes.keyframes(.blink, start: 0, length: CompanionMotion.blinkLength)
    var out = k.eyeScaleY.map { 1 + $0 }
    for i in k.eyeScaleY.indices.dropLast() { out.append(1 + (k.eyeScaleY[i] + k.eyeScaleY[i + 1]) / 2) }
    return out
}

@Test func theSquintTimesTheBlinkIsAlwaysAboveZeroAndTheFloorsProduct() {
    let floor = CompanionKeyframes.eyeFloor
    for step in 0...30 {
        let squint = 0.7 + 0.01 * Double(step)
        for blink in blinkSamples() {
            let eyes = CompanionInputMotion.eyes(squint: squint, blink: blink)
            #expect(eyes > 0, "squint \(squint) blink \(blink)")
            #expect(eyes >= 0.7 * floor - 1e-12, "squint \(squint) blink \(blink): \(eyes)")
        }
    }
    // Added instead (as one layer would), the same pair goes below zero: what the two layers are for.
    #expect(0.7 + (blinkSamples().min() ?? 1) - 1 < 0)
}

/// Typing `w` (0, 0.5, 1) on top of the resting motions, against CompanionMotion.idle(at:typing:),
/// every 1/30 s for 630 s: the tail (the motions' keyframes as in CompanionKeyframesTests, plus the flick
/// at `w`), the body (the stretch's plus the sink), and the open eyes (squint × blink). The eyes differ
/// from idle only where idle floors the product and the layers floor the blink: written out below.
@Test func typingOnTheLayersGivesWhatIdleGivesAtTyping() {
    let rest = CompanionMotion.idle(at: 0.5, reduceMotion: false)
    var worst = (tail: 0.0, body: 0.0, eyes: 0.0)
    for w in [0.0, 0.5, 1.0] {
        for k in 0...(630 * 30) {
            let t = Double(k) / 30
            let idle = CompanionMotion.idle(at: t, reduceMotion: false, typing: w)
            let still = CompanionMotion.idle(at: t, reduceMotion: false)
            let v = CompanionKeyframes.values(at: t)
            // Tail: the resting motions' (exactly CompanionKeyframes.values, checked against their keyframes
            // elsewhere) plus the flick.
            let tail = v.tail + CompanionInputMotion.flick(at: t) * w
            worst.tail = max(worst.tail, abs(tail - ((idle.cat?.tail ?? 0) - (rest.cat?.tail ?? 0))))
            let body = v.bodyDY + CompanionInputMotion.sink * w
            worst.body = max(worst.body, abs(body - idle.bodyDY))
            // idle's eyeOpen is (1 − 0.3w) × the blink, so typing only scales it.
            #expect(abs(idle.eyeOpen - CompanionInputMotion.squintScale(typing: w) * still.eyeOpen) < 1e-12)
            let eyes = CompanionInputMotion.eyes(squint: CompanionInputMotion.squintScale(typing: w), blink: v.eyeScaleY)
            let want = CompanionInputMotion.squintScale(typing: w) * max(CompanionKeyframes.eyeFloor, still.eyeOpen)
            worst.eyes = max(worst.eyes, abs(eyes - want))
        }
    }
    #expect(worst.tail < 1e-12, "tail \(worst.tail)")
    #expect(worst.body < 1e-12, "body \(worst.body)")
    #expect(worst.eyes < 1e-12, "eyes \(worst.eyes)")
}

/// The flick's pieces meet: coming in ends where full typing begins, and going out begins where full
/// typing is at that moment (the phase is the cat's clock, never restarted).
@Test func theFlicksPiecesMeetWhereOneEndsAndTheNextBegins() {
    for start in [0.0, 3.21, 100.07] {
        let comingIn = CompanionInputMotion.flickIn(from: start)
        let on = CompanionInputMotion.flickOn(from: start + CompanionInputMotion.ease)
        #expect(abs((comingIn.values.last ?? .nan) - on.values[0]) < 1e-9, "in → on at \(start)")
        #expect(comingIn.values[0] == 0)
        // One period of full typing ends where it begins: played again and again, it meets itself.
        #expect(abs(on.values[0] - (on.values.last ?? .nan)) < 1e-9)
        for stop in [start + 1.1, start + 2.75] {
            let out = CompanionInputMotion.flickOut(from: stop, swing: 1)
            #expect(abs(out.values[0] - CompanionInputMotion.flick(at: stop)) < 1e-9, "on → out at \(stop)")
            #expect(abs(out.values.last ?? .nan) < 1e-12)
        }
        // Stopped while still coming in: from as far as the swing got; back while still going out, likewise.
        let early = start + 0.1, swing = CompanionInputMotion.envelope(0.1 / CompanionInputMotion.ease)
        let out = CompanionInputMotion.flickOut(from: early, swing: swing)
        #expect(abs(out.values[0] - CompanionInputMotion.flick(at: early) * swing) < 1e-9)
        let back = CompanionInputMotion.flickIn(from: early, swing: 0.4)
        #expect(abs(back.values[0] - CompanionInputMotion.flick(at: early) * 0.4) < 1e-9)
        #expect(abs((back.values.last ?? .nan) - CompanionInputMotion.flick(at: early + CompanionInputMotion.ease)) < 1e-9)
        #expect(CompanionInputMotion.level(from: 0.4, rising: true, elapsed: 0) == 0.4)
        #expect(CompanionInputMotion.level(from: 0.4, rising: false, elapsed: 0) == 0.4)
    }
}

@Test func theEyesMoveOnlyPastTheStepAndWatchTheKeyboardWhileTyping() {
    #expect(!CompanionInputMotion.moved(from: (0.2, 0.3), to: (0.2 + BotModel.lookStep / 2, 0.3)))
    #expect(CompanionInputMotion.moved(from: (0.2, 0.3), to: (0.2, 0.3 + BotModel.lookStep * 2)))
    let keyboard = CompanionInputMotion.look(dx: 500, dy: 500, typing: true)
    #expect(keyboard.x == CompanionMotion.keyboardLook.x && keyboard.y == CompanionMotion.keyboardLook.y)
    let pointer = CompanionInputMotion.look(dx: 500, dy: 0, typing: false)
    #expect(abs(pointer.x - 1) < 1e-12 && pointer.y == 0)
    #expect(CompanionInputMotion.typing(secondsSinceKey: 1.9) && !CompanionInputMotion.typing(secondsSinceKey: 2.0))
    let offset = CompanionInputMotion.eyeOffset((1, -1), side: 90)
    #expect(abs(offset.x - 90 * 0.8 * 0.06) < 1e-12 && abs(offset.y + 90 * 0.8 * 0.05) < 1e-12)
}
