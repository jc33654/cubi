import Testing
import Foundation
@testable import CubiKit

// CompanionProbeInput (`cubi --probe-companion`, for the M batch): its words; the made-up pointer (round
// the cat, never on it, always far enough to move the eyes) and keyboard; and its lines, which the M
// batch's scripts read back as D-0b's did, so their shape is pinned here.

private typealias P = CompanionProbeInput

private func options(_ words: [String]) -> P.Options? {
    if case .success(let o) = P.parse(words) { return o }
    return nil
}

/// The numbers of a line after its prefix, by D-0b's kind of pattern (only the prefix changed).
private func match(_ line: String, _ pattern: String) -> [String]? {
    guard let r = try? NSRegularExpression(pattern: pattern),
          let m = r.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
    return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: line).map { String(line[$0]) } }
}

@Test func theProbeTakesItsWordsEachOnceAndNothingElse() {
    #expect(options([]) == P.Options())
    for pointer in P.Pointer.allCases {
        for typing in ["on", "off"] {
            let o = options(["--pointer", pointer.rawValue, "--typing", typing, "--seconds", "30", "--offscreen"])
            #expect(o?.pointer == pointer && o?.typing == (typing == "on") && o?.seconds == 30 && o?.offscreen == true)
        }
    }
    let refused: [[String]] = [
        ["--fast"], ["--seconds"], ["--seconds", "0"], ["--seconds", "-1"], ["--seconds", "3601"], ["--seconds", "x"],
        ["--pointer", "square"], ["--typing", "yes"], ["--offscreen", "--offscreen"], ["--seconds", "5", "--seconds", "6"],
    ]
    for words in refused { #expect(options(words) == nil, "\(words)") }
    #expect(options(["--seconds", "3600"])?.seconds == 3600)
}

@Test func theCircleGoesRoundOnceEveryPeriodFromStraightRight() {
    let c = (x: 1000.0, y: 500.0)
    let at0 = P.pointer(.circle, at: 0, around: c), at1 = P.pointer(.circle, at: 1, around: c), at4 = P.pointer(.circle, at: 4, around: c)
    #expect(abs(at0.x - 1300) < 1e-9 && abs(at0.y - 500) < 1e-9)
    #expect(abs(at1.x - 1000) < 1e-9 && abs(at1.y - 800) < 1e-9)       // a quarter turn, counter-clockwise (y up)
    #expect(abs(at4.x - at0.x) < 1e-9 && abs(at4.y - at0.y) < 1e-9)
    // Every check (Pet.hoverInterval 0.05 s) moves the eyes' target past lookStep, or the M batch's
    // "pointer moving" parts would have no look at all.
    for k in 0..<80 {
        let a = P.pointer(.circle, at: Double(k) * 0.05, around: c), b = P.pointer(.circle, at: Double(k + 1) * 0.05, around: c)
        let la = CompanionMotion.look(dx: a.x - c.x, dy: a.y - c.y), lb = CompanionMotion.look(dx: b.x - c.x, dy: b.y - c.y)
        #expect(CompanionInputMotion.moved(from: la, to: lb), "step \(k)")
    }
}

@Test func stillStaysAndNeitherComesOntoTheCat() {
    let c = (x: 200.0, y: 300.0)
    let s0 = P.pointer(.still, at: 0, around: c)
    for k in 0...80 {
        let t = Double(k) * 0.05
        let s = P.pointer(.still, at: t, around: c)
        #expect(s.x == s0.x && s.y == s0.y)
        for mode in P.Pointer.allCases {
            let p = P.pointer(mode, at: t, around: c)
            // 300, written out: the plan's distance (the cat's whole window is 144 across); P.radius would pass with any radius.
            #expect(hypot(p.x - c.x, p.y - c.y) >= 300 - 1e-9, "\(mode) at \(t)")
        }
    }
}

@Test func theMadeUpKeyboardTypesOnAndNeverOff() {
    #expect(CompanionInputMotion.typing(secondsSinceKey: P.secondsSinceKey(typing: true)))
    #expect(!CompanionInputMotion.typing(secondsSinceKey: P.secondsSinceKey(typing: false)))
    #expect(P.secondsSinceKey(typing: false) == .infinity)
}

@Test func everyLineReadsBackAsTheMBatchReadsIt() {
    let n = #"([-\d.]+|inf)"#
    let line = P.line(1765960000.123, P.add("blink", start: 4.2, length: 0.2, at: 4.211, suspended: false))
    // D-0b's motions() pattern, only the prefix changed.
    #expect(match(line, #"^([\d.]+) probe-companion: add (\w+) "#) == ["1765960000.123", "blink"])
    #expect(match(line, #"add (\w+) start=\#(n) length=\#(n) at=\#(n) suspended=([01])$"#) == ["blink", "4.200", "0.200", "4.211", "0"])
    #expect(match(P.fire("sway", start: 12, at: 12.0105, played: true), #"^fire (\w+) start=\#(n) at=\#(n) late=\#(n) played=(yes|no)$"#)
            == ["sway", "12.000", "12.011", "0.011", "yes"])
    #expect(match(P.tick(n: 3, t: 0.1, dx: 1.5, dy: -2, keys: .infinity), #"^tick n=(\d) t=\#(n) dx=\#(n) dy=\#(n) keys=\#(n)$"#)
            == ["3", "0.100000000", "1.500000000", "-2.000000000", "inf"])
    #expect(P.typing(started: true) == "typing started" && P.typing(started: false) == "typing stopped" && P.look == "look")
    #expect(match(P.end(pid: 42, adds: 7, fires: 6, looks: 80), #"^end pid=(\d+) adds=(\d+) fires=(\d+) looks=(\d+)$"#) == ["42", "7", "6", "80"])
    var o = P.Options()
    o.pointer = .circle; o.typing = true; o.seconds = 30; o.offscreen = true
    let first = { (m: CompanionKeyframes.Motion) in CompanionKeyframes.next(m, after: 0).start }
    let start = P.start(pid: 42, born: 1765960000, options: o, sway: (CompanionMotion.swayEvery, first(.sway)),
                        blink: (CompanionMotion.blinkEvery, first(.blink)), stretch: (CompanionMotion.stretchEvery, first(.stretch)))
    // D-0b's start-line pattern, with the probe's words: the constants as CompanionMotion and CompanionKeyframes have them.
    let got = match(start, #"^start pid=42 born=([\d.]+) pointer=circle typing=on seconds=30.000 where=offscreen swayEvery=([\d.]+) swayAt=([\d.]+) blinkEvery=([\d.]+) blinkAt=([\d.]+) stretchEvery=([\d.]+) stretchAt=([\d.]+)$"#)
    #expect(got?.compactMap(Double.init) == [1765960000, CompanionMotion.swayEvery, CompanionMotion.swayAt, CompanionMotion.blinkEvery, 0,
                                             CompanionMotion.stretchEvery, CompanionMotion.stretchAt])
}

/// The line both sides of the M batch print: its points are the circle's at fixed times, round (0, 0).
@Test func theSelftestLineIsTheCircleAtFixedTimesAndTheKeyboard() {
    let s = P.selftest()
    #expect(P.selftestTimes == [0, 0.05, 1, 2, 3])
    #expect(s.hasPrefix("selftest circle t=0.00:300.000000,0.000000 t=0.05:"))
    #expect(s.contains(" t=1.00:0.000000,300.000000 t=2.00:-300.000000,0.000000 t=3.00:-0.000000,-300.000000 "))
    #expect(s.hasSuffix(" keys(on)=0.000000 keys(off)=inf"))
    let p = P.pointer(.circle, at: 0.05, around: (0, 0))
    #expect(s.contains(String(format: "t=0.05:%.6f,%.6f ", p.x, p.y)))
}
