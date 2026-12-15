import AppKit
import SwiftUI
import CubiKit

// A `sticky` present: it plays its seconds, then stays at rest until the user clicks 確認 on its
// bubble, and Cubi tells the service that sent it (`confirmed`). Only the bubble takes the mouse: the
// panel lets clicks through except while the pointer is over it, so the rest of the screen works as
// before. Clicking never takes focus from the app in front (the panel never becomes key). The loud one
// plays across the screen, then waits as the card in the corner (beside the plugin's Cubi Cat when that
// took it too, ServiceOverlay+Companion). Locked or asleep, it is put away and
// comes back after; when its service ends, it goes without `confirmed` (nobody to tell).
extension ServiceOverlay {
    struct Waiting {
        let request: ServiceProtocol.Present
        let sender: Sender
        /// The bubble on the screen (AppKit's coordinates), where the mouse may click.
        var bubble: CGRect = .null
        var hidden = false
    }

    /// How often the pointer is checked against the bubble while a sticky card waits.
    static let hoverInterval = 0.05

    /// The card in the corner of `visible`; `frozenAt` draws it still at that moment.
    func card(_ request: ServiceProtocol.Present, from sender: Sender, on visible: CGRect, reduceMotion: Bool,
              frozenAt: Double? = nil) -> NSPanel {
        let panel = ServiceOverlayPanel(contentRect: CGRect(x: visible.maxX - Self.size.width, y: visible.minY,
                                                            width: Self.size.width, height: Self.size.height))
        fill(panel, request, from: sender, reduceMotion: reduceMotion, frozenAt: frozenAt)
        return panel
    }

    private func fill(_ panel: NSPanel, _ request: ServiceProtocol.Present, from sender: Sender, reduceMotion: Bool, frozenAt: Double?) {
        let sticky = request.sticky
        panel.contentView = OverlayHostingView(rootView: ServiceOverlayView(
            request: request, plugin: sender.name, reduceMotion: reduceMotion, frozenAt: frozenAt,
            onConfirm: sticky ? { [weak self, weak panel] in self?.confirm(panel) } : nil,
            onBubble: sticky ? { [weak self, weak panel] rect in self?.bubbleMoved(rect, in: panel) } : nil))
    }

    /// `besideCompanion`: the plugin's Cubi Cat took the loud one too, and it waits beside it rather
    /// than as the card (if it is still up then).
    func stick(_ request: ServiceProtocol.Present, from sender: Sender, panel: NSPanel, screen: NSScreen, reduceMotion: Bool,
               besideCompanion: Bool = false) {
        waiting = Waiting(request: request, sender: sender)
        let loud = request.emphasis == .loud
        if !loud { startHover() }
        let rest = request.seconds + NudgeMotion.settleLength
        closing = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int((loud ? request.seconds : rest) * 1000)))
            guard !Task.isCancelled, let self, self.panel === panel, let waiting = self.waiting else { return }
            // At rest: drawn still from now on (no timeline running while it waits); the loud one
            // becomes the card in the corner of the screen it played on.
            guard loud else { return self.fill(panel, request, from: waiting.sender, reduceMotion: reduceMotion, frozenAt: rest) }
            if self.restsBesideCompanion(waiting.sender.id, besideCompanion: besideCompanion) {
                self.close()
                return self.waitBesideCompanion(request, from: waiting.sender)
            }
            let card = self.card(request, from: waiting.sender, on: screen.visibleFrame, reduceMotion: reduceMotion, frozenAt: rest)
            panel.orderOut(nil)
            panel.contentView = nil
            self.panel = card
            if !waiting.hidden {
                card.orderFrontRegardless()
                self.startHover()
            }
        }
    }

    /// Where a loud sticky one waits once played, decided before anything is drawn: beside the
    /// plugin's Cubi Cat if that took it too and is still on the Space in front; otherwise the card.
    func restsBesideCompanion(_ id: String, besideCompanion: Bool) -> Bool {
        besideCompanion && companions.isOnScreen(id)
    }

    /// 確認 on `shown`: off the screen, then the service hears it.
    func confirm(_ shown: NSPanel?) {
        guard let shown, shown === panel, let waiting else { return }
        close()
        waiting.sender.confirm()
    }

    /// The service of `pluginID` ended: its sticky card goes, unconfirmed.
    func dismiss(pluginID: String) {
        guard waiting?.sender.id == pluginID else { return }
        close()
    }

    /// Locked or asleep: a sticky card is put away until then, any other closes.
    func hideOrClose() {
        guard waiting != nil, let panel else { return close() }
        panel.orderOut(nil)
        panel.ignoresMouseEvents = true
        stopHover()
        waiting?.hidden = true
    }

    /// Unlocked or awake again: the sticky card comes back where it was, or to the main screen's
    /// corner if that screen is gone. `unlocked`: called for the unlock notification, which is proof
    /// enough; the session's locked flag may not have cleared yet, and asking it then would keep the
    /// card away for good (and every present after it unavailable).
    func bringBack(unlocked: Bool = false) {
        guard waiting?.hidden == true, !screensAsleep, unlocked || !Self.screenLocked(), let panel else { return }
        if !NSScreen.screens.contains(where: { $0.frame.intersects(panel.frame) }), let main = NSScreen.main ?? NSScreen.screens.first {
            panel.setFrameOrigin(CGPoint(x: main.visibleFrame.maxX - panel.frame.width, y: main.visibleFrame.minY))
        }
        waiting?.hidden = false
        panel.orderFrontRegardless()
        startHover()
    }

    func bubbleMoved(_ rect: CGRect, in shown: NSPanel?) {
        guard let shown, shown === panel, waiting != nil else { return }
        // The view's top-left coordinates on the panel's frame, which AppKit counts from the bottom.
        waiting?.bubble = CGRect(x: shown.frame.minX + rect.minX, y: shown.frame.maxY - rect.maxY,
                                 width: rect.width, height: rect.height)
    }

    func startHover() {
        stopHover()
        hover = Timer.scheduledTimer(withTimeInterval: Self.hoverInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.track() }
        }
    }

    func stopHover() {
        hover?.invalidate()
        hover = nil
    }

    /// The panel takes the mouse only while the pointer is over the bubble (a few points around it).
    private func track() {
        guard let panel, let waiting, !waiting.hidden else { return }
        let over = waiting.bubble.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
    }
}

/// Takes the first click, though its panel is never key: 確認 works at once, without focusing Cubi.
final class OverlayHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
