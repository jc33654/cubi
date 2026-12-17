import AppKit
import QuartzCore
import CubiKit

/// Cubi Cat watching the user, on its layers (CompanionInputMotion): its eyes go to the pointer, or down
/// at the keyboard while the user types; typing flicks its tail, narrows its eyes and sinks its body a
/// little. Held by the cat's Pet and told what the pointer and the keyboard are on each of its checks;
/// it adds animations only when something changes: the eyes' target moving past BotModel.lookStep, or
/// typing starting or stopping. Whether the user types is only how long since a key was pressed, anywhere
/// on the system (see secondsSinceKey): never which key, nothing kept or sent.
@MainActor
final class CompanionInput {
    enum Event: Equatable { case look, typingStarted, typingStopped }

    /// Seconds since a key was last pressed, anywhere on the system: the system's; a test's own. Measured
    /// 12-17 with a scratch probe (its own bundle id, launched by LaunchServices, no Input Monitoring), not
    /// with Cubi itself: the call asks tccd once (kTCCServiceListenEvent, preflight=yes: asks, never prompts),
    /// which an AppKit app already does as NSApplication starts, so no further request is made; without the
    /// permission it still gives the real seconds; the Input Monitoring list stayed empty.
    var secondsSinceKey: () -> Double = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) }
    /// Each change as it is played: for a test or a probe that counts them.
    var onInput: ((Event) -> Void)?

    /// What the layers show now; nil, not known (the cat was stopped, held or shown again, or Reduce
    /// Motion changed): the next check sets them from what the pointer and the keyboard are then.
    private(set) var typing: Bool?
    private(set) var look: (x: Double, y: Double)?
    /// Typing's last change: from how far, up or down, and when (the cat's clock); how far it has got
    /// is where the next change starts from. At rest: 0, long since.
    private var change: (from: Double, rising: Bool, at: Double) = (0, false, -.infinity)
    private var looks = 0

    /// Not known any more: the layers were put back at rest (CompanionLayers.resetInput).
    func forget() {
        typing = nil
        look = nil
        change = (0, false, -.infinity)
    }

    private func level(at now: Double) -> Double {
        CompanionInputMotion.level(from: change.from, rising: change.rising, elapsed: now - change.at)
    }

    /// One check: the pointer `dx`, `dy` points from the eyes (y up), at `now` on the cat's clock.
    func tick(_ layers: CompanionLayers, dx: Double, dy: Double, now: Double) {
        let typingNow = CompanionInputMotion.typing(secondsSinceKey: secondsSinceKey())
        if typingNow != typing {
            if typingNow {
                startTyping(layers, now: now)
            } else if typing == true {
                stopTyping(layers, now: now)
            }
            typing = typingNow
        }
        let target = CompanionInputMotion.look(dx: dx, dy: dy, typing: typingNow)
        let from = look ?? (0, 0)
        guard look == nil || CompanionInputMotion.moved(from: from, to: target) else { return }
        look = target
        guard CompanionInputMotion.moved(from: from, to: target) else { return }
        move(layers, from: from, to: target)
    }

    // MARK: - Looking

    /// The eyes' parents set where they now look, and played from where they were: an additive animation
    /// from (old − new) to 0, so one cut short by the next never jumps; each plays out by itself.
    private func move(_ layers: CompanionLayers, from old: (x: Double, y: Double), to new: (x: Double, y: Double)) {
        let side = Double(CompanionLayers.side)
        let a = CompanionInputMotion.eyeOffset(old, side: side), b = CompanionInputMotion.eyeOffset(new, side: side)
        looks += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for eyes in [layers.eyesOpenSquint, layers.eyesArcSquint] {
            eyes.position = CGPoint(x: layers.eyesRest.x + b.x, y: layers.eyesRest.y + b.y)
            eyes.add(settle("position", from: NSValue(point: NSPoint(x: a.x - b.x, y: a.y - b.y)), to: NSValue(point: .zero),
                            length: CompanionInputMotion.lookLength), forKey: "look-\(looks)")
        }
        CATransaction.commit()
        onInput?(.look)
    }

    // MARK: - Typing

    /// Coming in; back while still going out, from as far as it had got down.
    private func startTyping(_ layers: CompanionLayers, now: Double) {
        let swing = level(at: now)
        removeTyping(layers)
        change = (swing, true, now)
        let ease = CompanionInputMotion.ease
        let layerNow = layers.stage.convertTime(CACurrentMediaTime(), from: nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layers.tail.add(flick(CompanionInputMotion.flickIn(from: now, swing: swing), from: now, length: ease), forKey: "typing-flick-in")
        let on = flick(CompanionInputMotion.flickOn(from: now + ease), from: now + ease, length: CompanionMotion.flickPeriod)
        on.beginTime = layerNow + ease
        on.repeatCount = .infinity
        layers.tail.add(on, forKey: "typing-flick")
        set(layers, typing: 1, from: swing, length: ease)
        CATransaction.commit()
        onInput?(.typingStarted)
    }

    /// Going out; stopped while still coming in, from as far as it had got up.
    private func stopTyping(_ layers: CompanionLayers, now: Double) {
        let ease = CompanionInputMotion.ease
        let swing = level(at: now)
        removeTyping(layers)
        change = (swing, false, now)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layers.tail.add(flick(CompanionInputMotion.flickOut(from: now, swing: swing), from: now, length: ease), forKey: "typing-flick-out")
        set(layers, typing: 0, from: swing, length: ease)
        CATransaction.commit()
        onInput?(.typingStopped)
    }

    /// The squint and the sink set to typing `w`, played from typing `old`.
    private func set(_ layers: CompanionLayers, typing w: Double, from old: Double, length: Double) {
        let squint = CompanionInputMotion.squintScale(typing: w), was = CompanionInputMotion.squintScale(typing: old)
        layers.eyesOpenSquint.setValue(squint, forKeyPath: "transform.scale.y")
        layers.eyesOpenSquint.add(ramp("transform.scale.y", from: was - squint, length: length), forKey: "typing-squint")
        // The body down by `sink` of the canvas: the container's position (y up), not its transform (the stretch's).
        let down = CompanionInputMotion.sink * Double(CompanionLayers.side)
        layers.container.position.y = layers.containerRest.y - down * w
        layers.container.add(ramp("position.y", from: down * (w - old), length: length), forKey: "typing-sink")
    }

    private func removeTyping(_ layers: CompanionLayers) {
        for key in ["typing-flick-in", "typing-flick", "typing-flick-out"] { layers.tail.removeAnimation(forKey: key) }
        layers.eyesOpenSquint.removeAnimation(forKey: "typing-squint")
        layers.container.removeAnimation(forKey: "typing-sink")
    }

    /// The tail's flick as an additive animation of its turn (Core Animation's z is counter-clockwise).
    private func flick(_ k: (times: [Double], values: [Double]), from start: Double, length: Double) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        a.values = k.values.map { -$0 }
        a.keyTimes = k.times.map { NSNumber(value: ($0 - start) / length) }
        a.duration = length
        a.isAdditive = true
        a.calculationMode = .linear
        return a
    }

    /// An additive offset from `from` to 0 along CompanionInputMotion.envelope, the curve the flick's
    /// swing follows: where a squint or a sink cut short got to is the swing's own.
    private func ramp(_ path: String, from: Double, length: Double) -> CAKeyframeAnimation {
        let n = max(2, Int((length * CompanionInputMotion.fps).rounded(.up)) + 1)
        let a = CAKeyframeAnimation(keyPath: path)
        a.values = (0..<n).map { from * (1 - CompanionInputMotion.envelope(Double($0) / Double(n - 1))) }
        a.keyTimes = (0..<n).map { NSNumber(value: Double($0) / Double(n - 1)) }
        a.duration = length
        a.isAdditive = true
        a.calculationMode = .linear
        return a
    }

    private func settle(_ path: String, from: Any, to: Any, length: Double) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: path)
        a.fromValue = from
        a.toValue = to
        a.duration = length
        a.isAdditive = true
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return a
    }
}
