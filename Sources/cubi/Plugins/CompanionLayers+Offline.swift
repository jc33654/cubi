import AppKit
import SwiftUI
import QuartzCore
import CubiKit

/// CompanionLayers offline: the layers set to one moment and pictured (--render-island companion-layers),
/// and each part drawn once in the rest pose. Moved here from CompanionLayers.swift as they were.
extension CompanionLayers {
    // MARK: - Offline

    /// The layers set to CompanionMotion.idle at `t`, with no animation: what an offline picture shows.
    func set(at t: Double) {
        let v = CompanionKeyframes.values(at: t)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        resetInput()
        tail.transform = CATransform3DMakeRotation(-CGFloat(v.tail), 0, 0, 1)   // BotPainter turns clockwise; CA's z is counter-clockwise
        eyesOpen.transform = CATransform3DMakeScale(1, v.eyeScaleY, 1)
        eyesOpen.opacity = v.arc ? 0 : 1
        eyesArc.opacity = v.arc ? 1 : 0
        container.transform = containerTransform(scaleX: v.scaleX, scaleY: v.scaleY, bodyDY: v.bodyDY)
        CATransaction.commit()
    }

    /// One picture of the layers' model values, `box` points square at `scale` (animations are not in it).
    func picture(scale: CGFloat) -> CGImage? {
        let px = Int(Self.box * scale)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        stage.render(in: ctx)
        return ctx.makeImage()
    }

    /// One part drawn in the rest pose as NudgeCubi draws a cat: on a `box` canvas, the body's `side`
    /// canvas in its middle. No shadow: the container has the cat's one.
    static func image(_ pose: BotPose, color: RGB, parts: BotPainter.Parts, scale: CGFloat) -> CGImage? {   // not private only because CompanionLayers is split across files: from its init, nowhere else
        let box = Self.box, side = Self.side
        let canvas = Canvas { ctx, size in
            ctx.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
            BotPainter.draw(pose, color: color, shape: .circle, in: &ctx, size: CGSize(width: side, height: side), parts: parts)
        }
        .frame(width: box, height: box)
        let renderer = ImageRenderer(content: canvas)
        renderer.scale = scale
        return renderer.cgImage
    }
}
