import Foundation

/// The face (做鬼臉, a service's `face`): Cubi Cat puffs up, tips its head to the left, opens wide and
/// lets a short rainbow fall straight down to a puddle at its feet, then shuts its mouth. Its eyes
/// stay as they are at rest all along: it means it, as a cat would. The rainbow's colours never change: only how far it reaches
/// does, so no spot of the screen flashes. With Reduce Motion: one still, mid-pour.
extension NudgeMotion {
    /// The stream from the mouth to the ground, as fractions of that way.
    public struct Rainbow: Sendable, Equatable {
        /// How far its front has come down, 0 at the mouth, 1 on the ground.
        public var reach = 0.0
        /// How far its back has left the mouth: the stream is the part between `detach` and `reach`.
        public var detach = 0.0
        /// The splash on the ground, 0 none to 1 full.
        public var splash = 0.0
        /// Seconds since it reached the ground: the puddle's edge ripples by it (a movement).
        public var phase = 0.0
        public init() {}
    }

    /// Its parts in seconds; a face given less time than `faceFull` squeezes them all alike.
    public static let faceWindUp = 0.35
    public static let faceOpen = 0.15
    public static let facePour = 0.35
    public static let faceDetach = 0.45
    public static let faceSplash = 0.3
    /// With the stream down it pours at least this long, at most `faceMaxHold`, then rests relieved.
    public static let faceMinHold = 0.4
    public static let faceMaxHold = 2.0
    public static var faceFull: Double { faceWindUp + faceOpen + facePour + faceMinHold + faceDetach }
    /// How far its head tips while it pours, anticlockwise; the mouth tips with it.
    public static let faceTilt = -0.12

    /// The face's time on the card: what the present leaves once the Cubi is in and before it fades.
    public static func faceLength(total: Double, reduceMotion: Bool) -> Double {
        max(0, total - entrance(effect: "face", total: total, reduceMotion: reduceMotion) - fadeLength)
    }

    /// The face at `t` seconds into it, `length` long.
    public static func face(at t: Double, length: Double, reduceMotion: Bool) -> (pose: BotPose, rainbow: Rainbow) {
        var p = BotPose()
        p.cat = CatPose(tail: 0.3, earsBack: 0.4)
        var r = Rainbow()
        guard !reduceMotion else {
            p.tilt = faceTilt
            p.mouthOpen = 1
            r.reach = 1
            r.splash = 1
            return (p, r)
        }
        let k = min(1, max(0, length) / faceFull)
        let windUp = faceWindUp * k, open = faceOpen * k, pour = facePour * k, detach = faceDetach * k
        let hold = min(faceMaxHold, max(faceMinHold * k, length - windUp - open - pour - detach))
        let opened = windUp + open, down = opened + pour, leaving = down + hold, done = leaving + detach
        let t = max(0, t)

        // Nothing jumps: the cheeks puff up over the wind-up and let go as the mouth opens; ears, tail
        // and head go over the wind-up and come back as the stream leaves; it leans in as it opens
        // and back as it shuts. It starts and ends as Cubi Cat at rest.
        let opening = min(1, max(0, t - windUp) / max(open, .ulpOfOne))
        let leaves = min(1, max(0, t - leaving) / max(detach, .ulpOfOne))
        let puff = t < windUp ? ease(t / windUp) : 1 - opening
        let tense = t < windUp ? ease(t / windUp) : 1 - leaves
        p.scaleX = 1 + 0.1 * puff
        p.scaleY = 1 - 0.06 * puff
        p.cat = CatPose(tail: 0.3 * tense, earsBack: 0.4 * tense)
        p.tilt = faceTilt * tense
        if t < windUp {
            // A tremble that comes and goes.
            let s = t / windUp
            p.bodyDX = sin(t * 2 * .pi * 8) * 0.04 * s * (1 - s)
            return (p, r)
        }
        if t >= done {
            r.reach = 1
            r.detach = 1
            r.splash = 1
            r.phase = t - down
            return (p, r)
        }
        p.mouthOpen = opening
        p.bodyDY = -0.02 * opening * (1 - leaves)
        if t >= opened {
            r.reach = t < down ? ease(min(1, (t - opened) / max(pour, .ulpOfOne))) : 1
        }
        if t >= down {
            r.phase = t - down
            r.splash = min(1, r.phase / max(faceSplash * k, .ulpOfOne))
            // Heaving, twice a second: a movement, settling as the stream leaves.
            p.scaleY += 0.03 * sin(r.phase * 2 * .pi * 2) * (1 - leaves)
        }
        if t >= leaving {
            r.detach = leaves * leaves
            p.mouthOpen = max(0, 1 - leaves * 2)
        }
        return (p, r)
    }

    private static func ease(_ u: Double) -> Double { 1 - (1 - u) * (1 - u) }
}
