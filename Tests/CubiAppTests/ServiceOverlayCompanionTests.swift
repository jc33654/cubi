import Testing
import Foundation
@testable import cubi
@testable import CubiKit

// The present's routing to a plugin's Cubi Cat (ServiceOverlay+Companion), decided and kept track of
// without drawing anything: no panel is made and nothing goes on the screen (a card would). Inputs:
// ServiceProtocol.effects and Emphasis, presentSeconds' lower end, and the three guards `show` had
// before the routing (copied as they were, below).

@MainActor
private final class FakeStage: CompanionStage {
    var onGone: (String) -> Void = { _ in }
    var open: (String) -> Void = { _ in }
    var onScreen: Set<String> = []
    var calls: [String] = []
    var confirms: [String: () -> Void] = [:]

    func isOnScreen(_ id: String) -> Bool { onScreen.contains(id) }
    func react(_ id: String, to request: ServiceProtocol.Present, bubble: Bool, confirm: (() -> Void)?) {
        calls.append("react \(id) \(request.effect) bubble:\(bubble) confirm:\(confirm != nil)")
        confirms[id] = confirm
    }
    func wait(_ id: String, for request: ServiceProtocol.Present, confirm: @escaping () -> Void) {
        calls.append("wait \(id) \(request.effect)")
        confirms[id] = confirm
    }
    func clearBubble(_ id: String) { calls.append("clearBubble \(id)") }
    func ask(_ id: String, name: String, show: Bool, color: Int?) { calls.append("ask \(id) \(show)") }
    func hide(_ id: String) { calls.append("hide \(id)") }
    func prune(keeping installed: Set<String>) { calls.append("prune \(installed.sorted())") }
}

@MainActor
private final class Confirms {
    var count = 0
    func sender(_ id: String) -> ServiceOverlay.Sender { .init(id: id, name: id, confirm: { [self] in count += 1 }) }
}

private func presents() -> [ServiceProtocol.Present] {
    ServiceProtocol.effects.sorted().flatMap { effect in
        [false, true].flatMap { loud in
            [false, true].map { sticky in
                ServiceProtocol.Present(id: 0, effect: effect, from: "alpha", emphasis: loud ? .loud : .normal, sticky: sticky)
            }
        }
    }
}

/// `show`'s guards before the routing, as they were (HEAD 94c1012, ServiceOverlay.swift#show).
private func guardsBefore(stickyPutAway: Bool, cardUp: Bool, screensAway: Bool) -> String? {
    if stickyPutAway { return "unavailable" }
    guard !cardUp else { return "busy" }
    guard !screensAway else { return "unavailable" }
    return nil
}

/// The overlay's Wait for the tests: every wait is recorded and held until the test lets it go
/// (releaseAll), so no test waits out real seconds. Cancelled, a wait comes back at once, as Task.sleep
/// does, and only that wait: another one still held stays held.
@MainActor
private final class StepClock {
    private(set) var asked: [Duration] = []
    private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]
    private var cancelledEarly: Set<Int> = []
    private var next = 0
    var pending: Int { waiting.count }

    func wait(_ d: Duration) async {
        asked.append(d)
        let id = next
        next += 1
        await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                if cancelledEarly.remove(id) != nil { c.resume() } else { waiting[id] = c }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    func releaseAll() {
        let held = waiting
        waiting = [:]
        held.values.forEach { $0.resume() }
    }

    private func cancel(_ id: Int) {
        if let c = waiting.removeValue(forKey: id) { c.resume() } else { cancelledEarly.insert(id) }
    }
}

@MainActor
@Suite(.serialized)
struct ServiceOverlayCompanionTests {
    @Test func withoutACatEveryPresentGoesWhereItAlwaysWent() {
        let overlay = ServiceOverlay()
        let sender = Confirms().sender("p")
        for request in presents() {
            #expect(overlay.destination(for: request, from: sender, screensAway: false) == .card(alsoCompanion: false), "\(request)")
            #expect(overlay.destination(for: request, from: sender, screensAway: true) == .refused("unavailable"))
            // A loud sticky one waits as the card once played, never beside a cat.
            #expect(!overlay.restsBesideCompanion("p", besideCompanion: true) && !overlay.restsBesideCompanion("p", besideCompanion: false))
        }
        // Refused as before, every way: put away, a card up, the screens away (a card up needs a
        // panel, so that one is checked on PresentGate itself, which `destination` asks as it is).
        for put in [false, true] {
            for card in [false, true] {
                for away in [false, true] {
                    #expect(PresentGate.refusal(stickyPutAway: put, cardUp: card, companionTaking: false, screensAway: away)
                            == guardsBefore(stickyPutAway: put, cardUp: card, screensAway: away))
                }
            }
            overlay.waiting = put ? .init(request: presents()[0], sender: sender, hidden: true) : nil
            for away in [false, true] {
                let expected = guardsBefore(stickyPutAway: put, cardUp: false, screensAway: away)
                #expect(overlay.destination(for: presents()[0], from: sender, screensAway: away) == (expected.map { .refused($0) } ?? .card(alsoCompanion: false)))
            }
        }
    }

    @Test func aCatOnScreenTakesItsPluginsPresentsAndIsBusyMeanwhile() async throws {
        let stage = FakeStage()
        let clock = StepClock()
        let overlay = ServiceOverlay(companions: stage, wait: { await clock.wait($0) })
        let confirms = Confirms()
        let quiet = ServiceProtocol.Present(id: 1, effect: "knock", from: "alpha", seconds: ServiceProtocol.presentSeconds.lowerBound)
        let loud = ServiceProtocol.Present(id: 2, effect: "zap", from: "alpha", emphasis: .loud)
        // Not on the Space in front (or another plugin's): the card, as without one.
        #expect(overlay.destination(for: quiet, from: confirms.sender("p"), screensAway: false) == .card(alsoCompanion: false))
        stage.onScreen = ["p"]
        #expect(overlay.destination(for: quiet, from: confirms.sender("q"), screensAway: false) == .card(alsoCompanion: false))
        #expect(overlay.destination(for: quiet, from: confirms.sender("p"), screensAway: false) == .companion)
        #expect(overlay.destination(for: loud, from: confirms.sender("p"), screensAway: false) == .card(alsoCompanion: true))
        // Away beats the cat: nothing is shown on a locked or sleeping screen.
        #expect(overlay.destination(for: quiet, from: confirms.sender("p"), screensAway: true) == .refused("unavailable"))
        #expect(overlay.takeOnCompanion(quiet, from: confirms.sender("p")) == nil)
        #expect(stage.calls == ["react p knock bubble:true confirm:false"])
        // Busy while it plays, for anyone, as with a card; free again when its seconds are up.
        #expect(overlay.destination(for: quiet, from: confirms.sender("p"), screensAway: false) == .refused("busy"))
        #expect(overlay.destination(for: quiet, from: confirms.sender("q"), screensAway: false) == .refused("busy"))
        // Busy before away (PresentGate): the service waits its turn rather than for the screen.
        #expect(overlay.destination(for: quiet, from: confirms.sender("q"), screensAway: true) == .refused("busy"))
        // Its release is a @MainActor Task, as this suite is: it runs only once the test awaits.
        for _ in 0..<100 where clock.asked.isEmpty && overlay.companionTaking != nil { await Task.yield() }
        #expect(clock.asked == [.milliseconds(Int(quiet.seconds * 1000))])   // the present's own seconds
        #expect(overlay.companionTaking == "p")                               // busy until they are up
        clock.releaseAll()
        await overlay.companionClosing?.value
        #expect(overlay.companionTaking == nil)
        #expect(overlay.destination(for: quiet, from: confirms.sender("p"), screensAway: false) == .companion)
        #expect(confirms.count == 0)
    }

    @Test func aNewPresentFromTheSamePluginKeepsTheCatBusyPastTheOldOnesSeconds() async throws {
        let clock = StepClock()
        defer { clock.releaseAll() }   // whatever fails, no wait is left held (or the awaits below never end)
        let overlay = ServiceOverlay(companions: FakeStage(), wait: { await clock.wait($0) })
        let confirms = Confirms()
        let first = ServiceProtocol.Present(id: 7, effect: "knock", from: "alpha", seconds: ServiceProtocol.presentSeconds.lowerBound)
        let second = ServiceProtocol.Present(id: 8, effect: "zap", from: "alpha", seconds: ServiceProtocol.presentSeconds.lowerBound)
        _ = overlay.takeOnCompanion(first, from: confirms.sender("p"))
        let firstRelease = overlay.companionClosing
        for _ in 0..<100 where clock.asked.isEmpty { await Task.yield() }
        // The same plugin: only the cancelled check, not the id, keeps the first one's release from
        // freeing the cat while the second one plays.
        _ = overlay.takeOnCompanion(second, from: confirms.sender("p"))
        for _ in 0..<100 where clock.asked.count < 2 || clock.pending != 1 { await Task.yield() }
        // The first one's wait cancelled and back, the second's held: only then can the first one end.
        try #require(clock.asked.count == 2 && clock.pending == 1)
        await firstRelease?.value
        #expect(overlay.companionTaking == "p")
        clock.releaseAll()
        await overlay.companionClosing?.value
        #expect(overlay.companionTaking == nil)
    }

    @Test func byDefaultACatTakingAPresentStaysBusyForItsSeconds() async {
        let overlay = ServiceOverlay(companions: FakeStage())
        let quiet = ServiceProtocol.Present(id: 9, effect: "knock", from: "alpha", seconds: ServiceProtocol.presentSeconds.lowerBound)
        let taken = ContinuousClock.now
        _ = overlay.takeOnCompanion(quiet, from: Confirms().sender("p"))
        defer { overlay.companionClosing?.cancel() }
        // Only the lower end: never let go before its seconds. A busy run can take longer than them
        // to yield 100 times (seen: 1.03 s in the whole suite), and then it may be let go: that is fine.
        for _ in 0..<100 where overlay.companionTaking != nil { await Task.yield() }
        #expect(overlay.companionTaking == "p" || ContinuousClock.now - taken >= .milliseconds(Int(quiet.seconds * 1000)))
    }

    @Test func theDefaultWaitTakesAtLeastItsSecondsAndEndsWhenCancelled() async {
        let took = await ContinuousClock().measure { await ServiceOverlay.sleeping(.milliseconds(50)) }
        #expect(took >= .milliseconds(50))
        // Cancelled: back long before its 60 seconds (30 leaves room for a slow machine).
        let start = ContinuousClock.now
        let sleeper = Task { await ServiceOverlay.sleeping(.seconds(60)) }
        for _ in 0..<10 { await Task.yield() }
        sleeper.cancel()
        await sleeper.value
        #expect(ContinuousClock.now - start < .seconds(30))
    }

    @Test func aStickyOneOnTheCatIsConfirmedOnceThenFree() throws {
        let stage = FakeStage()
        stage.onScreen = ["p"]
        let overlay = ServiceOverlay(companions: stage)
        let confirms = Confirms()
        let sticky = ServiceProtocol.Present(id: 3, effect: "shake", from: "alpha", sticky: true)
        _ = overlay.takeOnCompanion(sticky, from: confirms.sender("p"))
        #expect(overlay.companionTaking == "p" && overlay.companionWait?.request == sticky)
        let confirm = try #require(stage.confirms["p"])
        confirm()
        confirm()
        #expect(confirms.count == 1)
        #expect(overlay.companionTaking == nil && overlay.companionWait == nil)
        #expect(stage.calls == ["react p shake bubble:true confirm:true", "clearBubble p"])
        // A loud sticky one played across the screen waits beside the cat while it is there.
        #expect(overlay.restsBesideCompanion("p", besideCompanion: true))
        #expect(!overlay.restsBesideCompanion("p", besideCompanion: false) && !overlay.restsBesideCompanion("q", besideCompanion: true))
        overlay.waitBesideCompanion(sticky, from: confirms.sender("p"))
        #expect(overlay.companionTaking == "p" && stage.calls.last == "wait p shake")
    }

    @Test func aWaitBesideACatGoneFromTheSpaceInFrontGoesBackToTheCard() {
        let stage = FakeStage()
        stage.onScreen = ["p"]
        let overlay = ServiceOverlay(companions: stage)
        let confirms = Confirms()
        let sticky = ServiceProtocol.Present(id: 4, effect: "zap", from: "alpha", sticky: true)
        // Nothing waiting: nothing to take back.
        #expect(overlay.takeBackCompanionWait() == nil)
        _ = overlay.takeOnCompanion(sticky, from: confirms.sender("p"))
        // Still there: it stays beside the cat.
        #expect(overlay.takeBackCompanionWait() == nil && overlay.companionTaking == "p")
        // Full screen in front, or another Space: taken back for the card, bubble gone, not confirmed.
        stage.onScreen = []
        let back = overlay.takeBackCompanionWait()
        #expect(back?.request == sticky && back?.sender.id == "p")
        #expect(overlay.companionTaking == nil && overlay.companionWait == nil)
        #expect(stage.calls.last == "clearBubble p" && confirms.count == 0)
        #expect(overlay.takeBackCompanionWait() == nil)
    }

    @Test func aCatGoingEndsWhatItTookAsItsServiceEndingDoes() {
        let stage = FakeStage()
        stage.onScreen = ["p", "q"]
        let overlay = ServiceOverlay(companions: stage)
        let confirms = Confirms()
        let sticky = ServiceProtocol.Present(id: 5, effect: "face", from: "alpha", sticky: true)
        _ = overlay.takeOnCompanion(sticky, from: confirms.sender("p"))
        // Another plugin's cat going (show: false, or its service ended) changes nothing here.
        stage.onGone("q")
        #expect(overlay.companionTaking == "p" && overlay.companionWait != nil)
        // Its own going: over, unconfirmed, and free for the next.
        stage.onGone("p")
        #expect(overlay.companionTaking == nil && overlay.companionWait == nil && confirms.count == 0)
        #expect(overlay.destination(for: sticky, from: confirms.sender("p"), screensAway: false) == .companion)
        overlay.serviceEnded("p")
        #expect(stage.calls.last == "hide p")
    }

    @Test func withoutACatAServiceEndingDoesWhatItDidBefore() {
        // `serviceEnded` (now) against `dismiss(pluginID:)` (the line AppDelegate had), on the same
        // state: nothing waiting, a hidden sticky card of this plugin's, one of another's.
        let request = ServiceProtocol.Present(id: 6, effect: "knock", from: "alpha", sticky: true)
        let confirms = Confirms()
        for waiter in [nil, "p", "q"] as [String?] {
            let before = ServiceOverlay(), now = ServiceOverlay()
            for overlay in [before, now] {
                overlay.waiting = waiter.map { .init(request: request, sender: confirms.sender($0), hidden: true) }
            }
            before.dismiss(pluginID: "p")
            now.serviceEnded("p")
            #expect(before.waiting?.sender.id == now.waiting?.sender.id && before.waiting?.hidden == now.waiting?.hidden)
            #expect(before.panel == nil && now.panel == nil && now.companionTaking == nil && now.companionWait == nil)
        }
        #expect(confirms.count == 0)
    }
}
