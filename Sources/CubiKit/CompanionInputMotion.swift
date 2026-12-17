import Foundation

/// Cubi Cat watching the user (CompanionMotion.idle's `typing`, CompanionMotion.look): where its eyes
/// go, whether the user is typing, and what typing does to it — its tail flicking, its eyes narrowed and
/// its body a little down — as the app's layers play them. Pure; times are seconds since the cat was born.
public enum CompanionInputMotion {
    /// Typing comes in and goes out over this long: the flick's swing, the squint, the sink.
    public static let ease = 0.4
    /// The eyes move to a new place over this long.
    public static let lookLength = 0.15
    /// At full typing the open eyes are this much narrower, and the body this much of the canvas lower
    /// (CompanionMotion.idle: eyeOpen 1 − 0.3·typing, bodyDY 0.03·typing).
    public static let squint = 0.3
    public static let sink = 0.03
    /// Samples a second along the flick's keyframes.
    public static let fps = 30.0

    /// A key pressed within CompanionMotion.typingHold seconds: the user is typing (which key is never known).
    public static func typing(secondsSinceKey: Double) -> Bool { secondsSinceKey < CompanionMotion.typingHold }

    /// Where the eyes go: toward the pointer, `dx`, `dy` points from the eyes (AppKit's, y up), or down at
    /// the keyboard while the user types.
    public static func look(dx: Double, dy: Double, typing: Bool) -> (x: Double, y: Double) {
        typing ? CompanionMotion.keyboardLook : CompanionMotion.look(dx: dx, dy: dy)
    }

    /// Far enough from where the eyes are to move them (BotModel.lookStep, as the island's robots).
    public static func moved(from a: (x: Double, y: Double), to b: (x: Double, y: Double)) -> Bool {
        abs(b.x - a.x) >= BotModel.lookStep || abs(b.y - a.y) >= BotModel.lookStep
    }

    /// The eyes' offset in points for `look`, x right and y up, in a cat `side` points across at rest
    /// (BotPainter.drawEyes: lookX × 0.06 of the body's width, lookY × 0.05 of its height, the body 0.8 of side).
    public static func eyeOffset(_ look: (x: Double, y: Double), side: Double) -> (x: Double, y: Double) {
        (look.x * side * 0.8 * 0.06, look.y * side * 0.8 * 0.05)
    }

    /// The tail's flick at `t` at full typing (radians on top of the rest, clockwise on screen).
    public static func flick(at t: Double) -> Double {
        sin(t * 2 * .pi / CompanionMotion.flickPeriod) * CompanionMotion.flickSwing
    }

    /// 0 to 1 and no further, eased at both ends.
    public static func envelope(_ u: Double) -> Double {
        let x = min(1, max(0, u))
        return x * x * (3 - 2 * x)
    }

    /// The open eyes' height: the squint (their parent layer) times the blink (their own), as
    /// CompanionMotion.idle multiplies eyeOpen by both.
    public static func eyes(squint: Double, blink: Double) -> Double { squint * blink }

    /// The squint's scale at typing `w` (0 to 1).
    public static func squintScale(typing w: Double) -> Double { 1 - squint * w }

    /// The flick from `start` for `length` seconds, its swing times `amplitude(t)`: keyframe times and values.
    public static func flickKeyframes(from start: Double, length: Double, amplitude: (Double) -> Double) -> (times: [Double], values: [Double]) {
        let n = max(2, Int((length * fps).rounded(.up)) + 1)
        let times = (0..<n).map { start + length * Double($0) / Double(n - 1) }
        return (times, times.map { flick(at: $0) * amplitude($0) })
    }

    /// How far typing has got (0 to 1), `elapsed` seconds after it began to rise to 1, or to fall to 0,
    /// from `from`: the swing, the squint and the sink all follow it.
    public static func level(from: Double, rising: Bool, elapsed: Double) -> Double {
        let e = envelope(elapsed / ease)
        return rising ? from + (1 - from) * e : from * (1 - e)
    }

    /// Typing coming in from `start`, its swing then `from` of full (more than 0 when it comes back while
    /// still going out): rising to full over `ease`.
    public static func flickIn(from start: Double, swing from: Double = 0) -> (times: [Double], values: [Double]) {
        flickKeyframes(from: start, length: ease) { level(from: from, rising: true, elapsed: $0 - start) }
    }

    /// Typing at full from `start`: one period of the flick, played again and again.
    public static func flickOn(from start: Double) -> (times: [Double], values: [Double]) {
        flickKeyframes(from: start, length: CompanionMotion.flickPeriod) { _ in 1 }
    }

    /// Typing going out from `start`, its swing then `from` of full (less when it stops while still
    /// coming in): falling to 0 over `ease`.
    public static func flickOut(from start: Double, swing from: Double) -> (times: [Double], values: [Double]) {
        flickKeyframes(from: start, length: ease) { level(from: from, rising: false, elapsed: $0 - start) }
    }
}
