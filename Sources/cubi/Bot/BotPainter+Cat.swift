import SwiftUI
import CubiKit

// Cubi Cat's ears and tail, and the open mouth of a service's face (NudgeMotion.face).
// Ears and tail reach outside the canvas BotPainter is given: the caller leaves room (NudgeCubi).
extension BotPainter {
    /// The body's size and centre in a canvas. It sits in the lower 80 % so badges, sparks and "z"s
    /// above it are not clipped.
    static func bodyGeometry(_ pose: BotPose, size: CGSize) -> (w: CGFloat, h: CGFloat, cx: CGFloat, cy: CGFloat) {
        (size.width * 0.8 * pose.scaleX, size.height * 0.8 * pose.scaleY,
         size.width / 2 + pose.bodyDX * size.width, size.height * 0.58 + pose.bodyDY * size.height)
    }

    /// The mouth's centre and width in the canvas, tilt included: where the rainbow comes out.
    static func mouth(_ pose: BotPose, size: CGSize) -> (center: CGPoint, width: CGFloat) {
        let (w, h, cx, cy) = bodyGeometry(pose, size: size)
        let r = mouthRect(max(pose.mouthOpen, 0.01), face: CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h))
        let dx = r.midX - cx, dy = r.midY - cy, a = pose.tilt
        return (CGPoint(x: cx + dx * cos(a) - dy * sin(a), y: cy + dx * sin(a) + dy * cos(a)), r.width)
    }

    private static func mouthRect(_ open: Double, face: CGRect) -> CGRect {
        let w = face.width * 0.26 * (0.6 + 0.4 * open), h = face.height * 0.24 * open
        return CGRect(x: face.midX - w / 2, y: face.midY + face.height * 0.24 - h / 2, width: w, height: h)
    }

    static func drawMouth(_ open: Double, face: CGRect, in c: inout GraphicsContext) {
        let r = mouthRect(open, face: face)
        let mouth = Path(ellipseIn: r)
        c.fill(mouth, with: .color(Color(red: 0.08, green: 0.09, blue: 0.14)))
        var inside = c
        inside.clip(to: mouth)
        inside.fill(Path(ellipseIn: CGRect(x: r.midX - r.width * 0.3, y: r.maxY - r.height * 0.42, width: r.width * 0.6, height: r.height * 0.5)),
                    with: .color(Color(red: 0.93, green: 0.42, blue: 0.48)))
    }

    /// Tail and ears, drawn before the body so they come out from behind it. The tail is on the left:
    /// the face's rainbow goes to the right.
    static func drawCatBehind(_ cat: CatPose, color: RGB, body: CGRect, in c: inout GraphicsContext) {
        let w = body.width, h = body.height
        let outline = Color.black.opacity(0.18)

        let root = CGPoint(x: body.midX - w * 0.28, y: body.midY + h * 0.3)
        var tail = Path()
        tail.move(to: root)
        tail.addCurve(to: CGPoint(x: root.x - w * 0.3, y: root.y - h * 0.5),
                      control1: CGPoint(x: root.x - w * 0.38, y: root.y + h * 0.02),
                      control2: CGPoint(x: root.x - w * 0.42, y: root.y - h * 0.3))
        var t = c
        t.translateBy(x: root.x, y: root.y)
        t.rotate(by: .radians(-cat.tail))
        t.translateBy(x: -root.x, y: -root.y)
        t.stroke(tail, with: .color(outline), style: StrokeStyle(lineWidth: w * 0.15, lineCap: .round))
        t.stroke(tail, with: .color(swift(color.adjusted(by: -0.04))), style: StrokeStyle(lineWidth: w * 0.11, lineCap: .round))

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
