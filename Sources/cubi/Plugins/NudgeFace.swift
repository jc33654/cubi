import SwiftUI
import CubiKit

// The face (做鬼臉, a service's `face`): Cubi Cat throws up a rainbow (NudgeMotion.face). The rainbow is
// drawn over the whole overlay, not in the Cubi's canvas, which would clip it.

/// The face on the card: the bubble pops up first, Cubi Cat bounces onto its top-right corner and
/// throws up past the bubble's right edge, down to the bottom of the panel.
struct FaceCard: View {
    let request: ServiceProtocol.Present
    let plugin: String
    let reduceMotion: Bool
    let t: Double
    var onConfirm: (() -> Void)? = nil
    var onBubble: ((CGRect) -> Void)? = nil

    /// Room right of the bubble for the rainbow and its puddle.
    static let lane: CGFloat = 84
    static let lean: CGFloat = 30

    var body: some View {
        let d = ServiceOverlayView.diameter, side = d / 0.8
        let total = request.seconds
        let entrance = NudgeMotion.entrance(effect: "face", total: total, reduceMotion: reduceMotion)
        let enter = NudgeMotion.enter(effect: "face", at: t, total: total, diameter: d, reduceMotion: reduceMotion)
        var (pose, rainbow) = NudgeMotion.face(at: t - entrance, length: NudgeMotion.faceLength(total: total, reduceMotion: reduceMotion),
                                               reduceMotion: reduceMotion)
        if t < entrance {
            pose = BotPose()
            pose.cat = CatPose()
        }
        pose.tilt += enter.angle
        pose.scaleY *= enter.squash
        pose.scaleX *= 2 - enter.squash
        let popped = reduceMotion ? 1 : NudgeMotion.pop(at: t, start: 0)
        return NudgeBubble(title: ServiceOverlay.title(effect: "face", from: request.from), message: request.message,
                           plugin: plugin, onConfirm: onConfirm)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onBubble?($0) }
            .scaleEffect(popped, anchor: .bottomTrailing)
            .opacity(popped > 0 ? 1 : 0)
            .overlay(alignment: .topTrailing) {
                NudgeCubi(pose: pose, color: ServiceOverlay.cubiColor(request.color, effect: "face"))
                    .frame(width: side, height: side)
                    // Sitting on the bubble's top, a little in from its right end.
                    .alignmentGuide(.top) { $0[.top] + side * 0.98 - 3 }
                    .alignmentGuide(.trailing) { $0[.trailing] - (side * 0.5 - 8) }
                    .rainbowMouth()
                    .offset(x: enter.dx, y: enter.dy)
            }
            .padding(.trailing, Self.lane)
            // As high as the knock's bubble, so its shadow stays inside the panel.
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .rainbow(rainbow, pose: pose, lean: Self.lean, ground: 12)
            .opacity(reduceMotion || onConfirm != nil ? 1 : NudgeMotion.fade(at: t, total: total))
    }
}

private struct CatMouthKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

extension View {
    /// Marks this view, a NudgeCubi framed as it is drawn, as the Cubi Cat the rainbow comes out of.
    func rainbowMouth() -> some View {
        anchorPreference(key: CatMouthKey.self, value: .bounds) { $0 }
    }

    /// Draws `r` from the marked Cubi Cat's mouth (in `pose`) down to this view's bottom, less `ground`.
    func rainbow(_ r: NudgeMotion.Rainbow, pose: BotPose, lean: CGFloat, ground: CGFloat = 0) -> some View {
        overlayPreferenceValue(CatMouthKey.self) { anchor in
            GeometryReader { g in
                if let anchor, r.reach > 0 || r.splash > 0 {
                    let cat = g[anchor]
                    let mouth = BotPainter.mouth(pose, size: cat.size)
                    Canvas { ctx, _ in
                        RainbowPainter.draw(r, from: CGPoint(x: cat.minX + mouth.center.x, y: cat.minY + mouth.center.y),
                                            mouthWidth: mouth.width, groundY: g.size.height - ground, lean: lean, in: &ctx)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}
