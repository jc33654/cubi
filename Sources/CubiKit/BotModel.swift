// The character's state machine and animation, free of any drawing code so it can be unit tested.
// The app advances it with a fixed step per drawn frame and renders `pose`.

import Foundation

public enum BotState: String, Sendable, CaseIterable, Codable {
    case idle, thinking, working, waiting, error, sleeping, happy, tired
}

public enum EyeShape: Sendable, Equatable {
    case pill, wide, flat, closedArc, happyArc, droop
    /// ✕ ✕: a service's zap (NudgeMotion); the island's robots never take it.
    case cross
}

public enum Badge: Sendable, Equatable {
    case none, dots, exclaim, question, zzz
}

/// Everything the painter needs for one frame. Offsets and sizes are fractions of the body size.
public struct BotPose: Sendable, Equatable {
    public var eyeOpen: Double = 1
    public var eyeWidth: Double = 0.16
    public var eyeHeight: Double = 0.22
    public var eyeShape: EyeShape = .pill
    public var lookX: Double = 0
    public var lookY: Double = 0
    public var bodyDX: Double = 0
    public var bodyDY: Double = 0
    public var scaleX: Double = 1
    public var scaleY: Double = 1
    public var tilt: Double = 0
    public var badge: Badge = .none
    public var badgePhase: Double = 0
    public var sweat: Bool = false
    public var sparks: Double = 0
    public var saturation: Double = 1
    public var pulse: Double = 0
    /// 0 no mouth (every robot on the island), 1 wide open: a service's face (NudgeMotion.face).
    public var mouthOpen: Double = 0
    /// Ears and a tail: Cubi Cat. nil for every other Cubi.
    public var cat: CatPose? = nil

    public init() {}
}

/// Cubi Cat's ears and tail, in radians against where they rest.
public struct CatPose: Sendable, Equatable {
    /// The tail's swing about its root, positive away from the body.
    public var tail: Double
    /// 0 ears up, 1 laid back flat (startled).
    public var earsBack: Double

    public init(tail: Double = 0, earsBack: Double = 0) {
        self.tail = tail
        self.earsBack = earsBack
    }
}

public struct BotModel: Sendable {
    public private(set) var state: BotState = .idle
    /// 0–100 from the status line; drives how tired the tired state looks.
    public var contextPercent: Double = 0
    /// Which badge `waiting` shows: `.exclaim` for approvals, `.question` for questions.
    public var waitingBadge: Badge = .exclaim
    public private(set) var time: Double = 0

    private var blinkStartedAt: Double? = nil
    private var nextBlinkAt: Double = 2.4
    private var impulseAt: Double = -10
    private var lookX: Double = 0
    private var lookY: Double = 0
    private var mouseX: Double = 0
    private var mouseY: Double = 0

    public init() {}

    public mutating func setState(_ new: BotState) {
        guard new != state else { return }
        state = new
        impulseAt = time
    }

    /// Where the pointer is relative to the character, each in -1…1. True, and taken, when that
    /// moves where the eyes are going (on either axis) by at least `lookStep`: only then is there
    /// anything new to draw (the island asks up to 60 times a second whether the pointer moved or
    /// not, and while thinking or asleep the eyes look the same way wherever it is). A smaller move
    /// is not taken, so many small ones add up to a step; a pointer not taken while the eyes did not
    /// follow it is taken on the first ask after they do (the island keeps asking).
    @discardableResult
    public mutating func setMouseLook(x: Double, y: Double) -> Bool {
        var next = self
        next.mouseX = max(-1, min(1, x))
        next.mouseY = max(-1, min(1, y))
        let (ax, ay) = lookTarget, (bx, by) = next.lookTarget
        guard abs(bx - ax) >= Self.lookStep || abs(by - ay) >= Self.lookStep else { return false }
        mouseX = next.mouseX
        mouseY = next.mouseY
        return true
    }

    /// Smaller changes of where the eyes look than this are not drawn (a thousandth of their reach is
    /// well under a pixel); once the eyes are this close to where they are going, they are there.
    public static let lookStep = 0.001

    /// Advances the clock. `random` returns a value in 0..<1 and is injected so tests are deterministic.
    public mutating func update(dt: Double, random: () -> Double) {
        time += dt
        advanceBlink(random: random)
        let (tx, ty) = lookTarget
        let k = 1 - pow(0.0008, dt)
        lookX += (tx - lookX) * k
        lookY += (ty - lookY) * k
        if abs(tx - lookX) < Self.lookStep && abs(ty - lookY) < Self.lookStep {
            lookX = tx
            lookY = ty
        }
    }

    // MARK: - When it needs drawing

    /// Whether its pose changes from one moment to the next now: the states that keep moving
    /// (thinking's dots, working, waiting's bounce, sleeping's breath, tired past 90 %), a
    /// happy or error moment still playing, a blink, or eyes still on their way. When not, every
    /// frame would be the same as the last one until `nextChange` (a blink that is due starts on the
    /// first step past it: the clock steps every robot before it asks).
    public var moving: Bool {
        switch state {
        case .thinking, .working, .waiting, .sleeping: return true
        case .tired where contextPercent >= 90: return true
        case .happy where time - impulseAt < Self.happyLength: return true
        case .error where time - impulseAt < Self.errorLength: return true
        default: break
        }
        let (tx, ty) = lookTarget
        return blinkStartedAt != nil || tx != lookX || ty != lookY
    }

    /// When (on its clock) it next starts moving by itself, standing still now: its next blink;
    /// infinity for none (happy, or still moving).
    public var nextChange: Double {
        guard !moving, blinks else { return moving ? time : .infinity }
        return nextBlinkAt
    }

    /// How long the happy and the error moments play (`pose`), from the state change.
    public static let happyLength = 0.8
    public static let errorLength = 0.5

    private var blinks: Bool { state != .sleeping && state != .happy }

    private var lookTarget: (Double, Double) {
        switch state {
        case .thinking: return (0.55, 0.55)
        case .sleeping: return (0, -0.6)
        case .tired:    return (mouseX * 0.3, -0.4)
        default:        return (mouseX, mouseY)
        }
    }

    private mutating func advanceBlink(random: () -> Double) {
        if !blinks {
            blinkStartedAt = nil
            nextBlinkAt = time + 1
            return
        }
        if let started = blinkStartedAt {
            if time - started >= 0.2 {
                blinkStartedAt = nil
                // A second quick blink now and then reads as alive rather than mechanical.
                nextBlinkAt = time + (random() < 0.22 ? 0.23 : 2.2 + random() * 3.2)
            }
        } else if time >= nextBlinkAt {
            blinkStartedAt = time
        }
    }

    private var blinkOpen: Double {
        guard let started = blinkStartedAt else { return 1 }
        let elapsed = time - started
        if elapsed < 0.07 { return 1 - (elapsed / 0.07) * 0.94 }
        if elapsed < 0.2 { return 0.06 + ((elapsed - 0.07) / 0.13) * 0.94 }
        return 1
    }

    public var pose: BotPose {
        var p = BotPose()
        p.lookX = lookX
        p.lookY = lookY
        p.eyeOpen = blinkOpen
        let since = time - impulseAt
        let t = time

        switch state {
        case .idle:
            break
        case .thinking:
            p.badge = .dots
            p.badgePhase = t
            p.tilt = 0.06
        case .working:
            p.badge = .dots
            p.badgePhase = t * 1.6
            p.bodyDY = sin(t * 6) * 0.015
        case .waiting:
            p.eyeShape = .wide
            p.eyeHeight = 0.3
            p.badge = waitingBadge
            p.bodyDY = -abs(sin(t * 5.2)) * 0.07
        case .error:
            p.eyeShape = .flat
            p.eyeHeight = 0.08
            if since < Self.errorLength { p.bodyDX = sin(since * 40) * 0.04 * (1 - since / Self.errorLength) }
        case .sleeping:
            p.eyeShape = .closedArc
            p.scaleY = 1 + sin(t * 1.8) * 0.035
            p.badge = .zzz
            p.badgePhase = t
        case .happy:
            p.eyeShape = .happyArc
            if since < 0.5 { p.bodyDY = -sin(since / 0.5 * .pi) * 0.12 }
            p.sparks = max(0, 1 - since / Self.happyLength)
        case .tired:
            let severity = min(1, max(0, (contextPercent - 80) / 20))   // 0 at 80 %, 1 at 100 %
            p.eyeShape = .droop
            p.eyeOpen = blinkOpen * (0.6 - 0.25 * severity)
            p.sweat = true
            p.saturation = 0.65 - 0.2 * severity
            p.tilt = 0.08
            p.bodyDY = 0.03
            if contextPercent >= 90 { p.pulse = 0.5 + 0.5 * sin(t * 4) }
        }
        return p
    }
}
