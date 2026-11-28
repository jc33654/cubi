import SwiftUI
import CubiKit

/// The face's rainbow (NudgeMotion.Rainbow): six upright bands, dark edge included never wider than the
/// mouth, falling straight down to a small puddle with a wavy edge, a little wider. The bands keep their
/// colours and places, so as it moves no spot of the screen changes colour back and forth. A thin dark
/// edge keeps it seen on white.
enum RainbowPainter {
    static let colors: [Color] = ([0xE53935, 0xFB8C00, 0xFDD835, 0x43A047, 0x1E88E5, 0x8E24AA] as [UInt32]).map {
        BotPainter.swift(RGB(hex: $0))
    }
    private static let edge = Color.black.opacity(0.35)
    /// The puddle against the mouth's width.
    static let puddleWidth: CGFloat = 1.3

    /// From `mouth` straight down to `groundY`, `mouthWidth` across at most.
    static func draw(_ r: NudgeMotion.Rainbow, from mouth: CGPoint, mouthWidth: CGFloat, groundY: CGFloat,
                     in c: inout GraphicsContext) {
        // Six bands and a dark rim of 0.3 band on each side.
        let band = mouthWidth / (CGFloat(colors.count) + 0.6), rim = band * 0.3
        let left = mouth.x - mouthWidth / 2
        let fall = groundY - mouth.y
        if r.reach > r.detach {
            let top = mouth.y + fall * r.detach, bottom = mouth.y + fall * r.reach
            c.fill(Path(CGRect(x: left, y: top, width: mouthWidth, height: bottom - top)), with: .color(edge))
            for (i, color) in colors.enumerated() {
                // A hair wider than its share, so no seam shows between bands (the last one into the rim).
                c.fill(Path(CGRect(x: left + rim + CGFloat(i) * band, y: top, width: band * 1.05, height: bottom - top)), with: .color(color))
            }
        }
        if r.splash > 0 { drawPuddle(r, at: CGPoint(x: mouth.x, y: groundY), width: mouthWidth * puddleWidth, band: band, in: &c) }
    }

    /// Bands as ever smaller pools, one in front of the other, each with a wavy top resting on the
    /// ground, `width` across with its rim outside; the waves drift slowly by `phase`.
    private static func drawPuddle(_ r: NudgeMotion.Rainbow, at land: CGPoint, width: CGFloat, band: CGFloat, in c: inout GraphicsContext) {
        let full = width * r.splash
        let height = band * 1.6 * r.splash
        for (i, color) in colors.enumerated() {
            let w = full * (1 - CGFloat(i) * 0.12), h = height * (1 - CGFloat(i) * 0.1)
            let pool = wavy(width: w, height: h, at: land, phase: r.phase + Double(i) * 0.4)
            // Round joins: a mitred corner would reach past the rim.
            if i == 0 { c.stroke(pool, with: .color(edge), style: StrokeStyle(lineWidth: band * 0.6, lineJoin: .round)) }
            c.fill(pool, with: .color(color))
        }
    }

    /// Flat on the ground, a low wavy top that drops to nothing only near the ends.
    private static func wavy(width: CGFloat, height: CGFloat, at land: CGPoint, phase: Double) -> Path {
        var p = Path()
        let steps = 48
        p.move(to: CGPoint(x: land.x - width / 2, y: land.y))
        for i in 0...steps {
            let u = Double(i) / Double(steps)
            let wave = 0.8 + 0.2 * sin(u * 2 * .pi * 4 + phase * 1.5)
            p.addLine(to: CGPoint(x: land.x - width / 2 + width * CGFloat(u), y: land.y - height * CGFloat(pow(sin(u * .pi), 0.35) * wave)))
        }
        p.closeSubpath()
        return p
    }
}
