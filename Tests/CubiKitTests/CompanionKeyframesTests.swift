import Testing
import Foundation
@testable import CubiKit

// CompanionKeyframes: when the cat's motions start (the times written out, not worked out from the same
// constants), that a late timer is followed by one motion only, and that the keyframes, played as Core
// Animation plays them (linear between times, added up, a held value for the eyes' shape), give what
// CompanionMotion.idle gives, for 630 s (the sway's, blink's and stretch's periods all come round).

/// Every motion's keyframes in [0, until], each started on time.
private func schedule(until: Double) -> [CompanionKeyframes.Keyframes] {
    var out: [CompanionKeyframes.Keyframes] = []
    for m in CompanionKeyframes.Motion.allCases {
        var (start, length) = CompanionKeyframes.next(m, after: 0)
        while start <= until {
            out.append(CompanionKeyframes.keyframes(m, start: start, length: length))
            (start, length) = CompanionKeyframes.following(m, start: start, length: length, now: start)
        }
    }
    return out
}

/// A track at `t`, linear between its times, as Core Animation interpolates.
private func linear(_ times: [Double], _ values: [Double], at t: Double) -> Double {
    guard let i = times.indices.dropLast().last(where: { times[$0] <= t }) else { return values[0] }
    let u = (t - times[i]) / (times[i + 1] - times[i])
    return values[i] + (values[i + 1] - values[i]) * min(1, max(0, u))
}

/// A held track at `t`: the value of the last time at or before it.
private func held(_ times: [Double], _ values: [Bool], at t: Double) -> Bool {
    values[times.lastIndex(where: { $0 <= t }) ?? 0]
}

@Test func theMotionsStartAtTheseTimes() {
    func starts(_ m: CompanionKeyframes.Motion) -> [Double] {
        var (start, length) = CompanionKeyframes.next(m, after: 0)
        var out = [start]
        for _ in 0..<2 {
            (start, length) = CompanionKeyframes.following(m, start: start, length: length, now: start)
            out.append(start)
        }
        return out
    }
    for (m, want) in [(CompanionKeyframes.Motion.sway, [2.0, 12, 22]), (.blink, [0, 4.2, 8.4]), (.stretch, [8, 22, 36])] {
        let got = starts(m)
        #expect(zip(got, want).allSatisfy { abs($0 - $1) < 1e-9 }, "\(m): \(got)")
    }
    #expect(CompanionKeyframes.next(.sway, after: 0).length == 3.6)
    #expect(CompanionKeyframes.next(.blink, after: 0).length == 0.2)
    #expect(CompanionKeyframes.next(.stretch, after: 0).length == 1.6)
    // From a moment between them: the next one, not the one before.
    #expect(abs(CompanionKeyframes.next(.sway, after: 12.5).start - 22) < 1e-9)
    #expect(abs(CompanionKeyframes.next(.blink, after: 4.3).start - 8.4) < 1e-9)
}

/// The timer of a blink that started at 0 comes an hour late (the Mac slept): what would be added
/// before the chain is back on time is that one, never the ones missed, and the next starts after now.
@Test func anHourLateIsFollowedByOneMotionNotByEveryOneMissed() {
    let now = 3600.0
    for m in CompanionKeyframes.Motion.allCases {
        var (start, length) = CompanionKeyframes.next(m, after: 0)
        var late = 0
        while start + length < now, late < 10_000 {
            late += 1
            (start, length) = CompanionKeyframes.following(m, start: start, length: length, now: now)
        }
        #expect(late == 1, "\(m): \(late) late ones")
        #expect(start >= now, "\(m): next at \(start)")
        #expect(start < now + 14, "\(m): next at \(start), more than one period (14 s at most) after now")
    }
}

/// Played as Core Animation plays them, the keyframes give CompanionMotion.idle (read here from idle
/// itself, not from CompanionKeyframes.values), every 1/30 s for 630 s: on the sample times and halfway
/// between them, where straight lines are furthest from the curve. Within linear interpolation's error:
/// max|f''|·h²/8 with h = 1/15 s, from CompanionMotion.idle's curves (`bound` below) —
///   sway's tail 0.2·sin(2πt/3.6)·sin(πu): |f''| ≤ 0.2·(2π/3.6 + π/3.6)² → 7.62e-4;
///   stretch's tail 0.5·s, s = sin(πx/1.6): |f''| ≤ 0.5·(π/1.6)² → 1.071e-3;
///   scaleY 0.1·s → 2.14e-4; scaleX 0.06·s → 1.29e-4; bodyDY 0.03·s → 6.43e-5;
///   the blink is straight lines with its corners on the times → 0.
/// The eyes' shape is held: it may differ from idle only within one sample of the stretch crossing 0.3
/// (s moves at most π/1.6 per second, so by 0.131 in one sample).
@Test func playedTheyGiveWhatIdleGivesFor630Seconds() {
    let h = 1 / 15.0
    func bound(_ curvature: Double) -> Double { curvature * h * h / 8 }
    let swayRate = 2 * Double.pi / 3.6 + Double.pi / 3.6, stretchRate = Double.pi / 1.6
    let sway = bound(0.2 * swayRate * swayRate), stretch = stretchRate * stretchRate
    let all = schedule(until: 630)
    let rest = CompanionMotion.idle(at: 0.5, reduceMotion: false)
    let floor = 0.03 / rest.eyeHeight
    var worst = (tail: 0.0, eye: 0.0, scaleX: 0.0, scaleY: 0.0, bodyDY: 0.0), arcOff = 0
    for k in 0...(630 * 30) {
        let t = Double(k) / 30
        let on = all.filter { $0.start <= t && t <= $0.start + $0.length }
        var tail = 0.0, eye = 1.0, scaleX = 1.0, scaleY = 1.0, bodyDY = 0.0, arc = false
        for m in on {
            if !m.tail.isEmpty { tail += linear(m.times, m.tail, at: t) }
            if !m.eyeScaleY.isEmpty { eye += linear(m.times, m.eyeScaleY, at: t) }
            if !m.scaleX.isEmpty {
                scaleX = linear(m.times, m.scaleX, at: t)
                scaleY = linear(m.times, m.scaleY, at: t)
                bodyDY = linear(m.times, m.bodyDY, at: t)
            }
            if !m.arc.isEmpty { arc = held(m.times, m.arc, at: t) }
        }
        let p = CompanionMotion.idle(at: t, reduceMotion: false)
        worst.tail = max(worst.tail, abs(tail - ((p.cat?.tail ?? 0) - (rest.cat?.tail ?? 0))))
        worst.eye = max(worst.eye, abs(eye - max(floor, p.eyeOpen)))
        worst.scaleX = max(worst.scaleX, abs(scaleX - p.scaleX))
        worst.scaleY = max(worst.scaleY, abs(scaleY - p.scaleY))
        worst.bodyDY = max(worst.bodyDY, abs(bodyDY - p.bodyDY))
        if arc != (p.eyeShape == .closedArc) {
            arcOff += 1
            let x = t.truncatingRemainder(dividingBy: CompanionMotion.stretchEvery) - CompanionMotion.stretchAt
            let s = x >= 0 && x < CompanionMotion.stretchLength ? sin(x / CompanionMotion.stretchLength * .pi) : 0
            #expect(abs(s - 0.3) <= 0.131 + 1e-9, "eyes' shape off at \(t), s \(s)")
        }
    }
    #expect(worst.tail <= sway + bound(0.5 * stretch), "tail \(worst.tail)")
    #expect(worst.eye <= 1e-9, "eyes \(worst.eye)")
    #expect(worst.scaleX <= bound(0.06 * stretch), "scaleX \(worst.scaleX)")
    #expect(worst.scaleY <= bound(0.1 * stretch), "scaleY \(worst.scaleY)")
    #expect(worst.bodyDY <= bound(0.03 * stretch), "bodyDY \(worst.bodyDY)")
    print("keyframes vs idle, 630 s: tail \(worst.tail), eyes \(worst.eye), scaleX \(worst.scaleX), scaleY \(worst.scaleY), bodyDY \(worst.bodyDY), eyes' shape off \(arcOff) of \(630 * 30 + 1)")
}

/// 22.8 s: a sway (from 22) and a stretch (from 22, at its peak) at once. The tail is shared as idle
/// adds it: the stretch's 0.5·s, the sway's the rest.
@Test func aSwayAndAStretchAtOnceShareTheTailAsIdleDoes() {
    let t = 22.8
    let on = schedule(until: 30).filter { $0.start <= t && t <= $0.start + $0.length && !$0.tail.isEmpty }
    #expect(Set(on.map(\.motion)) == [.sway, .stretch])
    let shares = Dictionary(uniqueKeysWithValues: on.map { ($0.motion, linear($0.times, $0.tail, at: t)) })
    let rest = CompanionMotion.idle(at: 0.5, reduceMotion: false)
    let p = CompanionMotion.idle(at: t, reduceMotion: false)
    let s = sin((t - 22) / 1.6 * .pi)
    #expect(abs((shares[.stretch] ?? .nan) - 0.5 * s) < 1e-3, "stretch's share \(shares[.stretch] ?? .nan)")
    let whole = (p.cat?.tail ?? 0) - (rest.cat?.tail ?? 0)
    #expect(abs((shares[.sway] ?? .nan) + (shares[.stretch] ?? .nan) - whole) < 7.62e-4 + 1.071e-3,
            "sum \((shares[.sway] ?? .nan) + (shares[.stretch] ?? .nan)) vs idle \(whole)")
}
