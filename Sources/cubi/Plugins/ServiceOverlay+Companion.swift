import AppKit
import CubiKit

// A plugin's Cubi Cat on the desktop (CompanionStage) takes that plugin's presents in place of the card
// (CompanionRoute): it reacts where it stands, its bubble beside it, the sound as the card's. A loud
// one still crosses the screen, the cat reacting too, and a sticky loud one then waits beside the cat.
// Busy for the present's seconds, a sticky one until 確認, as the card; when the cat goes (its service
// hid it or ended), so does what it was taking, unconfirmed.
extension ServiceOverlay {
    func takeOnCompanion(_ request: ServiceProtocol.Present, from sender: Sender) -> String? {
        let id = sender.id
        companionTaking = id
        let confirm: (() -> Void)? = request.sticky ? { [weak self] in self?.confirmOnCompanion(id, sender) } : nil
        companions.react(id, to: request, bubble: true, confirm: confirm)
        if request.sticky { companionWait = (request, sender) }
        Sounds.play(Self.cue(effect: request.effect))
        companionClosing?.cancel()
        companionClosing = request.sticky ? nil : Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(request.seconds * 1000)))
            guard !Task.isCancelled, let self, self.companionTaking == id else { return }
            self.companionTaking = nil
        }
        return nil
    }

    /// A sticky loud one, played across the screen, now waiting for 確認 beside the cat.
    func waitBesideCompanion(_ request: ServiceProtocol.Present, from sender: Sender) {
        let id = sender.id
        companionTaking = id
        companionWait = (request, sender)
        companions.wait(id, for: request) { [weak self] in self?.confirmOnCompanion(id, sender) }
    }

    /// The companion a sticky one waits beside is off the Space in front: the card in the corner
    /// waits for its 確認 instead, at rest, as a sticky card does (CompanionRoute.waitMovesToCard).
    func moveCompanionWaitIfHidden() {
        guard let wait = takeBackCompanionWait() else { return }
        let screens = NSScreen.screens
        guard panel == nil, let screen = screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? screens.first else { return }
        let rest = wait.request.seconds + NudgeMotion.settleLength
        let card = card(wait.request, from: wait.sender, on: screen.visibleFrame,
                        reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, frozenAt: rest)
        panel = card
        waiting = Waiting(request: wait.request, sender: wait.sender)
        if screensAsleep || Self.screenLocked() {
            waiting?.hidden = true
        } else {
            card.orderFrontRegardless()
            startHover()
        }
    }

    /// The wait beside the companion, taken back from it when the companion is off the Space in
    /// front (nil while it is there, or nothing waits): its bubble cleared, nobody taking a present.
    func takeBackCompanionWait() -> (request: ServiceProtocol.Present, sender: Sender)? {
        guard let wait = companionWait,
              CompanionRoute.waitMovesToCard(waitingBesideCompanion: true, companionOnScreen: companions.isOnScreen(wait.sender.id)) else { return nil }
        companions.clearBubble(wait.sender.id)
        companionTaking = nil
        companionWait = nil
        companionClosing?.cancel()
        return wait
    }

    func confirmOnCompanion(_ id: String, _ sender: Sender) {
        guard companionTaking == id else { return }
        companionTaking = nil
        companionWait = nil
        companionClosing?.cancel()
        companions.clearBubble(id)
        sender.confirm()
    }

    /// A service's `companion` line.
    func companion(_ id: String, name: String, show: Bool, color: Int?) {
        companions.ask(id, name: name, show: show, color: color)
    }

    func companionGone(_ id: String) {
        guard companionTaking == id else { return }
        companionTaking = nil
        companionWait = nil
        companionClosing?.cancel()
    }

    /// The plugin's service ended: its sticky card goes, and its companion.
    func serviceEnded(_ id: String) {
        dismiss(pluginID: id)
        companions.hide(id)
    }
}
