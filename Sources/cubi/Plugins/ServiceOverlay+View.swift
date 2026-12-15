import AppKit
import SwiftUI
import CubiKit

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
        super.appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Part of the island's look (OverlayPanel.appearance): always dark (set in init), whatever Cubi's
    /// appearance; setting it later does nothing. Overriding only the getter does not work: AppKit's
    /// effectiveAppearance does not go through it (tried 12-15).
    override var appearance: NSAppearance? {
        get { super.appearance }
        set {}
    }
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
