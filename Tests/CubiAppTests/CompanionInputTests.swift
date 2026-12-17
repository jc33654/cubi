import Testing
import AppKit
import QuartzCore
@testable import cubi
@testable import CubiKit

// CompanionInput on a cat's layers, with the keyboard and the clock of the test's own (no window, no real
// keys): the squint is on the eyes' parent and the blink on the eyes; typing adds its flick once, however
// many checks see it; stopping takes the endless flick off and plays a finite one down to 0; anything that
// stops the cat takes it all off and puts the moved layers back, and the next check after brings it back;
// the eyes move only when their target does, past lookStep; with Reduce Motion nothing is added. Core
// Animation does not run here, so what a test can see is what is on the layers, not what plays out.

@MainActor
private final class Keys {
    var since = 99.0
}

@MainActor
private func rig(at seconds: Double = 50.5) -> (CompanionLayers, CompanionInput, Keys, () -> [CompanionInput.Event]) {
    let born = Date(timeIntervalSinceReferenceDate: 0)
    let layers = CompanionLayers(color: SessionPalette.colors[7], scale: 2, born: born)
    layers.clock = { born.addingTimeInterval(seconds) }
    let input = CompanionInput()
    let keys = Keys()
    input.secondsSinceKey = { keys.since }
    var events: [CompanionInput.Event] = []
    input.onInput = { events.append($0) }
    return (layers, input, keys, { events })
}

@MainActor
private func keys(_ layer: CALayer, _ prefix: String) -> [String] {
    (layer.animationKeys() ?? []).filter { $0.hasPrefix(prefix) }
}

/// Back at rest: no look or typing animation anywhere, the moved layers where they were pinned.
@MainActor
private func atRest(_ layers: CompanionLayers) -> Bool {
    layers.layers.allSatisfy { keys($0, "look").isEmpty && keys($0, "typing").isEmpty }
        && layers.container.position == layers.containerRest
        && layers.eyesOpenSquint.position == layers.eyesRest && layers.eyesArcSquint.position == layers.eyesRest
        && CATransform3DIsIdentity(layers.eyesOpenSquint.transform)
}

/// A keyframe animation's value `u` of the way through (linear, as Core Animation plays these).
private func sample(_ a: CAAnimation?, at u: Double) -> Double {
    guard let k = a as? CAKeyframeAnimation, let v = k.values as? [Double], let t = k.keyTimes?.map(\.doubleValue),
          v.count == t.count, let i = t.lastIndex(where: { $0 <= u }) else { return .nan }
    guard i < t.count - 1 else { return v[i] }
    return v[i] + (v[i + 1] - v[i]) * (u - t[i]) / (t[i + 1] - t[i])
}

/// What typing shows, its finite animations `u` of the way through: the tail's turn (the endless flick
/// left out: it has not begun in the cases below, or is gone), the squint's scale, the container's y.
@MainActor
private func shown(_ layers: CompanionLayers, at u: Double) -> (tail: Double, squint: Double, sink: Double) {
    let tail = ["typing-flick-in", "typing-flick-out"].map { layers.tail.animation(forKey: $0) }.compactMap { $0 }
    let squint = (layers.eyesOpenSquint.value(forKeyPath: "transform.scale.y") as? NSNumber)?.doubleValue ?? .nan
    return (tail.reduce(0) { $0 + sample($1, at: u) },
            squint + sample(layers.eyesOpenSquint.animation(forKey: "typing-squint"), at: u),
            Double(layers.container.position.y) + sample(layers.container.animation(forKey: "typing-sink"), at: u))
}

@MainActor
private func expectMeets(_ a: (tail: Double, squint: Double, sink: Double), _ b: (tail: Double, squint: Double, sink: Double),
                         _ what: String) {
    #expect(abs(a.tail - b.tail) < 1e-9, "\(what) tail \(a.tail) → \(b.tail)")
    #expect(abs(a.squint - b.squint) < 1e-9, "\(what) squint \(a.squint) → \(b.squint)")
    #expect(abs(a.sink - b.sink) < 1e-9, "\(what) sink \(a.sink) → \(b.sink)")
}

@MainActor
@Suite(.serialized)
struct CompanionInputTests {
    @Test func theSquintIsOnTheEyesParentAndTheBlinkOnTheEyes() {
        let (layers, input, k, _) = rig()
        #expect(layers.eyesOpen.superlayer === layers.eyesOpenSquint && layers.eyesArc.superlayer === layers.eyesArcSquint)
        k.since = 0
        input.tick(layers, dx: 0, dy: 0, now: 50.5)
        layers.play(CompanionKeyframes.keyframes(.blink, start: 50.4, length: 0.2))
        #expect(keys(layers.eyesOpenSquint, "typing-squint").count == 1)
        #expect((layers.eyesOpenSquint.value(forKeyPath: "transform.scale.y") as? NSNumber)?.doubleValue == 0.7)
        #expect(keys(layers.eyesOpen, "blink").count == 1)
        // The eyes themselves stay at scale 1: the squint never goes onto them.
        #expect((layers.eyesOpen.value(forKeyPath: "transform.scale.y") as? NSNumber)?.doubleValue == 1)
        #expect(keys(layers.eyesOpen, "typing").isEmpty)
    }

    /// 20 checks while typing: the flick added once (the endless one, and its coming in), one event.
    @Test func typingIsAddedOnceHoweverManyChecksSeeIt() {
        let (layers, input, k, events) = rig()
        k.since = 0.1
        for i in 0..<20 { input.tick(layers, dx: 0, dy: 0, now: 50.5 + 0.05 * Double(i)) }
        #expect(events().filter { $0 == .typingStarted }.count == 1)
        #expect(keys(layers.tail, "typing-flick") .sorted() == ["typing-flick", "typing-flick-in"])
        let on = layers.tail.animation(forKey: "typing-flick") as? CAKeyframeAnimation
        #expect(on?.repeatCount == .infinity && on?.isAdditive == true)
        let comingIn = layers.tail.animation(forKey: "typing-flick-in") as? CAKeyframeAnimation
        // Coming in ends where the endless one begins.
        #expect(abs(((comingIn?.values?.last as? Double) ?? .nan) - ((on?.values?.first as? Double) ?? .nan)) < 1e-9)
        // The sink is on the container's position, not its transform (the stretch's).
        #expect(layers.container.animation(forKey: "typing-sink").map { ($0 as? CAPropertyAnimation)?.keyPath } == "position.y")
        layers.play(CompanionKeyframes.keyframes(.stretch, start: 50, length: 1.6))
        #expect(layers.container.animation(forKey: "typing-sink") != nil && layers.container.animation(forKey: "stretch-50.0") != nil)
    }

    /// Stopped: the endless flick is gone; a finite one goes from where it was to 0, and plays out by itself.
    @Test func stoppingTakesTheEndlessFlickOffAndPlaysAFiniteOneDownToZero() {
        let (layers, input, k, events) = rig()
        k.since = 0
        input.tick(layers, dx: 0, dy: 0, now: 50.5)
        k.since = 5
        input.tick(layers, dx: 0, dy: 0, now: 53.0)
        #expect(events().filter { $0 == .typingStopped }.count == 1)
        #expect(layers.tail.animation(forKey: "typing-flick") == nil && layers.tail.animation(forKey: "typing-flick-in") == nil)
        let out = layers.tail.animation(forKey: "typing-flick-out") as? CAKeyframeAnimation
        #expect(out?.repeatCount == 0 && out?.duration == CompanionInputMotion.ease && out?.isRemovedOnCompletion == true)
        #expect(abs((out?.values?.last as? Double) ?? .nan) < 1e-12)
        // Going out begins where the endless one is at that moment (the sign: Core Animation's z).
        #expect(abs(((out?.values?.first as? Double) ?? .nan) + CompanionInputMotion.flick(at: 53.0)) < 1e-9)
        #expect((layers.eyesOpenSquint.value(forKeyPath: "transform.scale.y") as? NSNumber)?.doubleValue == 1)
        #expect(layers.container.position == layers.containerRest)
    }

    /// Back 0.2 s after stopping (the reviewer's: two seconds' pause, then typing again): coming in starts
    /// where going out had got, the tail's turn, the squint and the sink alike.
    @Test func typingBackWhileGoingOutStartsWhereItHadGot() {
        let (layers, input, k, _) = rig()
        let ease = CompanionInputMotion.ease
        k.since = 0
        input.tick(layers, dx: 0, dy: 0, now: 50.5)
        k.since = 5
        input.tick(layers, dx: 0, dy: 0, now: 53.05)
        let before = shown(layers, at: 0.2 / ease)
        // Half way down, the tail away from its middle (53.2 is a whole number of periods): neither at rest
        // nor at full, so meeting is not by chance.
        #expect(before.squint > 0.71 && before.squint < 0.99 && abs(before.tail) > 1e-3)
        k.since = 0
        input.tick(layers, dx: 0, dy: 0, now: 53.25)
        #expect(layers.tail.animation(forKey: "typing-flick-out") == nil)
        expectMeets(before, shown(layers, at: 0), "back at 53.25")
    }

    /// Stopped 0.1 s after starting: going out starts where coming in had got.
    @Test func stoppedWhileComingInGoesOutFromWhereItHadGot() {
        let (layers, input, k, _) = rig()
        let ease = CompanionInputMotion.ease
        k.since = 0
        input.tick(layers, dx: 0, dy: 0, now: 50.5)
        let before = shown(layers, at: 0.1 / ease)
        #expect(before.squint > 0.71 && before.squint < 0.99 && abs(before.tail) > 1e-3)
        k.since = 5
        input.tick(layers, dx: 0, dy: 0, now: 50.6)
        expectMeets(before, shown(layers, at: 0), "stopped at 50.6")
    }

    /// Forgotten (the layers put back at rest) at full typing: the next typing comes in from rest, not from full.
    @Test func afterForgettingTypingComesInFromRest() {
        let (layers, input, k, _) = rig()
        k.since = 0
        input.tick(layers, dx: 0, dy: 0, now: 50.5)
        layers.stop()
        input.forget()
        input.tick(layers, dx: 0, dy: 0, now: 52.05)
        let rest = shown(layers, at: 0)
        #expect(abs(rest.tail) < 1e-12 && abs(rest.squint - 1) < 1e-12 && abs(rest.sink - Double(layers.containerRest.y)) < 1e-9)
    }

    /// Anything that stops the cat takes it all off and puts the layers back; the input forgets, and the
    /// next check brings typing back once (the reviewer's: without forgetting it never would).
    @Test func stoppedHeldOrShownAgainTheNextCheckBringsTypingBack() throws {
        for stop in ["suspend", "stop", "reaction", "reduce motion", "recolour"] {
            let c = Companions(defaults: nil, showsWindows: false)
            c.ask("p", name: "Plugin", show: true, color: nil)
            let pet = try #require(c.pets["p"])
            var started = 0
            pet.input.onInput = { if $0 == .typingStarted { started += 1 } }
            pet.input.secondsSinceKey = { 0.1 }
            pet.pointer = { CGPoint(x: -100_000, y: 100_000) }
            pet.track()
            #expect(started == 1, "\(stop): before")
            switch stop {
            case "suspend": c.suspend()
            case "stop": pet.layers.stop(); pet.input.forget()
            case "reaction":
                pet.react(to: ServiceProtocol.Present(id: 1, effect: "knock", from: "a", seconds: ServiceProtocol.presentSeconds.lowerBound),
                          bubble: false, confirm: nil)
            case "reduce motion": pet.setReduceMotion(true)
            default: pet.recolor(SessionPalette.colors[2])
            }
            #expect(atRest(pet.layers), "\(stop): not at rest")
            switch stop {
            case "suspend": c.resume()
            case "stop": pet.layers.start()
            case "reaction": pet.reacted()
            case "reduce motion": pet.setReduceMotion(false)
            default: break
            }
            pet.track()
            #expect(started == 2, "\(stop): typing not brought back")
            #expect(keys(pet.layers.tail, "typing-flick").contains("typing-flick"), "\(stop)")
            c.hide("p")
        }
    }

    @Test func theEyesMoveOnlyWhenTheirTargetDoesPastTheStep() {
        let (layers, input, _, events) = rig()
        input.tick(layers, dx: 300, dy: 0, now: 50.5)
        #expect(events() == [.look])
        #expect(keys(layers.eyesOpenSquint, "look").count == 1 && keys(layers.eyesArcSquint, "look").count == 1)
        let offset = CompanionInputMotion.eyeOffset((1, 0), side: Double(CompanionLayers.side))
        #expect(abs(layers.eyesOpenSquint.position.x - (layers.eyesRest.x + offset.x)) < 1e-9)
        // The pointer still: nothing more.
        for _ in 0..<10 { input.tick(layers, dx: 300, dy: 0, now: 50.6) }
        #expect(events() == [.look])
        // Within the step (far away, the look is already all the way): nothing.
        input.tick(layers, dx: 3000, dy: 0, now: 50.7)
        #expect(events() == [.look])
        // Moving: one each time, each from where the last went to (additive, back to 0).
        input.tick(layers, dx: 0, dy: 300, now: 50.8)
        #expect(events() == [.look, .look])
        let move = layers.eyesOpenSquint.animation(forKey: "look-2") as? CABasicAnimation
        #expect(move?.isAdditive == true && (move?.toValue as? NSValue)?.pointValue == .zero)
    }

    /// A pointer creeping by less than the step each check: measured from where the eyes went, not from
    /// the last check, so the creep adds up and they move once it is past the step.
    @Test func aCreepingPointerMovesTheEyesOnceItAddsUpPastTheStep() {
        let (layers, input, _, events) = rig()
        input.tick(layers, dx: 30, dy: 0, now: 50.5)               // look 0.2
        #expect(events() == [.look])
        input.tick(layers, dx: 30.1, dy: 0, now: 50.55)            // 0.00067 from it: not yet
        #expect(events() == [.look])
        input.tick(layers, dx: 30.2, dy: 0, now: 50.6)             // 0.0013 from where the eyes went: moves
        #expect(events() == [.look, .look])
    }

    /// Typing is asleep: a cat's own input never counts as typing, however long it is checked, and adds
    /// nothing of typing (nothing is asked of the system about keys).
    @Test func theDefaultInputNeverCountsAsTyping() throws {
        let c = Companions(defaults: nil, showsWindows: false)
        c.ask("p", name: "Plugin", show: true, color: nil)
        let pet = try #require(c.pets["p"])
        #expect(pet.input.secondsSinceKey() == .infinity)
        #expect(!CompanionInputMotion.typing(secondsSinceKey: pet.input.secondsSinceKey()))
        var events: [CompanionInput.Event] = []
        pet.input.onInput = { events.append($0) }
        pet.pointer = { CGPoint(x: -100_000, y: 100_000) }
        for _ in 0..<5 { pet.track() }
        #expect(pet.input.typing == false && !events.contains(.typingStarted))
        #expect(keys(pet.layers.tail, "typing").isEmpty && keys(pet.layers.container, "typing").isEmpty)
        c.hide("p")
    }

    @Test func withReduceMotionNothingIsAdded() throws {
        let c = Companions(defaults: nil, showsWindows: false)
        c.ask("p", name: "Plugin", show: true, color: nil)
        let pet = try #require(c.pets["p"])
        pet.setReduceMotion(true)
        var events = 0
        pet.input.onInput = { _ in events += 1 }
        pet.input.secondsSinceKey = { 0 }
        pet.pointer = { CGPoint(x: -100_000, y: 100_000) }
        for _ in 0..<5 { pet.track() }
        #expect(events == 0 && atRest(pet.layers))
        c.hide("p")
    }

    @Test func offlineTheMovedLayersAreBackAtRest() {
        let (layers, input, k, _) = rig()
        k.since = 0
        input.tick(layers, dx: 300, dy: 300, now: 50.5)
        #expect(layers.container.position != layers.containerRest)
        layers.set(at: 0.5)
        #expect(layers.container.position == layers.containerRest && layers.eyesOpenSquint.position == layers.eyesRest)
        #expect(CATransform3DIsIdentity(layers.eyesOpenSquint.transform))
    }
}
