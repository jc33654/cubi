import AppKit
import SwiftUI
import QuartzCore
import CubiKit

/// Cubi Cat at rest as a few Core Animation layers. Each part is drawn once (BotPainter.Parts, in the
/// rest pose); what moves is the layers' transforms and opacity, which the render server interpolates
/// from CompanionKeyframes. Nothing runs between motions: each sway, blink and stretch is a short
/// animation added when it starts and gone when it ends. Measured against the SwiftUI cat on screen
/// before it was written (75e2 D-0b, ca2). Nothing shows it yet: the window that will is to come.
@MainActor
final class CompanionLayers {
    /// The cat's canvas in points (the nudge's Cubi, as the offline companion pictures draw it), and the
    /// box its ears and tail reach in (NudgeCubi.catRoom times as large, on the same centre).
    static let side: CGFloat = 72 / 0.8
    static let box = side * NudgeCubi.catRoom

    typealias Motion = CompanionKeyframes.Motion

    /// What is shown and pictured: `render(in:)` leaves out the receiver's own transform, so the
    /// container (which the stretch transforms) sits in this.
    let stage = CALayer()
    /// The whole cat: the stretch's scale and lift, and the cat's one shadow.
    let container = CALayer()
    let tail = CALayer(), ears = CALayer(), body = CALayer(), eyesOpen = CALayer(), eyesArc = CALayer(), face = CALayer()
    var layers: [CALayer] { [container, tail, ears, body, eyesOpen, eyesArc, face] }

    /// When the cat was born: the motions' times count from it, as CompanionMotion.idle's.
    let born: Date
    /// Now (a test sets its own).
    var clock: () -> Date = Date.init
    /// Each motion as it is added (its keyframes, as played): for a probe that counts them.
    var onAdd: ((CompanionKeyframes.Keyframes) -> Void)?
    /// Each motion's timer as it fires: the motion, its start, when it fired (both seconds since `born`)
    /// and whether it was played: for a probe that sees how late the system lets them run.
    var onFire: ((Motion, _ start: Double, _ at: Double, _ played: Bool) -> Void)?
    /// How late a motion is still played, whole and from now (a timer the system held back a little,
    /// as the measured prototype played them); later than this (the Mac slept) it is skipped.
    static let lateLimit = 1.0
    /// How late the system may let a motion's timer fire, to wake it with others. asyncAfter's own was
    /// about 5 % of the wait (0.21 s on 4.2 s: a blink is 0.2 s; measured 12-17); this keeps a sway and a
    /// stretch meant to start together together, and the clock's motions where the layers play them.
    static let leeway: DispatchTimeInterval = .milliseconds(10)

    /// The next of each motion, waiting for its start; none unless `running` and not `suspended`.
    private(set) var pending: [Motion: DispatchSourceTimer] = [:]
    /// When those next ones start.
    private(set) var upcoming: [Motion: Double] = [:]
    /// Shown: between `start()` and `stop()`.
    private(set) var running = false
    /// The screen cannot be seen: between `suspend()` and `resume()`. Apart from `running`, so neither
    /// undoes the other: shown while locked, it starts when unlocked; hidden, unlocking does not start it.
    private(set) var suspended = false

    /// Points, y down as BotPainter draws: the tail's root, the eyes' line, the body's centre.
    private let root: CGPoint, eyeY: CGFloat, centre: CGPoint

    init(color: RGB, scale: CGFloat, born: Date = Date()) {
        self.born = born
        let box = Self.box, side = Self.side
        let restPose = CompanionKeyframes.rest
        let (w, h, cx, cy) = BotPainter.bodyGeometry(restPose, size: CGSize(width: side, height: side))
        let o = (box - side) / 2
        root = CGPoint(x: o + cx + w * 0.36, y: o + cy + h * 0.22)
        eyeY = o + cy - h * 0.04
        centre = CGPoint(x: o + cx, y: o + cy)

        stage.frame = CGRect(x: 0, y: 0, width: box, height: box)
        container.frame = stage.bounds
        stage.addSublayer(container)
        container.shadowColor = NSColor.black.cgColor
        container.shadowOpacity = 0.25
        container.shadowRadius = 6
        container.shadowOffset = CGSize(width: 0, height: -4)   // y up here; NudgeCubi's y: 4 is down
        var arcPose = restPose
        arcPose.eyeShape = .closedArc
        for (layer, parts, pose) in [(tail, BotPainter.Parts.tail, restPose), (ears, .ears, restPose), (body, .body, restPose),
                                     (eyesOpen, .eyes, restPose), (eyesArc, .eyes, arcPose), (face, .face, restPose)] {
            layer.frame = container.bounds
            layer.contentsScale = scale
            layer.contents = Self.image(pose, color: color, parts: parts, scale: scale)
            container.addSublayer(layer)
        }
        eyesArc.opacity = 0
        pin(tail, at: root)
        pin(eyesOpen, at: CGPoint(x: centre.x, y: eyeY))
        pin(eyesArc, at: CGPoint(x: centre.x, y: eyeY))
        pin(container, at: centre)
    }

    /// Turns and scales `layer` about `p` (points, y down), its place unchanged.
    private func pin(_ layer: CALayer, at p: CGPoint) {
        let up = CGPoint(x: p.x, y: Self.box - p.y)
        let b = layer.bounds
        let frame = layer.frame
        layer.anchorPoint = CGPoint(x: up.x / b.width, y: up.y / b.height)
        layer.position = CGPoint(x: frame.minX + up.x, y: frame.minY + up.y)
    }

    private func containerTransform(scaleX: Double, scaleY: Double, bodyDY: Double) -> CATransform3D {
        // bodyDY moves the body down by that much of the canvas; y is up here.
        CATransform3DConcat(CATransform3DMakeScale(scaleX, scaleY, 1), CATransform3DMakeTranslation(0, -CGFloat(bodyDY) * Self.side, 0))
    }

    // MARK: - Offline

    /// The layers set to CompanionMotion.idle at `t`, with no animation: what an offline picture shows.
    func set(at t: Double) {
        let v = CompanionKeyframes.values(at: t)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tail.transform = CATransform3DMakeRotation(-CGFloat(v.tail), 0, 0, 1)   // BotPainter turns clockwise; CA's z is counter-clockwise
        eyesOpen.transform = CATransform3DMakeScale(1, v.eyeScaleY, 1)
        eyesOpen.opacity = v.arc ? 0 : 1
        eyesArc.opacity = v.arc ? 1 : 0
        container.transform = containerTransform(scaleX: v.scaleX, scaleY: v.scaleY, bodyDY: v.bodyDY)
        CATransaction.commit()
    }

    /// One picture of the layers' model values, `box` points square at `scale` (animations are not in it).
    func picture(scale: CGFloat) -> CGImage? {
        let px = Int(Self.box * scale)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        stage.render(in: ctx)
        return ctx.makeImage()
    }

    // MARK: - Live

    /// Seconds since `born`.
    private var now: Double { clock().timeIntervalSince(born) }

    /// Shown: each motion waits for its next start (from when the screen can be seen, if it cannot now);
    /// between them no animation is on any layer. Whatever was waiting is let go first: one chain of
    /// each motion, however often this is called.
    func start() {
        running = true
        scheduleFromNow()
    }

    /// Hidden: nothing waits and nothing plays; the layers are at rest.
    func stop() {
        running = false
        clear()
    }

    /// The screen cannot be seen (locked, asleep): as `stop`, but it goes on where it was shown again.
    func suspend() {
        suspended = true
        clear()
    }

    /// The screen can be seen again: a shown cat's motions from now, none of the ones missed.
    func resume() {
        suspended = false
        scheduleFromNow()
    }

    /// What was waiting let go (a motion playing now plays on); each motion from now when shown and
    /// seen, otherwise nothing waits and nothing plays. A motion under way now by the clock is joined
    /// where it is: the cat shown, or back from a present, in the
    /// middle of a sway looks as CompanionMotion.idle says it does at that moment. One already playing
    /// is replaced by the same, at the same point (an animation's key is its motion and start).
    private func scheduleFromNow() {
        cancelPending()
        guard running, !suspended else { return clear() }
        let at = now
        for m in Motion.allCases {
            let length = CompanionKeyframes.next(m, after: 0).length
            let under = CompanionKeyframes.next(m, after: at - length)
            if under.start < at {
                play(CompanionKeyframes.keyframes(m, start: under.start, length: under.length), from: at - under.start)
            }
            let next = CompanionKeyframes.next(m, after: at)
            schedule(m, start: next.start, length: next.length)
        }
    }

    private func key(_ m: Motion, _ start: Double) -> String { "\(m.rawValue)-\(start)" }

    private func cancelPending() {
        pending.values.forEach { $0.cancel() }
        pending = [:]
        upcoming = [:]
    }

    private func clear() {
        cancelPending()
        layers.forEach { $0.removeAllAnimations() }
    }

    private func schedule(_ m: Motion, start: Double, length: Double) {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + max(0, start - now), leeway: Self.leeway)
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.fire(m, start: start, length: length) }
        }
        pending[m] = timer
        upcoming[m] = start
        timer.resume()
    }

    /// The motion's time came: played whole from now if it is at most `lateLimit` late (a timer the
    /// system held back: even a blink, 0.2 s long, then still shows), skipped if later (the Mac slept);
    /// then the next one waits.
    func fire(_ m: Motion, start: Double, length: Double) {
        guard running, !suspended else { return }
        let at = now
        let played = at - start <= Self.lateLimit
        if played { play(CompanionKeyframes.keyframes(m, start: start, length: length)) }
        onFire?(m, start, at, played)
        let next = CompanionKeyframes.following(m, start: start, length: length, now: at)
        schedule(m, start: next.start, length: next.length)
    }

    /// `k` as animations on the layers it moves, from now (a little late is a little late), or `elapsed`
    /// seconds into it: the tail and the eyes' height added to whatever else moves them, the whole cat
    /// and the eyes' shape as they are.
    func play(_ k: CompanionKeyframes.Keyframes, from elapsed: Double = 0) {
        let keyTimes = k.times.map { NSNumber(value: ($0 - k.start) / k.length) }
        func animation(_ path: String, _ values: [Any], additive: Bool) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath: path)
            a.values = values
            a.keyTimes = keyTimes
            a.duration = k.length
            a.isAdditive = additive
            a.calculationMode = .linear
            a.preferredFrameRateRange = CAFrameRateRange(minimum: Float(CompanionKeyframes.fps), maximum: Float(CompanionKeyframes.fps),
                                                         preferred: Float(CompanionKeyframes.fps))
            if elapsed > 0 { a.beginTime = stage.convertTime(CACurrentMediaTime(), from: nil) - elapsed }
            return a
        }
        let name = key(k.motion, k.start)
        CATransaction.begin()
        if !k.tail.isEmpty { tail.add(animation("transform.rotation.z", k.tail.map { -$0 }, additive: true), forKey: name) }
        if !k.eyeScaleY.isEmpty { eyesOpen.add(animation("transform.scale.y", k.eyeScaleY, additive: true), forKey: name) }
        if !k.scaleX.isEmpty {
            let transforms = k.scaleX.indices.map {
                NSValue(caTransform3D: containerTransform(scaleX: k.scaleX[$0], scaleY: k.scaleY[$0], bodyDY: k.bodyDY[$0]))
            }
            container.add(animation("transform", transforms, additive: false), forKey: name)
        }
        if !k.arc.isEmpty {
            // Held, not blended: one more key time than values (Core Animation's discrete mode).
            func held(_ values: [Double]) -> CAKeyframeAnimation {
                let a = animation("opacity", values, additive: false)
                a.calculationMode = .discrete
                a.keyTimes = keyTimes + [1]
                return a
            }
            eyesOpen.add(held(k.arc.map { $0 ? 0 : 1 }), forKey: "\(name)-open")
            eyesArc.add(held(k.arc.map { $0 ? 1 : 0 }), forKey: "\(name)-arc")
        }
        CATransaction.commit()
        onAdd?(k)
    }

    /// One part drawn in the rest pose as NudgeCubi draws a cat: on a `box` canvas, the body's `side`
    /// canvas in its middle. No shadow: the container has the cat's one.
    private static func image(_ pose: BotPose, color: RGB, parts: BotPainter.Parts, scale: CGFloat) -> CGImage? {
        let box = Self.box, side = Self.side
        let canvas = Canvas { ctx, size in
            ctx.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
            BotPainter.draw(pose, color: color, shape: .circle, in: &ctx, size: CGSize(width: side, height: side), parts: parts)
        }
        .frame(width: box, height: box)
        let renderer = ImageRenderer(content: canvas)
        renderer.scale = scale
        return renderer.cgImage
    }
}
