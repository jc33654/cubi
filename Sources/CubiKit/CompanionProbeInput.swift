import Foundation

/// `cubi --probe-companion`'s input and output, pure (the M batch measures the cat with it): its
/// options; the pointer and the keyboard it makes up instead of reading the real ones; and every line it
/// prints, in the shape D-0b's scripts count (`<epoch> <prefix>: add <motion> …`). `pointer` and
/// `secondsSinceKey` use nothing but Foundation's types: the SwiftUI side of the M batch copies their
/// bodies word for word and prints the same `selftest` line, which must match this one exactly.
public enum CompanionProbeInput {
    public enum Pointer: String, Sendable, CaseIterable { case still, circle }

    public struct Options: Equatable, Sendable {
        public var seconds = 60.0
        public var pointer = Pointer.still
        public var typing = false
        public var offscreen = false
        public init() {}
    }

    public struct ParseError: Error, Equatable, Sendable {
        public let message: String
    }

    /// The pointer keeps this far from the cat's middle: the cat's whole window is 144 points across,
    /// so the window never takes the mouse (Pet.track) while the probe runs.
    public static let radius = 300.0
    /// One turn round the cat (circle).
    public static let period = 4.0
    public static let maxSeconds = 3600.0
    public static let prefix = "probe-companion:"
    public static let usage = "usage: cubi --probe-companion [--seconds N] [--pointer still|circle] [--typing off|on] [--offscreen]"
    /// When `selftest` asks `pointer`: fixed, so both sides print the same line.
    public static let selftestTimes = [0, 0.05, 1, 2, 3]

    /// The words after `--probe-companion`. Each flag once; anything else is refused.
    public static func parse(_ words: [String]) -> Result<Options, ParseError> {
        var options = Options()
        var seen: Set<String> = []
        var rest = words[...]
        while let flag = rest.popFirst() {
            guard seen.insert(flag).inserted else { return .failure(ParseError(message: "\(flag) given twice")) }
            switch flag {
            case "--offscreen":
                options.offscreen = true
            case "--seconds", "--pointer", "--typing":
                guard let value = rest.popFirst() else { return .failure(ParseError(message: "\(flag) needs a value")) }
                switch flag {
                case "--seconds":
                    guard let s = Double(value), s > 0, s <= maxSeconds else {
                        return .failure(ParseError(message: "--seconds \(value): a number above 0, at most \(Int(maxSeconds))"))
                    }
                    options.seconds = s
                case "--pointer":
                    guard let p = Pointer(rawValue: value) else { return .failure(ParseError(message: "--pointer \(value): still or circle")) }
                    options.pointer = p
                default:
                    guard value == "on" || value == "off" else { return .failure(ParseError(message: "--typing \(value): on or off")) }
                    options.typing = value == "on"
                }
            default:
                return .failure(ParseError(message: "unknown \(flag)"))
            }
        }
        return .success(options)
    }

    /// Where the made-up pointer is `t` seconds in, around the cat's middle `c` (AppKit's, y up): still,
    /// up and to the right; circle, `radius` round it, one turn each `period`, from straight right,
    /// counter-clockwise.
    public static func pointer(_ mode: Pointer, at t: Double, around c: (x: Double, y: Double)) -> (x: Double, y: Double) {
        switch mode {
        case .still:
            return (c.x + radius, c.y + radius)
        case .circle:
            let angle = 2 * Double.pi * t / period
            return (c.x + radius * cos(angle), c.y + radius * sin(angle))
        }
    }

    /// The made-up keyboard: on, a key this instant (always typing); off, never.
    public static func secondsSinceKey(typing: Bool) -> Double { typing ? 0 : .infinity }

    // MARK: - Lines

    public static func line(_ epoch: Double, _ body: String) -> String {
        String(format: "%.3f %@ %@", epoch, prefix, body)
    }

    /// `next(m, after: 0).start` is when each motion first starts (CompanionKeyframes, the one source).
    public static func start(pid: Int32, born: Double, options: Options, sway: (every: Double, at: Double),
                             blink: (every: Double, at: Double), stretch: (every: Double, at: Double)) -> String {
        String(format: "start pid=%d born=%.3f pointer=%@ typing=%@ seconds=%.3f where=%@ swayEvery=%.3f swayAt=%.3f blinkEvery=%.3f blinkAt=%.3f stretchEvery=%.3f stretchAt=%.3f",
               pid, born, options.pointer.rawValue, options.typing ? "on" : "off", options.seconds,
               options.offscreen ? "offscreen" : "onscreen", sway.every, sway.at, blink.every, blink.at, stretch.every, stretch.at)
    }

    /// `pointer(.circle)` round (0, 0) at `selftestTimes`, and the keyboard both ways: two sides that
    /// copied the functions right print this same line.
    public static func selftest() -> String {
        let points = selftestTimes.map { t -> String in
            let p = pointer(.circle, at: t, around: (0, 0))
            return String(format: "t=%.2f:%.6f,%.6f", t, p.x, p.y)
        }
        return "selftest circle " + points.joined(separator: " ")
            + String(format: " keys(on)=%.6f keys(off)=%.6f", secondsSinceKey(typing: true), secondsSinceKey(typing: false))
    }

    /// One of the first checks: `t` as given to `pointer`, the pointer from the middle, the keys' seconds;
    /// nine places, so the M batch can recompute dx and dy from `t` to within 1e-6.
    public static func tick(n: Int, t: Double, dx: Double, dy: Double, keys: Double) -> String {
        String(format: "tick n=%d t=%.9f dx=%.9f dy=%.9f keys=%.9f", n, t, dx, dy, keys)
    }

    /// `at`: the cat's clock when it was added; a motion joined part way (the cat shown mid-sway) is
    /// well past its `start`, one on time only the timer's lateness past it.
    public static func add(_ motion: String, start: Double, length: Double, at: Double, suspended: Bool) -> String {
        String(format: "add %@ start=%.3f length=%.3f at=%.3f suspended=%d", motion, start, length, at, suspended ? 1 : 0)
    }

    public static func fire(_ motion: String, start: Double, at: Double, played: Bool) -> String {
        String(format: "fire %@ start=%.3f at=%.3f late=%.3f played=%@", motion, start, at, at - start, played ? "yes" : "no")
    }

    public static let look = "look"

    public static func typing(started: Bool) -> String { started ? "typing started" : "typing stopped" }

    public static func end(pid: Int32, adds: Int, fires: Int, looks: Int) -> String {
        String(format: "end pid=%d adds=%d fires=%d looks=%d", pid, adds, fires, looks)
    }
}
