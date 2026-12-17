import SwiftUI
import CubiKit

// Cubi Cat's ears and tail, and the open mouth of a service's face (NudgeMotion.face), with where its
// rainbow starts and lands.
// Ears and tail reach outside the canvas BotPainter is given: the caller leaves room (NudgeCubi).
extension BotPainter {
    /// The body's size and centre in a canvas. It sits in the lower 80 % so badges, sparks and "z"s
    /// above it are not clipped.
    static func bodyGeometry(_ pose: BotPose, size: CGSize) -> (w: CGFloat, h: CGFloat, cx: CGFloat, cy: CGFloat) {
        (size.width * 0.8 * pose.scaleX, size.height * 0.8 * pose.scaleY,
         size.width / 2 + pose.bodyDX * size.width, size.height * 0.58 + pose.bodyDY * size.height)
    }

    /// The mouth's centre in the canvas, tilt included, and how much of the screen's width it spans
    /// between its ends: the rainbow comes out there and never past either end.
    static func mouth(_ pose: BotPose, size: CGSize) -> (center: CGPoint, width: CGFloat) {
        let (w, h, cx, cy) = bodyGeometry(pose, size: size)
        let r = mouthRect(max(pose.mouthOpen, 0.01), face: CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h))
        let dx = r.midX - cx, dy = r.midY - cy, a = pose.tilt
        return (CGPoint(x: cx + dx * cos(a) - dy * sin(a), y: cy + dx * sin(a) + dy * cos(a)), r.width * abs(cos(a)))
    }

    /// Where the face's puddle lies in a canvas `size`: under the body at rest, so it holds still
    /// while the body heaves.
    static func feet(size: CGSize) -> CGFloat {
        let (_, h, _, cy) = bodyGeometry(BotPose(), size: size)
        return cy + h / 2
    }

    /// A wide rounded box, about half the face across, as tall as it is open.
    private static func mouthRect(_ open: Double, face: CGRect) -> CGRect {
        let w = face.width * 0.46 * (0.7 + 0.3 * open), h = face.height * 0.17 * open
        return CGRect(x: face.midX - w / 2, y: face.midY + face.height * 0.2 - h / 2, width: w, height: h)
    }

    /// One dark block, level.
    static func drawMouth(_ open: Double, face: CGRect, in c: inout GraphicsContext) {
        let r = mouthRect(open, face: face)
        c.fill(Path(roundedRect: r, cornerRadius: min(r.width, r.height) * 0.4), with: .color(Color(red: 0.08, green: 0.09, blue: 0.14)))
    }

    /// The tail, drawn before the body so it comes out from behind it: on the right, one smooth arc out and up.
    static func drawCatTail(_ cat: CatPose, color: RGB, body: CGRect, in c: inout GraphicsContext) {
        let w = body.width, h = body.height
        let outline = Color.black.opacity(0.18)

        let root = CGPoint(x: body.midX + w * 0.36, y: body.midY + h * 0.22)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: body.midX + w * x, y: body.midY + h * y) }
        var tail = Path()
        tail.move(to: root)
        tail.addCurve(to: at(0.6, -0.34), control1: at(0.66, 0.24), control2: at(0.7, -0.1))
        var t = c
        t.translateBy(x: root.x, y: root.y)
        t.rotate(by: .radians(cat.tail))
        t.translateBy(x: -root.x, y: -root.y)
        t.stroke(tail, with: .color(outline), style: StrokeStyle(lineWidth: w * 0.15, lineCap: .round))
        t.stroke(tail, with: .color(swift(color.adjusted(by: -0.04))), style: StrokeStyle(lineWidth: w * 0.11, lineCap: .round))
    }

    /// The ears, drawn before the body too, so they come out from behind it.
    static func drawCatEars(_ cat: CatPose, color: RGB, body: CGRect, in c: inout GraphicsContext) {
        let w = body.width, h = body.height
        let outline = Color.black.opacity(0.18)
        let back = max(0, min(1, cat.earsBack))
        for sign in [-1.0, 1.0] {
            let at = (0.55 + 0.35 * back) * sign, points = (0.5 + 0.95 * back) * sign
            let dir = CGPoint(x: sin(points), y: -cos(points)), across = CGPoint(x: cos(points), y: sin(points))
            let base = CGPoint(x: body.midX + w * 0.5 * sin(at) - dir.x * h * 0.06, y: body.midY - h * 0.5 * cos(at) - dir.y * h * 0.06)
            let length = h * (0.4 - 0.1 * back)
            func ear(_ half: CGFloat, _ long: CGFloat, from b: CGPoint) -> Path {
                roundedPolygon([CGPoint(x: b.x - across.x * half, y: b.y - across.y * half),
                                CGPoint(x: b.x + dir.x * long, y: b.y + dir.y * long),
                                CGPoint(x: b.x + across.x * half, y: b.y + across.y * half)], radius: w * 0.05)
            }
            let outer = ear(w * 0.2, length, from: base)
            c.fill(outer, with: .color(swift(color.adjusted(by: 0.12))))
            c.stroke(outer, with: .color(outline), lineWidth: w * 0.03)
            let inner = CGPoint(x: base.x + dir.x * h * 0.06, y: base.y + dir.y * h * 0.06)
            c.fill(ear(w * 0.11, length * 0.62, from: inner), with: .color(swift(color.adjusted(by: -0.18))))
        }
    }
}
