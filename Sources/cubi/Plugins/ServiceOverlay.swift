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
    private var observers: [NSObjectProtocol] = []
    private var lockObservers: [NSObjectProtocol] = []

    init() {
        let center = NSWorkspace.shared.notificationCenter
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

    /// nil when it is on screen; otherwise why not, as `presented` says it: "busy" (one is up, no
    /// queue) or "unavailable" (screen locked or asleep, no screen, or a sticky one put away until then).
    func show(_ request: ServiceProtocol.Present, from sender: Sender) -> String? {
        if waiting?.hidden == true { return "unavailable" }
        guard panel == nil else { return "busy" }
        guard !screensAsleep, !Self.screenLocked() else { return "unavailable" }
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? screens.first else { return "unavailable" }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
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
            stick(request, from: sender, panel: panel, screen: screen, reduceMotion: reduceMotion)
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

/// Transparent, click-through, never key or main, on every Space and over full-screen apps.
final class ServiceOverlayPanel: NSPanel {
    init(contentRect: CGRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The frameless nudge: the Cubi comes in (NudgeMotion.enter), the bubble pops out once it is in,
/// the effect's face follows, and the whole fades over the last moment of its seconds. `frozenAt`
/// draws one moment (the offline picture); with Reduce Motion, the still frame.
struct ServiceOverlayView: View {
    let request: ServiceProtocol.Present
    let plugin: String
    let reduceMotion: Bool
    var frozenAt: Double? = nil
    /// A `sticky` present: no fading, a 確認 on the bubble that calls this.
    var onConfirm: (() -> Void)? = nil
    /// Where the bubble is, in the view's top-left coordinates, as it moves: the mouse may reach it.
    var onBubble: ((CGRect) -> Void)? = nil
    @State private var start = Date()

    static let diameter: CGFloat = 60

    var body: some View {
        if let frozenAt {
            moment(frozenAt)
        } else {
            TimelineView(.animation(paused: reduceMotion)) { context in
                moment(reduceMotion ? 0 : context.date.timeIntervalSince(start))
            }
        }
    }

    private var effect: String { request.effect }
    private var entrance: Double { NudgeMotion.entrance(effect: effect, total: request.seconds, reduceMotion: reduceMotion) }

    private func moment(_ t: Double) -> some View {
        let side = Self.diameter / 0.8
        let enter = NudgeMotion.enter(effect: effect, at: t, total: request.seconds, diameter: Self.diameter, reduceMotion: reduceMotion)
        let since = max(0, t - entrance)
        var pose = NudgeMotion.pose(effect: effect, at: since, reduceMotion: reduceMotion)
        var rainbow = NudgeMotion.Rainbow()
        // The face: Cubi Cat, at rest as it comes in like the knock, then throwing up.
        if effect == "face" {
            (pose, rainbow) = NudgeMotion.face(at: since, length: NudgeMotion.faceLength(total: request.seconds, reduceMotion: reduceMotion),
                                               reduceMotion: reduceMotion)
        }
        pose.tilt += enter.angle
        pose.scaleY *= enter.squash
        pose.scaleX *= 2 - enter.squash
        // The shake: the Cubi wobbles itself when the service could not shake the real window.
        let wobble = effect == "shake" && !request.windowShaken ? NudgeMotion.shakeOffset(at: since, reduceMotion: reduceMotion) * 0.6 : 0
        if effect == "shake" && request.windowShaken { pose.tilt = enter.angle }
        let cubi = NudgeCubi(pose: pose, color: ServiceOverlay.cubiColor(request.color, effect: effect),
                             glow: effect == "zap" ? NudgeMotion.glow(at: since, reduceMotion: reduceMotion) : 0)
            .frame(width: side, height: side)
            .rainbowMouth()
            .offset(x: enter.dx + wobble, y: enter.dy)
        let popped = reduceMotion ? 1 : NudgeMotion.pop(at: t, start: entrance)
        let bubble = NudgeBubble(title: ServiceOverlay.title(effect: effect, from: request.from), message: request.message,
                                 plugin: plugin, tail: effect == "zap" ? .bottom : .trailing, onConfirm: onConfirm)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onBubble?($0) }
            .scaleEffect(popped, anchor: effect == "zap" ? .bottomTrailing : .trailing)
            .opacity(popped > 0 ? 1 : 0)
        return Group {
            switch effect {
            case "zap":
                VStack(alignment: .trailing, spacing: 2) {
                    // Off the edge a little, so its right corners show however wide it gets.
                    bubble.padding(.trailing, 12)
                    cubi.padding(.trailing, 18)
                }
                // The glow reaches past the Cubi (NudgeCubi.glowReach): room for it below as at the right.
                .padding(.bottom, 20)
            case "shake":
                // Peeking: a third of it past the screen's edge; a sticky one slides in once its time is up.
                HStack(alignment: .center, spacing: 0) {
                    bubble.padding(.trailing, 10)
                    cubi.offset(x: side * 0.3 * NudgeMotion.peek(at: t, total: request.seconds, sticky: onConfirm != nil,
                                                                 reduceMotion: reduceMotion))
                }
                .padding(.bottom, 40)
            default:
                HStack(alignment: .bottom, spacing: 4) {
                    bubble.padding(.bottom, 14)
                    cubi
                }
                // Cubi Cat's tail curls up on its right.
                .padding(.trailing, effect == "face" ? 28 : 14)
                .padding(.bottom, 8)
            }
        }
        .rainbow(rainbow, pose: pose)
        .opacity(reduceMotion || onConfirm != nil ? 1 : NudgeMotion.fade(at: t, total: request.seconds))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}
