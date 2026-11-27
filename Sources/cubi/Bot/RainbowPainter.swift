import SwiftUI
import CubiKit

/// The face's rainbow (NudgeMotion.Rainbow): six bands from the mouth down to the ground, a puddle and
/// hopping drops where it lands. The bands run along the stream and keep their colours, so as it moves
/// no spot of the screen changes colour back and forth. A thin dark edge keeps it seen on white.
enum RainbowPainter {
    static let colors: [Color] = ([0xE53935, 0xFB8C00, 0xFDD835, 0x43A047, 0x1E88E5, 0x8E24AA] as [UInt32]).map {
        BotPainter.swift(RGB(hex: $0))
    }
    private static let edge = Color.black.opacity(0.35)

    /// From `mouth` (that wide) down to `groundY`, landing `lean` points to the side (negative: left).
    static func draw(_ r: NudgeMotion.Rainbow, from mouth: CGPoint, mouthWidth: CGFloat, groundY: CGFloat,
                     lean: CGFloat, in c: inout GraphicsContext) {
        let band = mouthWidth * 1.1 / CGFloat(colors.count)
        let land = CGPoint(x: mouth.x + lean, y: groundY)
        let bend = CGPoint(x: mouth.x + lean, y: mouth.y + (groundY - mouth.y) * 0.2)
        func point(_ u: Double) -> CGPoint {
            let v = 1 - u
            return CGPoint(x: v * v * mouth.x + 2 * v * u * bend.x + u * u * land.x,
                           y: v * v * mouth.y + 2 * v * u * bend.y + u * u * land.y)
        }
        if r.splash > 0 { drawPuddle(r, at: land, band: band, in: &c) }
        guard r.reach > r.detach else { return }

        // The stream's middle line, swaying a little more toward the ground; then each band beside it.
        let steps = 28
        var middle: [(CGPoint, CGPoint)] = []
        for i in 0...steps {
            let u = r.detach + (r.reach - r.detach) * Double(i) / Double(steps)
            let p = point(u), q = point(min(1, u + 0.01)), back = point(max(0, u - 0.01))
            let dx = q.x - back.x, dy = q.y - back.y, len = max(0.0001, (dx * dx + dy * dy).squareRoot())
            let normal = CGPoint(x: -dy / len, y: dx / len)
            let sway = sin(r.phase * 2 * .pi * 1.2 + u * 3) * mouthWidth * 0.08 * u
            middle.append((CGPoint(x: p.x + normal.x * sway, y: p.y + normal.y * sway), normal))
        }
        func line(offset: CGFloat) -> Path {
            var path = Path()
            for (i, (p, n)) in middle.enumerated() {
                let o = CGPoint(x: p.x + n.x * offset, y: p.y + n.y * offset)
                if i == 0 { path.move(to: o) } else { path.addLine(to: o) }
            }
            return path
        }
        let width = band * CGFloat(colors.count)
        // Flat ends like the bands': a round one shows as a dark blob past them.
        c.stroke(line(offset: 0), with: .color(edge), style: StrokeStyle(lineWidth: width + band * 0.6, lineCap: .butt, lineJoin: .round))
        // Red on the outside of the bend, as a rainbow has it.
        let side: CGFloat = lean >= 0 ? -1 : 1
        for (i, color) in colors.enumerated() {
            let offset = side * (CGFloat(i) - CGFloat(colors.count - 1) / 2) * band
            c.stroke(line(offset: offset), with: .color(color), style: StrokeStyle(lineWidth: band * 1.08, lineCap: .butt, lineJoin: .round))
        }
    }

    /// Bands as flattened rings on the ground, and a drop of each colour hopping out and back.
    private static func drawPuddle(_ r: NudgeMotion.Rainbow, at land: CGPoint, band: CGFloat, in c: inout GraphicsContext) {
        let full = band * CGFloat(colors.count) * 3.2 * r.splash
        for (i, color) in colors.enumerated() {
            let w = full * (1 - CGFloat(i) * 0.13), h = w * 0.22
            // Every ring rests on the ground: none reaches below it.
            let ring = Path(ellipseIn: CGRect(x: land.x - w / 2, y: land.y - h, width: w, height: h))
            if i == 0 { c.stroke(ring, with: .color(edge), lineWidth: band * 0.6) }
            c.fill(ring, with: .color(color))
        }
        for j in 0..<10 {
            let period = 0.55 + 0.06 * Double(j)
            let hop = abs(sin(.pi * (r.phase / period + Double(j) * 0.37)))
            let spread = (Double(j) - 4.5) / 4.5
            let x = land.x + CGFloat(spread) * full * 0.6
            let y = land.y - h(j) * band * 6 * CGFloat(hop) * CGFloat(r.splash) - band
            let d = band * 1.3 * CGFloat(r.splash)
            let drop = Path(ellipseIn: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d))
            c.stroke(drop, with: .color(edge), lineWidth: band * 0.3)
            c.fill(drop, with: .color(colors[j % colors.count]))
        }
    }

    /// How high drop `j` hops, against the others: the middle ones highest.
    private static func h(_ j: Int) -> CGFloat { 1 - abs(CGFloat(j) - 4.5) / 6 }
}
