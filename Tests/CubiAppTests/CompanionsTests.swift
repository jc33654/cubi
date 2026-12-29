import Testing
import AppKit
import QuartzCore
@testable import cubi
@testable import CubiKit

// The desktop cats' window and keeper, without a window ever on the screen (Companions with
// showsWindows false) and with a defaults suite of its own (a fixed name, never Cubi's). The panel is
// dark and never takes focus; the companions hold a cat called up while the screen cannot be seen, put
// a hidden one out of reach of an unlock, keep a cat's state through a recolour and a present; at rest
// nothing plays between motions, only the motion under way plays during one, and nothing waits held.

private let suiteName = "cc.dotdot.cubi.tests.companions"

/// `reduceMotion` is the test's own, never the machine's: where Reduce Motion is on (GitHub's runner, as
/// far as its failures tell), every test here that says a cat moves would fail.
@MainActor
private func keeper(reduceMotion: Bool = false) -> Companions {
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return Companions(defaults: defaults, showsWindows: false, reduceMotion: { reduceMotion })
}

/// Each motion waiting for its next start: the cat moves.
@MainActor
private func going(_ layers: CompanionLayers) -> Bool {
    layers.running && !layers.suspended && Set(layers.upcoming.keys) == Set(CompanionKeyframes.Motion.allCases)
}

@MainActor
private func still(_ layers: CompanionLayers) -> Bool {
    layers.upcoming.isEmpty && layers.pending.isEmpty && layers.layers.allSatisfy { ($0.animationKeys() ?? []).isEmpty }
}

@MainActor
@Suite(.serialized)
struct CompanionsTests {
    @Test func thePanelIsDarkNeverKeyAndNotOnFullScreenSpaces() {
        let panel = CompanionPanel(size: CGSize(width: CompanionLayers.box, height: CompanionLayers.box))
        #expect(panel.appearance?.name == .darkAqua)
        #expect(panel.effectiveAppearance.name == .darkAqua)
        // Set afterwards (Cubi's display mode): still dark (OverlayPanel's appearance is final).
        panel.appearance = NSAppearance(named: .aqua)
        #expect(panel.effectiveAppearance.name == .darkAqua)
        #expect(!panel.canBecomeKey && !panel.canBecomeMain)
        #expect(panel.ignoresMouseEvents)
        #expect(panel.level == .floating)
        #expect(!panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
    }

    @Test func aCatCalledUpWhileTheScreenCannotBeSeenStartsHeld() throws {
        let c = keeper()
        c.suspend()
        c.ask("p", name: "Plugin", show: true, color: 3)
        let pet = try #require(c.pets["p"])
        #expect(pet.layers.running && pet.layers.suspended)
        #expect(still(pet.layers))
        c.resume()
        #expect(going(pet.layers))
        c.hide("p")
    }

    @Test func aHiddenCatIsGoneFromTheKeeperAndAnUnlockDoesNotWakeIt() throws {
        let c = keeper()
        var gone: [String] = []
        c.onGone = { gone.append($0) }
        c.ask("p", name: "Plugin", show: true, color: nil)
        let first = try #require(c.pets["p"])
        #expect(going(first.layers))
        c.hide("p")
        #expect(c.pets["p"] == nil && gone == ["p"])
        #expect(!first.layers.running && still(first.layers))
        c.suspend()
        c.resume()
        #expect(!first.layers.running && still(first.layers))
        // Called up again: a new cat; the keeper has that one only.
        c.ask("p", name: "Plugin", show: true, color: nil)
        let second = try #require(c.pets["p"])
        #expect(second !== first && c.pets.count == 1)
        c.suspend()
        #expect(still(second.layers))
        c.resume()
        #expect(going(second.layers) && !first.layers.running)
        c.hide("p")
    }

    @Test func noCatNothingIsOnScreenAndPresentsGoAsWithout() {
        let c = keeper()
        #expect(!c.isOnScreen("p"))
        let overlay = ServiceOverlay(companions: c)
        #expect(overlay.companions.isOnScreen("p") == false)
    }

    @Test func recolouredTheCatKeepsWhetherItIsHeldAndMoving() throws {
        let c = keeper()
        c.ask("p", name: "Plugin", show: true, color: 1)
        let pet = try #require(c.pets["p"])
        c.suspend()
        let before = pet.layers
        pet.recolor(SessionPalette.colors[4])
        #expect(pet.layers !== before)
        #expect(pet.layers.running && pet.layers.suspended && still(pet.layers))
        #expect(!before.running && before.stage.superlayer == nil && pet.layers.stage.superlayer != nil)
        c.resume()
        #expect(going(pet.layers))
        c.hide("p")
    }

    /// Reduce Motion on when the cat is called up: it stands still from the start, a lock and an unlock do
    /// not set it moving, and a recoloured one stands too. The keeper asks when the cat is made, not before.
    @Test func calledUpWithReduceMotionOnTheCatStandsStillFromTheStart() throws {
        var reduce = false
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let c = Companions(defaults: defaults, showsWindows: false, reduceMotion: { reduce })
        reduce = true
        c.ask("p", name: "Plugin", show: true, color: nil)
        let pet = try #require(c.pets["p"])
        #expect(pet.model.reduceMotion && !pet.layers.running && still(pet.layers))
        c.suspend()
        c.resume()
        #expect(!pet.layers.running && still(pet.layers))
        pet.recolor(SessionPalette.colors[4])
        #expect(!pet.layers.running && still(pet.layers))
        reduce = false
        c.ask("q", name: "Other", show: true, color: nil)
        #expect(going(try #require(c.pets["q"]).layers) && !pet.layers.running)
        c.hide("p")
        c.hide("q")
    }

    @Test func reduceMotionStandsTheCatStillAndOffAgainItMoves() throws {
        let c = keeper()
        c.ask("p", name: "Plugin", show: true, color: nil)
        let pet = try #require(c.pets["p"])
        pet.setReduceMotion(true)
        #expect(!pet.layers.running && still(pet.layers))
        c.suspend()
        c.resume()
        #expect(!pet.layers.running)
        pet.setReduceMotion(false)
        #expect(going(pet.layers))
        c.hide("p")
    }

    /// A present: the layers hidden and still while SwiftUI draws the cat; over, the layers back.
    @Test func duringAPresentTheLayersAreHiddenAndStillAndComeBackAfter() throws {
        let c = keeper()
        c.ask("p", name: "Plugin", show: true, color: nil)
        let pet = try #require(c.pets["p"])
        let knock = ServiceProtocol.Present(id: 1, effect: "knock", from: "alpha", seconds: ServiceProtocol.presentSeconds.lowerBound)
        pet.react(to: knock, bubble: false, confirm: nil)
        #expect(pet.model.reaction?.effect == "knock")
        #expect(pet.layers.stage.isHidden && !pet.layers.running && still(pet.layers))
        pet.reacted()
        #expect(pet.model.reaction == nil && !pet.layers.stage.isHidden && going(pet.layers))
        c.hide("p")
    }

    /// At rest, the three moments (the reviewer's): between motions nothing is on any layer; during one,
    /// only that motion's; held, nothing and nothing waits.
    @Test func atRestBetweenMotionsNothingDuringOneOnlyItHeldNothing() {
        let born = Date(timeIntervalSinceReferenceDate: 0)
        let layers = CompanionLayers(color: SessionPalette.colors[7], scale: 2, born: born)
        var at = 30.5                                            // no sway (32), blink (29.4, 33.6) or stretch (36) under way
        layers.clock = { born.addingTimeInterval(at) }
        layers.start()
        #expect(layers.layers.allSatisfy { ($0.animationKeys() ?? []).isEmpty })
        layers.play(CompanionKeyframes.keyframes(.blink, start: 30.5, length: 0.2))
        let keyed = layers.layers.filter { !($0.animationKeys() ?? []).isEmpty }
        #expect(keyed.map { $0 === layers.eyesOpen } == [true])
        #expect(layers.eyesOpen.animationKeys() == ["blink-30.5"])
        at = 31
        layers.suspend()
        #expect(still(layers))
        layers.stop()
    }

    /// Started in the middle of a sway (shown, or back from a present): that sway is joined where it is,
    /// once however often it is started.
    @Test func startedMidSwayTheSwayIsJoinedOnce() {
        let born = Date(timeIntervalSinceReferenceDate: 0)
        let layers = CompanionLayers(color: SessionPalette.colors[7], scale: 2, born: born)
        layers.clock = { born.addingTimeInterval(3.5) }      // the sway from 2 to 5.6
        layers.start()
        #expect(layers.tail.animationKeys() == ["sway-2.0"])
        let joined = layers.tail.animation(forKey: "sway-2.0")
        #expect((joined?.beginTime ?? 0) > 0)
        layers.start()
        #expect(layers.tail.animationKeys() == ["sway-2.0"])
        #expect(layers.upcoming[.sway] == 12)
        layers.stop()
    }

    /// Held (the screen cannot be seen), the pointer is not read: its watch stops with the motions (the
    /// reviewer's D-4b-2 finding: it went on 20 times a second). Seen again, a shown cat reads it again;
    /// one put away does not.
    @Test func heldThePointerIsNotReadAndSeenAgainItIs() async throws {
        let pet = Pet(id: "p", name: "Plugin", color: SessionPalette.colors[7], reduceMotion: true)
        var reads = 0
        pet.pointer = { reads += 1; return CGPoint(x: -100_000, y: -100_000) }
        pet.show(window: false)
        try await Task.sleep(for: .milliseconds(300))
        #expect(reads > 0 && pet.watching)
        pet.suspend()
        let held = reads
        try await Task.sleep(for: .milliseconds(300))
        #expect(reads == held && !pet.watching)
        pet.resume()
        #expect(pet.watching)
        try await Task.sleep(for: .milliseconds(300))
        #expect(reads > held)
        pet.close()
        pet.suspend()
        pet.resume()
        #expect(!pet.watching)
    }

    @Test func aCatCalledUpWhileHeldDoesNotWatchThePointerUntilSeen() throws {
        let c = keeper()
        c.suspend()
        c.ask("p", name: "Plugin", show: true, color: nil)
        let pet = try #require(c.pets["p"])
        #expect(pet.held && !pet.watching)
        c.resume()
        #expect(!pet.held && pet.watching)
        // A cat already up: held by the keeper, its pointer watch stops too.
        c.suspend()
        #expect(pet.held && !pet.watching)
        c.resume()
        c.hide("p")
        #expect(!pet.watching)
    }

    /// A timer the system held back (seen in the windowed bench, 12-17): a blink 0.3 s late is still played,
    /// whole and from now, not joined where it should be (0.2 s long, it would be over); up to a second
    /// late it is played, later it is skipped (the Mac slept).
    @Test func aMotionUpToASecondLateIsPlayedWholeFromNowLaterSkipped() {
        let born = Date(timeIntervalSinceReferenceDate: 0)
        func cat(at t: Double) -> CompanionLayers {
            let layers = CompanionLayers(color: SessionPalette.colors[7], scale: 2, born: born)
            layers.clock = { born.addingTimeInterval(t) }
            layers.start()
            return layers
        }
        var fired: [(Double, Bool)] = []
        let late = cat(at: 4.5)
        late.onFire = { _, start, at, played in fired.append((at - start, played)) }
        late.fire(.blink, start: 4.2, length: 0.2)
        let blink = late.eyesOpen.animation(forKey: "blink-4.2")
        #expect(blink != nil)
        // From now: no beginTime pushed into the past (0 is "when added").
        let layerNow = late.stage.convertTime(CACurrentMediaTime(), from: nil)
        #expect(blink.map { $0.beginTime == 0 || $0.beginTime >= layerNow - 0.05 } == true, "beginTime \(blink?.beginTime ?? -1)")
        #expect(fired.count == 1 && fired[0].1 && abs(fired[0].0 - 0.3) < 1e-9)
        late.stop()
        for (t, played) in [(5.19, true), (5.21, false)] {          // 0.99 s and 1.01 s late
            let layers = cat(at: t)
            layers.fire(.blink, start: 4.2, length: 0.2)
            #expect((layers.eyesOpen.animation(forKey: "blink-4.2") != nil) == played, "at \(t)")
            layers.stop()
        }
        #expect(CompanionLayers.lateLimit == 1)
    }

    @Test func whereTheyWereLeftIsPrunedForPluginsGone() {
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(["p": NSStringFromPoint(CGPoint(x: 10, y: 20)), "q": NSStringFromPoint(CGPoint(x: 30, y: 40))], forKey: Companions.anchorsKey)
        let c = Companions(defaults: defaults, showsWindows: false, reduceMotion: { false })
        c.prune(keeping: ["p"])
        #expect((defaults.dictionary(forKey: Companions.anchorsKey) as? [String: String])?.keys.sorted() == ["p"])
        defaults.removePersistentDomain(forName: suiteName)
    }
}
