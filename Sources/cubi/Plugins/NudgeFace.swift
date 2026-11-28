import SwiftUI
import CubiKit

// The face (做鬼臉, a service's `face`): Cubi Cat throws up a rainbow (NudgeMotion.face), from its mouth
// straight down to a puddle at its feet. It is drawn over the whole overlay, in front of the Cubi Cat,
// not in the Cubi's canvas, which would clip the puddle.

private struct CatMouthKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

extension View {
    /// Marks this view, a NudgeCubi framed as it is drawn, as the Cubi Cat the rainbow comes out of.
    func rainbowMouth() -> some View {
        anchorPreference(key: CatMouthKey.self, value: .bounds) { $0 }
    }

    /// Draws `r` from the marked Cubi Cat's mouth (in `pose`) down to its feet.
    func rainbow(_ r: NudgeMotion.Rainbow, pose: BotPose) -> some View {
        overlayPreferenceValue(CatMouthKey.self) { anchor in
            GeometryReader { g in
                if let anchor, r.reach > 0 || r.splash > 0 {
                    let cat = g[anchor]
                    let mouth = BotPainter.mouth(pose, size: cat.size)
                    Canvas { ctx, _ in
                        RainbowPainter.draw(r, from: CGPoint(x: cat.minX + mouth.center.x, y: cat.minY + mouth.center.y),
                                            mouthWidth: mouth.width, groundY: cat.minY + BotPainter.feet(size: cat.size), in: &ctx)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}
