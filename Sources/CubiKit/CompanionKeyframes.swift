import Foundation

/// Cubi Cat at rest as a few Core Animation layers (the app's CompanionLayers): when each of
/// CompanionMotion.idle's motions starts, how long it lasts, and what it adds to each layer meanwhile.
/// Between motions nothing moves, so nothing is animated. Times are seconds since the cat was born.
public enum CompanionKeyframes {
    public enum Motion: String, CaseIterable, Sendable {
        case sway, blink, stretch
    }

    /// Samples a second along the sway and the stretch: CompanionMotion's rest frame rate.
    public static let fps = 15.0

    /// The pose the layers are drawn in once: between blinks, before any sway or stretch.
    public static let rest = CompanionMotion.idle(at: 0.5, reduceMotion: false)

    /// The open eyes never scale below this much of their height: a layer squashed to nothing has
    /// nothing to show (the drawn eyes are this thin at their thinnest).
    public static var eyeFloor: Double { 0.03 / rest.eyeHeight }

    /// The layers' values at `t`, against `rest`.
    public struct Values: Equatable, Sendable {
        /// Radians on top of the rest's, clockwise on screen (BotPainter's direction).
        public var tail: Double
        /// The open eyes' height, 1 at rest.
        public var eyeScaleY: Double
        /// Closed-arc eyes instead of the open ones.
        public var arc: Bool
        public var scaleX: Double, scaleY: Double, bodyDY: Double
    }

    /// CompanionMotion.idle at `t` as the layers show it: what an offline picture sets them to.
    public static func values(at t: Double) -> Values {
        let p = CompanionMotion.idle(at: t, reduceMotion: false)
        return Values(tail: (p.cat?.tail ?? 0) - (rest.cat?.tail ?? 0),
                      eyeScaleY: max(eyeFloor, p.eyeOpen),
                      arc: p.eyeShape == .closedArc,
                      scaleX: p.scaleX, scaleY: p.scaleY, bodyDY: p.bodyDY)
    }

    /// The stretch's amount at `t`, 0 to 1 and back (CompanionMotion.idle's), 0 outside it.
    public static func stretchAmount(at t: Double) -> Double {
        let x = t.truncatingRemainder(dividingBy: CompanionMotion.stretchEvery) - CompanionMotion.stretchAt
        guard x >= 0, x < CompanionMotion.stretchLength else { return 0 }
        return sin(x / CompanionMotion.stretchLength * .pi)
    }

    /// The motion's first start at or after `t`, and how long it lasts.
    public static func next(_ m: Motion, after t: Double) -> (start: Double, length: Double) {
        func next(every: Double, at: Double) -> Double {
            max(0, ((t - at) / every).rounded(.up)) * every + at
        }
        switch m {
        case .sway: return (next(every: CompanionMotion.swayEvery, at: CompanionMotion.swayAt), CompanionMotion.tailPeriod)
        case .blink: return (next(every: CompanionMotion.blinkEvery, at: 0), CompanionMotion.blinkLength)
        case .stretch: return (next(every: CompanionMotion.stretchEvery, at: CompanionMotion.stretchAt), CompanionMotion.stretchLength)
        }
    }

    /// The one after a motion that started at `start`: from its end, or from `now` when that is later.
    /// A timer that was late (the Mac slept: Dispatch's clock stops, `born`'s does not) is followed by
    /// one motion, never by every one it missed.
    public static func following(_ m: Motion, start: Double, length: Double, now: Double) -> (start: Double, length: Double) {
        next(m, after: max(now, start + length))
    }

    /// One motion's keyframes. A track a motion does not move is empty.
    public struct Keyframes: Equatable, Sendable {
        public var motion: Motion
        public var start: Double
        public var length: Double
        /// From `start` to `start + length`, rising.
        public var times: [Double]
        /// This motion's share of the tail's turn (Values.tail), added to the other motions'.
        public var tail: [Double] = []
        /// Added to the open eyes' height.
        public var eyeScaleY: [Double] = []
        /// The whole cat, as they are (the stretch is the only motion that moves it).
        public var scaleX: [Double] = [], scaleY: [Double] = [], bodyDY: [Double] = []
        /// Closed-arc eyes, each held from its time to the next.
        public var arc: [Bool] = []
    }

    /// What `m` from `start` adds to the layers, linear between the times. The sway and the stretch
    /// are sampled `fps` a second; the blink is a few straight lines, so its corners are the times and
    /// nothing is lost between them. A sway and a stretch that overlap share the tail as
    /// CompanionMotion.idle adds them: the stretch's is 0.5·s, the sway's the rest.
    public static func keyframes(_ m: Motion, start: Double, length: Double) -> Keyframes {
        switch m {
        case .blink:
            // 0.06 + 0.94·|1 − 2u| (CompanionMotion.idle), floored at eyeFloor: corners at the middle and
            // where it meets the floor.
            let d = max(0, (eyeFloor - 0.06) / 0.94)
            let us = d > 0 ? [0, (1 - d) / 2, 0.5, (1 + d) / 2, 1] : [0, 0.5, 1]
            let times = us.map { start + length * $0 }
            let restScale = values(at: 0.5).eyeScaleY
            return Keyframes(motion: m, start: start, length: length, times: times,
                             eyeScaleY: us.map { max(eyeFloor, 0.06 + 0.94 * abs(1 - 2 * $0)) - restScale })
        case .sway, .stretch:
            let n = max(2, Int((length * fps).rounded(.up)) + 1)
            let times = (0..<n).map { start + length * Double($0) / Double(n - 1) }
            if m == .sway {
                return Keyframes(motion: m, start: start, length: length, times: times,
                                 tail: times.map { values(at: $0).tail - 0.5 * stretchAmount(at: $0) })
            }
            let v = times.map(values(at:))
            return Keyframes(motion: m, start: start, length: length, times: times,
                             tail: times.map { 0.5 * stretchAmount(at: $0) },
                             scaleX: v.map(\.scaleX), scaleY: v.map(\.scaleY), bodyDY: v.map(\.bodyDY), arc: v.map(\.arc))
        }
    }
}
