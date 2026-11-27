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

    public static func idle(at t: Double, reduceMotion: Bool) -> BotPose {
        var p = BotPose()
        // A little out from the body, so the tail never hides behind it; swaying about there.
        p.cat = CatPose(tail: 0.15)
        guard !reduceMotion else { return p }
        let t = max(0, t)
        p.cat?.tail += sin(t * 2 * .pi / tailPeriod) * 0.2
        let blink = t.truncatingRemainder(dividingBy: blinkEvery)
        if blink < blinkLength {
            let u = blink / blinkLength
            p.eyeOpen = 0.06 + 0.94 * abs(1 - 2 * u)
        }
        let stretch = t.truncatingRemainder(dividingBy: stretchEvery) - stretchAt
        if stretch >= 0, stretch < stretchLength {
            let s = sin(stretch / stretchLength * .pi)
            p.scaleY = 1 + 0.1 * s
            p.scaleX = 1 - 0.06 * s
            p.bodyDY = -0.03 * s
            if s > 0.3 { p.eyeShape = .closedArc }
            p.cat?.tail += 0.5 * s
        }
        return p
    }

    /// The companion taking `effect` at `t` seconds into it: the card's pose with ears and tail.
    public static func react(effect: String, at t: Double, reduceMotion: Bool) -> (pose: BotPose, rainbow: NudgeMotion.Rainbow) {
        if effect == "face" { return NudgeMotion.face(at: t, length: faceLength, reduceMotion: reduceMotion) }
        var p = NudgeMotion.pose(effect: effect, at: t, reduceMotion: reduceMotion)
        // Ears and tail are the expression, so they hold still with Reduce Motion too.
        switch effect {
        case "zap": p.cat = t < NudgeMotion.zapLength ? CatPose(tail: 0.6, earsBack: 1) : CatPose()
        case "shake": p.cat = t < NudgeMotion.shakeLength ? CatPose(tail: 0.45, earsBack: 0.7) : CatPose()
        default: p.cat = CatPose(tail: 0.2, earsBack: 0)
        }
        return (p, NudgeMotion.Rainbow())
    }
}
