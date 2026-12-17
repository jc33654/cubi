import Testing
import AppKit
import QuartzCore
@testable import cubi
@testable import CubiKit

// CompanionInput's default (D-4b-3c): it reads the system's seconds since a key, and so every test whose cat
// watches gives it a keyboard of its own (split from CompanionInputTests, which was over 300 lines).

@MainActor
@Suite(.serialized)
struct CompanionInputDefaultTests {
    /// Typing on (D-4b-3c; it slept in D-4b-3b, the test then said it never counted): the default reads the
    /// system's seconds since a key, read here right after it. Between the two reads time only passes, so
    /// the second is the first plus at most the time both took (`spent`, plus `slack` for the two clocks'
    /// rounding); or a key came in between, and the second is at most `spent` (+ `slack`) since. Where the
    /// system has no answer (no keyboard on a CI machine, say), both are that same non-finite value and only
    /// that is checked: there the old never-typing default would pass too (a known limit; it fails here).
    @Test func theDefaultInputReadsTheSystemsSecondsSinceAKey() {
        let slack = 0.005
        let start = CACurrentMediaTime()
        let ours = CompanionInput().secondsSinceKey()
        let system = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        let spent = CACurrentMediaTime() - start
        guard system.isFinite else {
            #expect(ours.isFinite == system.isFinite && (ours.isNaN ? system.isNaN : ours == system))
            return
        }
        #expect(ours.isFinite, "\(ours)")
        let passedOnly = system - ours >= -slack && system - ours <= spent + slack
        let keyBetween = system <= spent + slack
        #expect(passedOnly || keyBetween, "ours \(ours) system \(system) spent \(spent)")
    }

    /// The default reads the real keyboard, so a test whose cat watches (its pointer timer runs while the
    /// test waits, or it calls track) gives other results while someone types, unless it gives the cat a
    /// keyboard of its own. Every test here that makes a cat and lets it watch sets `secondsSinceKey`, or is
    /// listed below with why its result cannot depend on typing. It reads each test's own body: a cat made
    /// in a helper (as `rig`, which gives one) is not seen, a known limit.
    @Test func everyTestWhoseCatWatchesHasAKeyboardOfItsOwn() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let checksNoAnimation: Set<String> = [
            // Counts how often the pointer is read; typing adds animations, never pointer reads.
            "heldThePointerIsNotReadAndSeenAgainItIs",
        ]
        var watching: [String] = []
        for file in try FileManager.default.contentsOfDirectory(atPath: root.path) where file.hasSuffix(".swift") {
            let text = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            for body in text.components(separatedBy: "@Test" + " func ").dropFirst() {
                let name = String(body.prefix { $0 != "(" })
                guard name != "everyTestWhoseCatWatchesHasAKeyboardOfItsOwn" else { continue }
                let makesCat = body.contains("Companions(") || body.contains("Pet(") || body.contains("CompanionInput(")
                let watches = body.contains(".track()") || body.contains(".tick(") || body.contains("Task.sleep")
                    || body.contains("RunLoop") || body.contains("secondsSinceKey()")
                guard makesCat, watches else { continue }
                watching.append(name)
                guard !checksNoAnimation.contains(name), name != "theDefaultInputReadsTheSystemsSecondsSinceAKey" else { continue }
                #expect(body.contains("secondsSinceKey ="), "\(file): \(name) lets a cat watch with the real keyboard")
            }
        }
        // The scan sees the tests it is for: not an empty pass.
        #expect(watching.contains("heldThePointerIsNotReadAndSeenAgainItIs") && watching.contains("withReduceMotionNothingIsAdded"))
    }
}
