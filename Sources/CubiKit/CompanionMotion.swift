import Foundation

/// Cubi Cat staying on the desktop (a service's `companion`): how it rests, and how it takes a
/// `present`'s effect itself. Pure, as NudgeMotion; times in seconds. Slow on purpose: something that
/// stays on screen all day must not pull at the eye. With Reduce Motion it never moves.
public enum CompanionMotion {
    /// The tail sways once in this long.
    public static let tailPeriod = 3.6
    public static let blinkEvery = 4.2
    public static let blinkLength = 0.2
    /// A stretch now and then: this long, every `stretchEvery`, starting `stretchAt` into each.
    public static let stretchEvery = 14.0
    public static let stretchAt = 8.0
    public static let stretchLength = 1.6
    /// The face a companion makes is this long (the card's depends on the present's seconds).
    public static let faceLength = 2.5
    /// While the user types (a key pressed within `typingHold` seconds; which key is never known)
    /// it watches the keyboard: its head down a little, its eyes narrowed, its tail flicking this
    /// fast and far besides its sway.
    public static let typingHold = 2.0
    public static let flickPeriod = 0.7
    public static let flickSwing = 0.35
    /// Watching the keyboard: its eyes down, as far as they go.
    public static let keyboardLook = (x: 0.0, y: -1.0)
    /// Its eyes follow the pointer anywhere on the screen, turned all the way once it is this many
    /// points away from them, less nearer, straight ahead on them.
    public static let lookReach = 150.0

    /// Where it looks (BotPose.lookX, lookY: -1 to 1, y up) for the pointer `dx`, `dy` points from
    /// its eyes (AppKit's screen coordinates, y up).
    public static func look(dx: Double, dy: Double) -> (x: Double, y: Double) {
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance >= 1 else { return (0, 0) }
        let s = min(1, distance / lookReach) / distance
        return (dx * s, dy * s)
    }

    /// How the tail sways at rest: all the time, once (`tailPeriod` long) every `swayEvery` starting
    /// `swayAt` into each, still between (nothing is drawn then), or never.
    public enum Sway: Sendable { case always, sometimes, never }
    public static let swayEvery = 10.0
    public static let swayAt = 2.0

    /// `typing`: 0 to 1, how much the user is typing (CompanionMotion.typingHold), eased in and out
    /// by the caller so nothing jumps: the head down, the eyes narrowed, the tail flicking.
    public static func idle(at t: Double, reduceMotion: Bool, typing: Double = 0, sway: Sway = .sometimes) -> BotPose {
        var p = BotPose()
        // A little out from the body, so the tail never hides behind it; swaying about there.
        p.cat = CatPose(tail: 0.15)
        guard !reduceMotion else { return p }
        let t = max(0, t), typing = min(1, max(0, typing))
        p.cat?.tail += sin(t * 2 * .pi / tailPeriod) * 0.2 * swaying(at: t, sway)
            + sin(t * 2 * .pi / flickPeriod) * flickSwing * typing
        p.bodyDY = 0.03 * typing
        p.eyeOpen = 1 - 0.3 * typing
        let blink = t.truncatingRemainder(dividingBy: blinkEvery)
        if blink < blinkLength {
            let u = blink / blinkLength
            p.eyeOpen *= 0.06 + 0.94 * abs(1 - 2 * u)
        }
        let stretch = t.truncatingRemainder(dividingBy: stretchEvery) - stretchAt
        if stretch >= 0, stretch < stretchLength {
            let s = sin(stretch / stretchLength * .pi)
            p.scaleY = 1 + 0.1 * s
            p.scaleX = 1 - 0.06 * s
            p.bodyDY += -0.03 * s
            if s > 0.3 { p.eyeShape = .closedArc }
            p.cat?.tail += 0.5 * s
        }
        return p
    }

    /// How much the tail sways now: all the time, or once in each `swayEvery`, easing in and out.
    static func swaying(at t: Double, _ sway: Sway) -> Double {
        switch sway {
        case .always: return 1
        case .never: return 0
        case .sometimes: break
        }
        let u = (t.truncatingRemainder(dividingBy: swayEvery) - swayAt) / tailPeriod
        return u >= 0 && u < 1 ? sin(u * .pi) : 0
    }

    /// Startled ears and tail come back over this long once the zap or the shake is over.
    public static let settleLength = 0.3

    /// The companion taking `effect` at `t` seconds into it, `length` long for the face: the card's
    /// pose with ears and tail.
    public static func react(effect: String, at t: Double, length: Double = faceLength,
                             reduceMotion: Bool) -> (pose: BotPose, rainbow: NudgeMotion.Rainbow) {
        if effect == "face" { return NudgeMotion.face(at: t, length: length, reduceMotion: reduceMotion) }
        var p = NudgeMotion.pose(effect: effect, at: t, reduceMotion: reduceMotion)
        // Ears and tail are the expression, so they hold still with Reduce Motion too; otherwise
        // they come back up over `settleLength`.
        func startled(_ cat: CatPose, for length: Double) -> CatPose {
            let back = reduceMotion ? (t < length ? 0 : 1) : min(1, max(0, t - length) / settleLength)
            return CatPose(tail: cat.tail * (1 - back), earsBack: cat.earsBack * (1 - back))
        }
        switch effect {
        case "zap": p.cat = startled(CatPose(tail: 0.6, earsBack: 1), for: NudgeMotion.zapLength)
        case "shake": p.cat = startled(CatPose(tail: 0.45, earsBack: 0.7), for: NudgeMotion.shakeLength)
        default: p.cat = CatPose(tail: 0.2, earsBack: 0)
        }
        return (p, NudgeMotion.Rainbow())
    }

    // MARK: - Resting, then taking a present

    /// A present the companion takes: its effect, when it starts on the companion's own clock (the
    /// seconds since it came up), and the present's seconds.
    public struct Reaction: Sendable, Equatable {
        public let effect: String
        public let start: Double
        public let length: Double

        public init(effect: String, start: Double, length: Double) {
            self.effect = effect
            self.start = start
            self.length = length
        }
    }

    /// Into a reaction and back out to rest over this long, so nothing jumps where they meet; the
    /// reaction is back at rest when the present's seconds are up.
    public static let blend = 0.25

    /// The companion at `t` on its clock: resting, or taking `reaction`. With Reduce Motion, the
    /// reaction's still frame for its seconds and the resting one around it.
    public static func pose(at t: Double, reaction: Reaction?, reduceMotion: Bool, typing: Double = 0,
                            sway: Sway = .sometimes) -> (pose: BotPose, rainbow: NudgeMotion.Rainbow) {
        let rest = idle(at: t, reduceMotion: reduceMotion, typing: typing, sway: sway)
        guard let reaction, t >= reaction.start, t < reaction.start + reaction.length else { return (rest, NudgeMotion.Rainbow()) }
        let r = t - reaction.start
        let playing = max(0, reaction.length - blend)
        var (acting, rainbow) = react(effect: reaction.effect, at: min(r, playing), length: playing, reduceMotion: reduceMotion)
        guard !reduceMotion else { return (acting, rainbow) }
        let u = min(1, min(r, reaction.length - r) / blend)
        let w = u * u * (3 - 2 * u)
        // What is left on the ground (the face's puddle) shrinks away as it comes back to rest.
        rainbow.splash *= w
        return (mix(rest, acting, w), rainbow)
    }

    /// `a` turned `w` of the way into `b`: every measure in between; the eyes' shape at halfway.
    static func mix(_ a: BotPose, _ b: BotPose, _ w: Double) -> BotPose {
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * w }
        var p = w < 0.5 ? a : b
        p.eyeOpen = m(a.eyeOpen, b.eyeOpen)
        p.eyeWidth = m(a.eyeWidth, b.eyeWidth)
        p.eyeHeight = m(a.eyeHeight, b.eyeHeight)
        p.lookX = m(a.lookX, b.lookX)
        p.lookY = m(a.lookY, b.lookY)
        p.bodyDX = m(a.bodyDX, b.bodyDX)
        p.bodyDY = m(a.bodyDY, b.bodyDY)
        p.scaleX = m(a.scaleX, b.scaleX)
        p.scaleY = m(a.scaleY, b.scaleY)
        p.tilt = m(a.tilt, b.tilt)
        p.sparks = m(a.sparks, b.sparks)
        p.mouthOpen = m(a.mouthOpen, b.mouthOpen)
        let ca = a.cat ?? CatPose(), cb = b.cat ?? CatPose()
        p.cat = CatPose(tail: m(ca.tail, cb.tail), earsBack: m(ca.earsBack, cb.earsBack))
        return p
    }
}
