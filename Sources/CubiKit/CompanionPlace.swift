import CoreGraphics
import Foundation

/// Where a service's companion (Cubi Cat on the desktop) stands: where the user last left it, kept
/// whole on the screen it is on. With nowhere left (first time, or its display gone) it stands in the
/// main screen's bottom-right corner above where the cards come up, clear of any other companion, and
/// stays there (it does not jump back when that display returns: the caller keeps the new place).
/// Rectangles in AppKit's screen coordinates (origin bottom-left).
public enum CompanionPlace {
    /// Off the edges of the visible frame, as LAN Nudge's own pet.
    public static let margin: CGFloat = 16

    /// A display: all of it, and the part not under the menu bar or the Dock.
    public struct Screen: Sendable {
        public let frame: CGRect
        public let visible: CGRect
        public init(frame: CGRect, visible: CGRect) {
            self.frame = frame
            self.visible = visible
        }
    }

    /// The origin for a companion `size` big: `saved` kept whole in the visible part of the screen
    /// its middle is on (dropped on the Dock, it stands just above it); otherwise, in `main` (the main
    /// screen's visible part), at its right edge above `cards` (the corner the cards take), and left
    /// of each other companion in `taken` that is already there.
    public static func origin(saved: CGPoint?, size: CGSize, screens: [Screen], main: CGRect, cards: CGSize, taken: [CGRect] = []) -> CGPoint {
        if let saved {
            let middle = CGPoint(x: saved.x + size.width / 2, y: saved.y + size.height / 2)
            if let screen = screens.first(where: { $0.frame.contains(middle) })?.visible {
                return CGPoint(x: min(max(saved.x, screen.minX), screen.maxX - size.width),
                               y: min(max(saved.y, screen.minY), screen.maxY - size.height))
            }
        }
        let y = min(main.minY + cards.height, main.maxY - size.height)
        var x = main.maxX - margin - size.width
        while x > main.minX, taken.contains(where: { $0.intersects(CGRect(x: x, y: y, width: size.width, height: size.height)) }) {
            x -= size.width
        }
        return CGPoint(x: max(x, main.minX), y: y)
    }
}

/// A service's `companion` lines taken at most once per `interval`: one asked sooner waits until
/// the interval is up and then only the last asked is applied, so a service flipping it on and off
/// cannot make Cubi Cat flash (its lines are allowed ServiceProtocol.linesPerSecond a second).
public struct CompanionPace: Sendable {
    public static let interval: Duration = .seconds(1)
    private var last: ContinuousClock.Instant?

    public init() {}

    /// nil: apply it now (counted as applied at `now`); otherwise wait that long, then apply the
    /// latest asked and say so with `applied(at:)`.
    public mutating func ask(at now: ContinuousClock.Instant) -> Duration? {
        if let last, now - last < Self.interval { return Self.interval - (now - last) }
        last = now
        return nil
    }

    public mutating func applied(at now: ContinuousClock.Instant) { last = now }
}

/// Why a `present` is not shown, as `presented` says it, before anything is drawn: "unavailable"
/// while a sticky card is put away (locked, asleep) or the screens are away; "busy" while a card is up
/// or a Cubi Cat is taking one (or waiting for its 確認): one at a time, no queue. nil: show it.
public enum PresentGate {
    public static func refusal(stickyPutAway: Bool, cardUp: Bool, companionTaking: Bool, screensAway: Bool) -> String? {
        if stickyPutAway { return "unavailable" }
        if cardUp || companionTaking { return "busy" }
        return screensAway ? "unavailable" : nil
    }
}

/// How a service's `present` is shown when that plugin may have a companion up (decision D5 iii):
/// the companion takes it in place of the card; a loud one still crosses the screen, the companion
/// taking it too, and waits for 確認 beside the companion. Without a companion on the current Space
/// (none asked for, or a full-screen app in front) everything is as before.
public enum CompanionRoute: Equatable, Sendable {
    /// The card in the corner, or the giant one across the screen: no companion involved.
    case overlay
    /// The companion takes it, its bubble beside it.
    case companion
    /// The giant one across the screen, and the companion takes it at the same time.
    case loudAndCompanion

    public static func of(loud: Bool, companionOnScreen: Bool) -> CompanionRoute {
        guard companionOnScreen else { return .overlay }
        return loud ? .loudAndCompanion : .companion
    }

    /// Where a sticky one waits for 確認 once played: beside the companion whenever it took it.
    public var waitsBesideCompanion: Bool { self != .overlay }

    /// A sticky one waiting beside the companion moves to the card the moment the companion is not
    /// on the Space in front (a full-screen app, another Space): it must stay where it can be seen
    /// and clicked. Asked as it comes in, when the giant one is done, and whenever the Space changes.
    public static func waitMovesToCard(waitingBesideCompanion: Bool, companionOnScreen: Bool) -> Bool {
        waitingBesideCompanion && !companionOnScreen
    }
}
