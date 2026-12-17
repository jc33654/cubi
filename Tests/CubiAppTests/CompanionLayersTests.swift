import Testing
import AppKit
import QuartzCore
@testable import cubi
@testable import CubiKit

// CompanionLayers live: what a motion puts on the layers is CompanionKeyframes' keyframes as they are;
// stopped (hidden) or suspended (the screen unseen), nothing is on any layer and nothing waits; the two
// are apart, so only a cat that is shown and seen moves; resumed, the motions start from now; a timer late
// past its motion's end (the Mac slept) plays nothing and the next one starts after now. The clock is the
// test's own; nothing is shown on screen.

/// A cat whose clock stands at `seconds` after its birth.
@MainActor
private func cat(at seconds: Double) -> CompanionLayers {
    let born = Date(timeIntervalSinceReferenceDate: 0)
    let layers = CompanionLayers(color: RGB(r: 0.95, g: 0.77, b: 0.2), scale: 2, born: born)
    layers.clock = { born.addingTimeInterval(seconds) }
    return layers
}

@MainActor
@Suite(.serialized)
struct CompanionLayersTests {
    @Test func aMotionPutsItsKeyframesOnTheLayersAsTheyAre() throws {
        let layers = cat(at: 22)
        var seen: [CompanionKeyframes.Keyframes] = []
        layers.onAdd = { seen.append($0) }
        let stretch = CompanionKeyframes.keyframes(.stretch, start: 22, length: 1.6)
        layers.play(stretch)
        #expect(seen == [stretch])
        let key = "stretch-22.0"
        let turn = try #require(layers.tail.animation(forKey: key) as? CAKeyframeAnimation)
        #expect(turn.isAdditive && turn.duration == 1.6 && turn.calculationMode == .linear)
        #expect((turn.values as? [Double]) == stretch.tail.map { -$0 })
        #expect(turn.keyTimes?.map(\.doubleValue) == stretch.times.map { ($0 - 22) / 1.6 })
        let whole = try #require(layers.container.animation(forKey: key) as? CAKeyframeAnimation)
        #expect(!whole.isAdditive && whole.values?.count == stretch.times.count)
        let shut = try #require(layers.eyesArc.animation(forKey: "\(key)-arc") as? CAKeyframeAnimation)
        #expect(shut.calculationMode == .discrete)
        #expect(shut.keyTimes?.count == stretch.arc.count + 1)
        #expect((shut.values as? [Double]) == stretch.arc.map { $0 ? 1 : 0 })
        let blink = CompanionKeyframes.keyframes(.blink, start: 4.2, length: 0.2)
        layers.play(blink)
        let squint = try #require(layers.eyesOpen.animation(forKey: "blink-4.2") as? CAKeyframeAnimation)
        #expect(squint.isAdditive && (squint.values as? [Double]) == blink.eyeScaleY)
    }

    @Test func stoppedOrSuspendedNothingIsOnAnyLayerAndNothingWaits() {
        let layers = cat(at: 21.9)
        layers.start()
        #expect(Set(layers.upcoming.keys) == Set(CompanionKeyframes.Motion.allCases))
        layers.play(CompanionKeyframes.keyframes(.stretch, start: 22, length: 1.6))
        layers.play(CompanionKeyframes.keyframes(.sway, start: 22, length: 3.6))
        layers.play(CompanionKeyframes.keyframes(.blink, start: 21, length: 0.2))
        #expect(layers.layers.contains { !($0.animationKeys() ?? []).isEmpty })
        layers.suspend()
        for layer in layers.layers { #expect((layer.animationKeys() ?? []).isEmpty) }
        #expect(layers.upcoming.isEmpty)
        // A timer that fires anyway (it was on its way) plays nothing and waits for nothing.
        layers.fire(.blink, start: 21, length: 0.2)
        #expect(layers.upcoming.isEmpty)
        for layer in layers.layers { #expect((layer.animationKeys() ?? []).isEmpty) }
        // The same once stopped (hidden) instead.
        layers.resume()
        layers.play(CompanionKeyframes.keyframes(.sway, start: 22, length: 3.6))
        layers.stop()
        for layer in layers.layers { #expect((layer.animationKeys() ?? []).isEmpty) }
        #expect(layers.upcoming.isEmpty)
        layers.fire(.blink, start: 21, length: 0.2)
        #expect(layers.upcoming.isEmpty)
    }

    /// Shown while the screen cannot be seen (a: called up while locked): nothing waits until it can be
    /// seen, then each motion from then.
    @Test func shownWhileSuspendedItWaitsForTheScreen() {
        let layers = cat(at: 50)
        layers.suspend()
        layers.start()
        #expect(layers.upcoming.isEmpty && layers.pending.isEmpty)
        layers.resume()
        #expect(Set(layers.upcoming.keys) == Set(CompanionKeyframes.Motion.allCases))
        layers.stop()
    }

    /// Never shown (b): the screen hidden and seen again starts nothing.
    @Test func neverShownTheScreenComingBackStartsNothing() {
        let layers = cat(at: 50)
        layers.suspend()
        layers.resume()
        #expect(layers.upcoming.isEmpty && layers.pending.isEmpty)
    }

    /// Hidden (c): stopped, then the screen hidden and seen again, it stays stopped.
    @Test func hiddenTheScreenComingBackStartsNothing() {
        let layers = cat(at: 50)
        layers.start()
        layers.stop()
        layers.suspend()
        layers.resume()
        #expect(layers.upcoming.isEmpty && layers.pending.isEmpty)
    }

    /// Started twice (shown, hidden, shown): what the first start set waiting is let go, so one of each
    /// motion waits, not two chains adding up.
    @Test func startedTwiceOneOfEachWaits() {
        let layers = cat(at: 100)
        layers.start()
        let first = layers.pending
        layers.start()
        #expect(first.count == CompanionKeyframes.Motion.allCases.count)
        for (m, item) in first {
            #expect(item.isCancelled, "\(m): the first start's is still waiting")
            #expect(layers.pending[m].map { $0 !== item } == true, "\(m)")
        }
        #expect(layers.pending.count == CompanionKeyframes.Motion.allCases.count)
        #expect(layers.pending.values.filter { !$0.isCancelled }.count == CompanionKeyframes.Motion.allCases.count)
        layers.stop()
    }

    @Test func resumedTheMotionsStartFromNow() {
        let layers = cat(at: 1000.123)
        layers.start()
        layers.suspend()
        layers.resume()
        for m in CompanionKeyframes.Motion.allCases {
            let at = layers.upcoming[m] ?? -1
            #expect(at >= 1000.123, "\(m) at \(at)")
            #expect(at == CompanionKeyframes.next(m, after: 1000.123).start, "\(m) at \(at)")
        }
        layers.stop()
    }

    /// The blink that started at 4.2 s comes an hour late: over long ago, so it plays nothing; the next
    /// starts after now, within one period.
    @Test func aTimerAnHourLatePlaysNothingAndTheNextStartsAfterNow() {
        let layers = cat(at: 3600)
        layers.start()
        layers.fire(.blink, start: 4.2, length: 0.2)
        #expect((layers.eyesOpen.animationKeys() ?? []).isEmpty)
        let next = layers.upcoming[.blink] ?? -1
        #expect(next >= 3600 && next < 3600 + CompanionMotion.blinkEvery, "next at \(next)")
        layers.stop()
    }
}
