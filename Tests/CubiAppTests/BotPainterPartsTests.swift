import Testing
import SwiftUI
@testable import cubi
@testable import CubiKit

// BotPainter's parts: `.all` (and no parts given) draws exactly what it always drew; drawing the parts
// one after another on one canvas gives the same bytes; and each part drawn alone as its own picture,
// laid over the others in order (as Core Animation layers would be), comes within rounding of it. Inputs:
// every BotShape, with and without a cat, and poses that reach each drawn piece (every badge, the
// pulse, sweat, a mouth, sparks, a tilt, a blink and a look).

private let order: [BotPainter.Parts] = [.tail, .ears, .body, .eyes, .face]

private func poses() -> [(String, BotPose)] {
    var out: [(String, BotPose)] = [("rest", BotPose())]
    for badge in [Badge.dots, .exclaim, .question, .zzz] {
        var p = BotPose()
        p.badge = badge
        p.badgePhase = 0.3
        out.append(("badge \(badge)", p))
    }
    var tired = BotPose()
    tired.pulse = 0.8
    tired.saturation = 0.6
    var sweaty = BotPose()
    sweaty.sweat = true
    sweaty.mouthOpen = 0.7
    var sparky = BotPose()
    sparky.sparks = 0.8
    var moving = BotPose()
    moving.tilt = 0.2
    moving.eyeOpen = 0.3
    moving.lookX = 0.5
    moving.lookY = -0.3
    moving.scaleY = 0.92
    out += [("tired", tired), ("sweat+mouth", sweaty), ("sparks", sparky), ("tilt+blink+look", moving)]
    return out
}

private struct Pixels {
    var bytes: [UInt8]
}

/// `draw` on a canvas of `side` points at 2×, as RGBA premultiplied 8-bit sRGB bytes. Drawn by ImageRenderer
/// into a bitmap context of our own: `cgImage` differed by 1 now and then for the same content
/// (12-15, three runs of the same tests), this path is on the CPU. After each picture the main actor is let go
/// once: drawing all of them in one go held it for about 25 s, and a timer another suite waits on (its seconds
/// plus 2) could not run.
@MainActor
private func render(_ side: CGFloat, _ draw: @escaping (inout GraphicsContext, CGSize) -> Void) async throws -> Pixels {
    let renderer = ImageRenderer(content: Canvas { context, size in draw(&context, size) }.frame(width: side, height: side))
    let scale = 2.0, w = Int(side * scale), h = Int(side * scale)
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    try bytes.withUnsafeMutableBytes { raw in
        let context = try #require(CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                             space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: scale, y: scale)
        renderer.render { _, drawInto in drawInto(context) }
    }
    await Task.yield()
    return Pixels(bytes: bytes)
}

/// The largest difference in any channel, and how many pixels differ at all. Off the main actor (`@concurrent`):
/// these per-pixel loops, not the drawing, were what held it.
@concurrent
private func difference(_ a: Pixels, _ b: Pixels) async -> (largest: Int, pixels: Int) {
    var largest = 0, pixels = 0
    for i in stride(from: 0, to: min(a.bytes.count, b.bytes.count), by: 4) {
        let d = (0..<4).map { abs(Int(a.bytes[i + $0]) - Int(b.bytes[i + $0])) }.max() ?? 0
        largest = max(largest, d)
        if d > 0 { pixels += 1 }
    }
    return a.bytes.count == b.bytes.count ? (largest, pixels) : (255, -1)
}

/// `top` over `bottom`, premultiplied source-over, rounded per channel. Off the main actor, as `difference`.
@concurrent
private func over(_ top: Pixels, _ bottom: Pixels) async -> Pixels {
    var out = bottom.bytes
    for i in stride(from: 0, to: out.count, by: 4) {
        let a = Int(top.bytes[i + 3])
        for c in 0..<4 {
            out[i + c] = UInt8(min(255, Int(top.bytes[i + c]) + (Int(bottom.bytes[i + c]) * (255 - a) + 127) / 255))
        }
    }
    return Pixels(bytes: out)
}

/// How many pixels differ by more than `by` in some channel from the one mirrored across the middle.
@concurrent
private func unlikeTheirMirror(_ p: Pixels, width w: Int, by: Int) async -> Int {
    let h = p.bytes.count / 4 / w
    var count = 0
    for y in 0..<h {
        for x in 0..<w {
            let i = (y * w + x) * 4, j = (y * w + (w - 1 - x)) * 4
            if (0..<4).contains(where: { abs(Int(p.bytes[i + $0]) - Int(p.bytes[j + $0])) > by }) { count += 1 }
        }
    }
    return count
}

@MainActor
@Suite(.serialized)
struct BotPainterPartsTests {
    @Test func allPartsDrawWhatItAlwaysDrewAndInOrderOnOneCanvasTheSameBytes() async throws {
        for shape in BotShape.allCases {
            for cat in [nil, CatPose(tail: 0.4, earsBack: 0.3)] {
                for (name, base) in poses() {
                    var pose = base
                    pose.cat = cat
                    let color = RGB(r: 0.29, g: 0.56, b: 0.89)
                    let plain = try await render(96) { BotPainter.draw(pose, color: color, shape: shape, in: &$0, size: $1) }
                    let all = try await render(96) { BotPainter.draw(pose, color: color, shape: shape, in: &$0, size: $1, parts: .all) }
                    let inOrder = try await render(96) { context, size in
                        for part in order { BotPainter.draw(pose, color: color, shape: shape, in: &context, size: size, parts: part) }
                    }
                    let label = "\(shape) \(cat == nil ? "" : "cat ")\(name)"
                    let a = await difference(plain, all), b = await difference(inOrder, all)
                    #expect(a.largest == 0, "\(label): .all differs, max \(a.largest) over \(a.pixels) pixels")
                    #expect(b.largest == 0, "\(label): parts in order differ, max \(b.largest) over \(b.pixels) pixels")
                }
            }
        }
    }

    /// Each part its own picture, laid over the ones before it: what Core Animation's layers would show.
    /// Within 2 per channel (8-bit premultiplied rounding); the largest difference and how many pixels
    /// differ are printed for each case: D1's threshold starts from them.
    @Test func eachPartAloneLaidOverTheOthersComesWithinRoundingOfTheWhole() async throws {
        var worst = 0
        for shape in BotShape.allCases {
            for cat in [nil, CatPose(tail: 0.4, earsBack: 0.3)] {
                for (name, base) in poses() {
                    var pose = base
                    pose.cat = cat
                    let color = RGB(r: 0.29, g: 0.56, b: 0.89)
                    let all = try await render(96) { BotPainter.draw(pose, color: color, shape: shape, in: &$0, size: $1) }
                    var stacked = Pixels(bytes: [UInt8](repeating: 0, count: all.bytes.count))
                    for part in order {
                        let layer = try await render(96) { BotPainter.draw(pose, color: color, shape: shape, in: &$0, size: $1, parts: part) }
                        stacked = await over(layer, stacked)
                    }
                    let (largest, pixels) = await difference(stacked, all)
                    worst = max(worst, largest)
                    print("layers \(shape) \(cat == nil ? "" : "cat ")\(name): max \(largest), pixels \(pixels) of \(all.bytes.count / 4)")
                    #expect(largest <= 2, "\(shape) \(cat == nil ? "" : "cat ")\(name): max \(largest), pixels \(pixels)")
                }
            }
        }
        print("layers worst: \(worst)")
    }

    /// The ears alone are each other's mirror: a missing or misplaced one shows. Not pixel for pixel (their
    /// anti-aliased edges differ by up to 6 here, 12-17), so what counts is a difference over 64, which an
    /// edge's rounding is far from and a missing ear's ~255 far past.
    @Test func theEarsAloneAreEachOthersMirror() async throws {
        for earsBack in [0.0, 0.3, 1.0] {
            var pose = BotPose()
            pose.cat = CatPose(tail: 0.4, earsBack: earsBack)
            let ears = try await render(96) { BotPainter.draw(pose, color: RGB(r: 0.29, g: 0.56, b: 0.89), in: &$0, size: $1, parts: .ears) }
            let off = await unlikeTheirMirror(ears, width: 192, by: 64)
            print("ears earsBack \(earsBack): \(off) pixels differ from their mirror by more than 64")
            #expect(off == 0, "earsBack \(earsBack): \(off) pixels")
            #expect(ears.bytes.contains { $0 != 0 }, "earsBack \(earsBack): ears drawn")
        }
    }

    @Test func aPartAloneIsNotTheWhole() async throws {
        var pose = BotPose()
        pose.cat = CatPose(tail: 0.4, earsBack: 0.3)
        pose.mouthOpen = 0.7                                         // so `.face` has something to draw
        pose.badge = .exclaim
        let color = RGB(r: 0.29, g: 0.56, b: 0.89)
        let all = try await render(96) { BotPainter.draw(pose, color: color, in: &$0, size: $1) }
        for part in order {
            let alone = try await render(96) { BotPainter.draw(pose, color: color, in: &$0, size: $1, parts: part) }
            #expect(await difference(alone, all).largest > 0, "\(part.rawValue)")
            #expect(alone.bytes.contains { $0 != 0 }, "\(part.rawValue) draws something")
        }
    }
}
