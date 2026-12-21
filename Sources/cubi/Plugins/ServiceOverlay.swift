import AppKit
import SwiftUI
import CubiKit

/// What a plugin service's `present` asks for (stable since 0.4): a round Cubi coming into the bottom-right
/// corner of the screen under the mouse with a speech bubble, no frame (the knock bounces in, the zap
/// rolls in, the shake peeks in from the edge, Cubi Cat throws up a rainbow for the face), or with
/// `emphasis: loud` a giant Cubi across that screen (ServiceLoudView), for the seconds it asks
/// (ServiceProtocol.presentSeconds), with the effect's sound and its message if any. It never takes
/// focus and lets clicks through. The plugin's name is on it, so a service cannot pass it off as
/// something of the system's. It goes as soon as the screen locks or sleeps; a `sticky` one waits
/// for 確認 instead (ServiceOverlay+Sticky).
@MainActor
final class ServiceOverlay {
    /// The panel, against the right and bottom of the visible frame (never over the Dock or the menu
    /// bar): room above for the bounce and at the edge for the roll and the peek. The window clips what
    /// is outside it, so nothing is drawn on a screen next to this one.
    static let size = CGSize(width: 420, height: 300)

    /// Who asked: the plugin's id (its card goes when its service ends), its name (on the card), and
    /// how to tell that service its sticky one was confirmed.
    struct Sender {
        let id: String
        let name: String
        let confirm: () -> Void
    }

    var panel: NSPanel?
    var closing: Task<Void, Never>?
    var screensAsleep = false
    /// The sticky card waiting for 確認, and the timer that lets the mouse reach its bubble.
    var waiting: Waiting?
    var hover: Timer?
    /// The services' Cubi Cats on the desktop, and the plugin whose one is taking a present (or
    /// waiting for its 確認) now: busy meanwhile, as with a card (ServiceOverlay+Companion).
    let companions: CompanionStage
    var companionTaking: String?
    var companionClosing: Task<Void, Never>?
    /// How a present's seconds on the cat are waited out: Task.sleep in the app, a test's own clock in
    /// tests. Runs inside companionClosing, so cancelling that ends the wait at once, as Task.sleep does.
    typealias Wait = @Sendable (Duration) async -> Void
    static let sleeping: Wait = { try? await Task.sleep(for: $0) }
    let wait: Wait
    /// A sticky one waiting for 確認 beside the companion (and who sent it), to move to the card if
    /// the companion goes off the Space in front.
    var companionWait: (request: ServiceProtocol.Present, sender: Sender)?
    private var observers: [NSObjectProtocol] = []
    private var lockObservers: [NSObjectProtocol] = []

    /// `companions`: the services' Cubi Cats; none until they are drawn. `wait`: see Wait.
    init(companions: CompanionStage = NoCompanions(), wait: @escaping Wait = ServiceOverlay.sleeping) {
        self.companions = companions
        self.wait = wait
        companions.onGone = { [weak self] in self?.companionGone($0) }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.moveCompanionWaitIfHidden() }
        })
        observers.append(center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screensAsleep = true
                self?.hideOrClose()
            }
        })
        observers.append(center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screensAsleep = false
                self?.bringBack()
            }
        })
        let distributed = DistributedNotificationCenter.default()
        lockObservers.append(distributed.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hideOrClose() }
        })
        lockObservers.append(distributed.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.bringBack(unlocked: true) }
        })
    }

    /// Where a present goes, decided before anything is drawn: refused (as `presented` says why), to
    /// the plugin's Cubi Cat, or to the card (the loud one across the screen), the cat taking it too.
    enum Destination: Equatable {
        case refused(String)
        case companion
        case card(alsoCompanion: Bool)
    }

    func destination(for request: ServiceProtocol.Present, from sender: Sender, screensAway: Bool) -> Destination {
        if let refusal = PresentGate.refusal(stickyPutAway: waiting?.hidden == true, cardUp: panel != nil,
                                             companionTaking: companionTaking != nil, screensAway: screensAway) {
            return .refused(refusal)
        }
        switch CompanionRoute.of(loud: request.emphasis == .loud, companionOnScreen: companions.isOnScreen(sender.id)) {
        case .companion: return .companion
        case .loudAndCompanion: return .card(alsoCompanion: true)
        case .overlay: return .card(alsoCompanion: false)
        }
    }

    /// nil when it is on screen; otherwise why not, as `presented` says it: "busy" (one is up, no
    /// queue) or "unavailable" (screen locked or asleep, no screen, or a sticky one put away until then).
    func show(_ request: ServiceProtocol.Present, from sender: Sender) -> String? {
        moveCompanionWaitIfHidden()
        let alsoCompanion: Bool
        switch destination(for: request, from: sender, screensAway: screensAsleep || Self.screenLocked()) {
        case .refused(let why): return why
        case .companion: return takeOnCompanion(request, from: sender)
        case .card(let also): alsoCompanion = also
        }
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? screens.first else { return "unavailable" }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if alsoCompanion { companions.react(sender.id, to: request, bubble: false, confirm: nil) }
        let panel: NSPanel
        if request.emphasis == .loud {
            panel = ServiceOverlayPanel(contentRect: screen.frame)
            panel.contentView = OverlayHostingView(rootView: ServiceLoudView(request: request, plugin: sender.name, screen: screen.frame.size,
                                                                             reduceMotion: reduceMotion))
        } else {
            panel = card(request, from: sender, on: screen.visibleFrame, reduceMotion: reduceMotion)
        }
        panel.orderFrontRegardless()
        self.panel = panel
        // The Cubi makes its face once it is in: the sound comes with that, if it is still up by then.
        let cue = Self.cue(effect: request.effect)
        let rolling = request.emphasis == .loud
            ? (reduceMotion ? 0 : NudgeMotion.rollTime(total: request.seconds))
            : NudgeMotion.entrance(effect: request.effect, total: request.seconds, reduceMotion: reduceMotion)
        if rolling > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + rolling) { [weak self] in
                MainActor.assumeIsolated { if self?.panel === panel { Sounds.play(cue) } }
            }
        } else {
            Sounds.play(cue)
        }
        if request.sticky {
            stick(request, from: sender, panel: panel, screen: screen, reduceMotion: reduceMotion, besideCompanion: alsoCompanion)
        } else {
            closing = Task { @MainActor [weak self] in
                // Busy for all of it: the service times the next one by the same seconds. Cancelled or
                // not, the wait ends in closing this panel.
                try? await Task.sleep(for: .milliseconds(Int(request.seconds * 1000)))
                self?.close(panel)
            }
        }
        return nil
    }

    /// Off screen now (`shown`: only if that one is still up).
    func close(_ shown: NSPanel? = nil) {
        guard let panel, shown == nil || shown === panel else { return }
        closing?.cancel()
        closing = nil
        stopHover()
        waiting = nil
        panel.orderOut(nil)
        panel.contentView = nil
        self.panel = nil
    }

    /// The sound an effect makes: its own for knock and zap, thud for shake, Purr for the face.
    static func cue(effect: String) -> Sounds.Cue {
        switch effect {
        case "face": .face
        case "shake": .thud
        default: cue(sound: effect)
        }
    }

    /// One of ServiceProtocol.sounds as a cue.
    static func cue(sound: String) -> Sounds.Cue {
        switch sound {
        case "knock": .knock
        case "zap": .zap
        default: .thud
        }
    }

    /// The Cubi's colour: the service's palette index, or the effect's own (amber knock, yellow otherwise).
    static func cubiColor(_ index: Int?, effect: String) -> RGB {
        SessionPalette.colors[index.flatMap { SessionPalette.colors.indices.contains($0) ? $0 : nil } ?? (effect == "knock" ? 1 : 7)]
    }

    static func title(effect: String, from: String) -> String {
        switch effect {
        case "knock": "\(from) 在敲你的門"
        case "shake": "\(from) 震了你一下"
        case "face": "\(from) 對你做鬼臉"
        default: "\(from) 戳了你一下"
        }
    }

    static func screenLocked() -> Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}
