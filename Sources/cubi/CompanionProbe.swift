import AppKit
import CubiKit

/// `cubi --probe-companion [--seconds N] [--pointer still|circle] [--typing off|on] [--offscreen]`: one
/// real cat (Pet: its window, layers and input), no service, nothing written to the settings, for the
/// M batch to measure. Its pointer and keyboard are made up (CompanionProbeInput), never read, and
/// nothing is posted; every line it prints is CompanionProbeInput's. Ends by itself after `--seconds`.
/// Exits 2 for words it does not take, 4 when not the `make probe` build, 5 / 6 when `--offscreen` would
/// be or became on a screen, 7 when the made-up pointer would come onto the cat's window (it would then
/// take the user's clicks).
@MainActor
enum CompanionProbe {
    static func run(_ arguments: [String], at i: Int) -> Never {
        guard Bundle.main.bundleIdentifier == PresentProbe.bundleID else {
            FileHandle.standardError.write(Data("cubi: --probe-companion runs only from `make probe` (bundle id \(PresentProbe.bundleID)); this cubi's is \(Bundle.main.bundleIdentifier ?? "none")\n".utf8))
            exit(4)
        }
        let options: CompanionProbeInput.Options
        switch CompanionProbeInput.parse(Array(arguments[(i + 1)...])) {
        case .success(let o): options = o
        case .failure(let e):
            FileHandle.standardError.write(Data("cubi: \(e.message)\n\(CompanionProbeInput.usage)\n".utf8))
            exit(2)
        }
        setvbuf(stdout, nil, _IOLBF, 0)

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        // Built directly, not through Companions: that one writes where the cat was left to the settings,
        // and shows the cat as it places it (no moving it off the screens first).
        let pet = Pet(id: "probe", name: "探針", color: SessionPalette.colors[7])
        pet.place(saved: nil, taken: [])
        let middle = (x: Double(pet.rect.midX), y: Double(pet.rect.midY))
        // The made-up pointer never on the cat's window, checked against the window's own size: one turn.
        let steps = Int((CompanionProbeInput.period / Pet.hoverInterval).rounded(.up))
        for k in 0...steps {
            let p = CompanionProbeInput.pointer(options.pointer, at: Double(k) * Pet.hoverInterval, around: middle)
            guard !pet.rect.contains(CGPoint(x: p.x, y: p.y)) else {
                FileHandle.standardError.write(Data("cubi: the made-up pointer \(p) would be on the cat's window \(pet.rect)\n".utf8))
                exit(7)
            }
        }
        func onAnyScreen() -> Bool { NSScreen.screens.contains { $0.frame.intersects(pet.panel.frame) } }
        if options.offscreen {
            let right = NSScreen.screens.map(\.frame.maxX).max() ?? 0
            pet.panel.setFrameOrigin(CGPoint(x: right + 2000, y: 0))
            guard !onAnyScreen() else {
                FileHandle.standardError.write(Data("cubi: probe panel \(pet.panel.frame) would be on a screen; not shown\n".utf8))
                exit(5)
            }
        }

        let born = pet.layers.born
        let clock = { Date().timeIntervalSince(born) }
        let tally = Tally()
        let start = Date()
        pet.pointer = {
            let t = Date().timeIntervalSince(start)
            let p = CompanionProbeInput.pointer(options.pointer, at: t, around: middle)
            tally.last = (t, p.x - middle.x, p.y - middle.y)
            return CGPoint(x: p.x, y: p.y)
        }
        pet.input.secondsSinceKey = {
            let keys = CompanionProbeInput.secondsSinceKey(typing: options.typing)
            // Track asks the pointer first, then the keys: one line per check, the first five.
            if tally.ticks < 5 {
                tally.ticks += 1
                say(CompanionProbeInput.tick(n: tally.ticks, t: tally.last.t, dx: tally.last.dx, dy: tally.last.dy, keys: keys))
            }
            return keys
        }
        pet.layers.onAdd = { k in
            tally.adds += 1
            say(CompanionProbeInput.add(k.motion.rawValue, start: k.start, length: k.length, at: clock(), suspended: pet.layers.suspended))
        }
        pet.layers.onFire = { m, start, at, played in
            tally.fires += 1
            say(CompanionProbeInput.fire(m.rawValue, start: start, at: at, played: played))
        }
        pet.input.onInput = { event in
            switch event {
            case .look:
                tally.looks += 1
                say(CompanionProbeInput.look)
            case .typingStarted: say(CompanionProbeInput.typing(started: true))
            case .typingStopped: say(CompanionProbeInput.typing(started: false))
            }
        }

        let first = { (m: CompanionKeyframes.Motion) in CompanionKeyframes.next(m, after: 0).start }
        say(CompanionProbeInput.start(pid: getpid(), born: born.timeIntervalSince1970, options: options,
                                      sway: (CompanionMotion.swayEvery, first(.sway)),
                                      blink: (CompanionMotion.blinkEvery, first(.blink)),
                                      stretch: (CompanionMotion.stretchEvery, first(.stretch))))
        say(CompanionProbeInput.selftest())
        pet.show()
        if options.offscreen, onAnyScreen() {
            pet.close()
            FileHandle.standardError.write(Data("cubi: probe panel moved onto a screen (\(pet.panel.frame)); taken down\n".utf8))
            exit(6)
        }
        Timer.scheduledTimer(withTimeInterval: options.seconds, repeats: false) { _ in
            MainActor.assumeIsolated {
                pet.close()
                say(CompanionProbeInput.end(pid: getpid(), adds: tally.adds, fires: tally.fires, looks: tally.looks))
                exit(0)
            }
        }
        app.run()
        exit(0)
    }

    private static func say(_ body: String) { print(CompanionProbeInput.line(Date().timeIntervalSince1970, body)) }
}

/// What the probe has seen so far: counts for its `end` line, and the pointer of the check under way for
/// its `tick` line (Pet.track asks the pointer, then the keys).
@MainActor
private final class Tally {
    var adds = 0, fires = 0, looks = 0, ticks = 0
    var last = (t: 0.0, dx: 0.0, dy: 0.0)
}
