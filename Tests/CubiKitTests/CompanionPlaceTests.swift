import Testing
import Foundation
@testable import CubiKit

// Where Cubi Cat stands on the desktop, and who shows a present when it is up. Inputs: CompanionPlace's
// margin; screens of 1512×982 (the loud render's canvas, IconRenderer+Service) with a second one
// beside it, their visible parts 24 points under the menu bar and, on the main one, 70 over a Dock;
// the companion's size is any.

private let size = CGSize(width: 144, height: 144)
private let main = CompanionPlace.Screen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                         visible: CGRect(x: 0, y: 70, width: 1512, height: 888))
private let side = CompanionPlace.Screen(frame: CGRect(x: 1512, y: 0, width: 1512, height: 982),
                                         visible: CGRect(x: 1512, y: 0, width: 1512, height: 958))

@Test func aCompanionStandsWhereItWasLeftAndWholeOnItsScreen() {
    // The cards' corner: ServiceOverlay.size is 420×300 (the app's; CubiKit takes it as an argument).
    let m = CompanionPlace.margin, cards = CGSize(width: 420, height: 300)
    let corner = CGPoint(x: 1512 - m - 144, y: 70 + 300)
    func at(_ saved: CGPoint?, _ screens: [CompanionPlace.Screen] = [main, side], taken: [CGRect] = []) -> CGPoint {
        CompanionPlace.origin(saved: saved, size: size, screens: screens, main: main.visible, cards: cards, taken: taken)
    }
    // Nothing saved: the main screen's right edge, just above where the cards come up (over the Dock).
    #expect(at(nil, [main]) == corner)
    // Another companion already there: the next one stands left of it; a third left of both.
    let first = CGRect(origin: corner, size: size)
    #expect(at(nil, [main], taken: [first]) == CGPoint(x: corner.x - 144, y: corner.y))
    #expect(at(nil, [main], taken: [first, first.offsetBy(dx: -144, dy: 0)]) == CGPoint(x: corner.x - 288, y: corner.y))
    // One elsewhere does not move it.
    #expect(at(nil, [main], taken: [CGRect(x: 100, y: 500, width: 144, height: 144)]) == corner)
    // Where it was left, on either screen.
    #expect(at(CGPoint(x: 300, y: 400)) == CGPoint(x: 300, y: 400))
    #expect(at(CGPoint(x: 2000, y: 100)) == CGPoint(x: 2000, y: 100))
    // Half over an edge: pulled in whole onto the screen its middle is on.
    #expect(at(CGPoint(x: 1400, y: 850)) == CGPoint(x: 1512 - 144, y: 958 - 144))
    #expect(at(CGPoint(x: -50, y: 300), [main]) == CGPoint(x: 0, y: 300))
    // Dropped on the Dock (its middle under the visible part): it stands just above it, where it was dropped.
    #expect(at(CGPoint(x: 600, y: -7)) == CGPoint(x: 600, y: 70))
    // Its screen gone: the main screen's corner (clear of the others), not somewhere near where it was.
    #expect(at(CGPoint(x: 2000, y: 100), [main]) == corner)
    #expect(at(CGPoint(x: 2000, y: 100), [main], taken: [first]) == CGPoint(x: corner.x - 144, y: corner.y))
    // A screen too small for the corner above the cards: as high as it goes, still whole.
    let small = CompanionPlace.Screen(frame: CGRect(x: 0, y: 0, width: 800, height: 400), visible: CGRect(x: 0, y: 0, width: 800, height: 400))
    #expect(CompanionPlace.origin(saved: nil, size: size, screens: [small], main: small.visible, cards: cards) == CGPoint(x: 800 - m - 144, y: 400 - 144))
}

@Test func aServiceCannotFlipItsCompanionFasterThanOnceASecond() {
    // Inputs: CompanionPace.interval and instants a fraction of it apart.
    let t0 = ContinuousClock.now, i = CompanionPace.interval
    var pace = CompanionPace()
    #expect(pace.ask(at: t0) == nil)
    // Sooner: wait out the rest of the second (the caller applies the latest one then).
    #expect(pace.ask(at: t0 + i * 0.25) == i * 0.75)
    #expect(pace.ask(at: t0 + i * 0.5) == i * 0.5)
    pace.applied(at: t0 + i)
    #expect(pace.ask(at: t0 + i * 1.5) == i * 0.5)
    // A second after the last one applied: at once again.
    #expect(pace.ask(at: t0 + i * 2) == nil)
    #expect(pace.ask(at: t0 + i * 3.5) == nil)
}

@Test func onePresentAtATimeWhetherACardOrACubiCatHasIt() {
    // Inputs: every combination of the four conditions; the answers are ServiceProtocol.presentFailures.
    #expect(PresentGate.refusal(stickyPutAway: false, cardUp: false, companionTaking: false, screensAway: false) == nil)
    #expect(PresentGate.refusal(stickyPutAway: false, cardUp: true, companionTaking: false, screensAway: false) == "busy")
    #expect(PresentGate.refusal(stickyPutAway: false, cardUp: false, companionTaking: true, screensAway: false) == "busy")
    #expect(PresentGate.refusal(stickyPutAway: false, cardUp: false, companionTaking: false, screensAway: true) == "unavailable")
    for a in [false, true] {
        for b in [false, true] {
            for c in [false, true] {
                #expect(PresentGate.refusal(stickyPutAway: true, cardUp: a, companionTaking: b, screensAway: c) == "unavailable")
                if let other = PresentGate.refusal(stickyPutAway: false, cardUp: a, companionTaking: b, screensAway: c) {
                    #expect(ServiceProtocol.presentFailures.contains(other))
                }
            }
        }
    }
    // Busy before away: a service waits its turn rather than holding it until the screen is back.
    #expect(PresentGate.refusal(stickyPutAway: false, cardUp: false, companionTaking: true, screensAway: true) == "busy")
}

@Test func theCompanionTakesThePresentsOfItsPluginWhenItIsOnScreen() {
    #expect(CompanionRoute.of(loud: false, companionOnScreen: false) == .overlay)
    #expect(CompanionRoute.of(loud: true, companionOnScreen: false) == .overlay)
    #expect(CompanionRoute.of(loud: false, companionOnScreen: true) == .companion)
    #expect(CompanionRoute.of(loud: true, companionOnScreen: true) == .loudAndCompanion)
    // A sticky one waits beside the companion whenever it took it, the loud one too.
    #expect(!CompanionRoute.overlay.waitsBesideCompanion)
    #expect(CompanionRoute.companion.waitsBesideCompanion && CompanionRoute.loudAndCompanion.waitsBesideCompanion)
    // Off the Space in front, a waiting one goes to the card; on it, or nothing waiting, it stays.
    #expect(CompanionRoute.waitMovesToCard(waitingBesideCompanion: true, companionOnScreen: false))
    #expect(!CompanionRoute.waitMovesToCard(waitingBesideCompanion: true, companionOnScreen: true))
    #expect(!CompanionRoute.waitMovesToCard(waitingBesideCompanion: false, companionOnScreen: false))
}
