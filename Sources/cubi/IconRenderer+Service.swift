import SwiftUI
import CubiKit

// The service renders: what a `present` puts up, on a stand-in desktop.
extension IconRenderer {
    /// What a service's `present` puts up: `<effect>` the card in the panel's full size,
    /// `<effect>-loud` the giant Cubi on a 1512×982 screen. CUBI_RENDER_FROM, CUBI_RENDER_MESSAGE,
    /// CUBI_RENDER_COLOR (a palette index) and CUBI_RENDER_SECONDS are the `present`'s fields,
    /// checked as Cubi checks a service's line. CUBI_RENDER_T draws that moment (seconds from the
    /// start), CUBI_RENDER_REDUCE=1 as with Reduce Motion; without CUBI_RENDER_T, the Reduce Motion
    /// still (the loud one a second in, faded in).
    /// `-sticky`: the card with 確認, not fading (not with `-loud`).
    @MainActor
    static func renderServiceOverlay(effect asked: String, to path: String, colorScheme: ColorScheme? = nil) -> Bool {
        let env = ProcessInfo.processInfo.environment
        let sticky = asked.hasSuffix("-sticky")
        let unstuck = sticky ? String(asked.dropLast("-sticky".count)) : asked
        let loud = unstuck.hasSuffix("-loud")
        let effect = loud ? String(unstuck.dropLast("-loud".count)) : unstuck
        guard !(loud && sticky) else {
            // The giant one has no 確認: a sticky one shrinks back to the card once it is done.
            FileHandle.standardError.write(Data("cubi: a loud present has no sticky picture; render <effect>-sticky (the card it shrinks back to)\n".utf8))
            return false
        }
        var line: [String: JSONValue] = ["type": .string("present"), "id": .number(0), "effect": .string(effect),
                                         "from": .string(env["CUBI_RENDER_FROM"] ?? "alpha")]
        line["message"] = env["CUBI_RENDER_MESSAGE"].map(JSONValue.string)
        line["color"] = env["CUBI_RENDER_COLOR"].flatMap(Double.init).map(JSONValue.number)
        line["seconds"] = env["CUBI_RENDER_SECONDS"].flatMap(Double.init).map(JSONValue.number)
        if loud { line["emphasis"] = .string(ServiceProtocol.Emphasis.loud.rawValue) }
        if sticky { line["sticky"] = .bool(true) }
        let moment = env["CUBI_RENDER_T"].flatMap(Double.init)
        let reduce = moment == nil || env["CUBI_RENDER_REDUCE"] == "1"
        guard let data = try? JSONEncoder().encode(JSONValue.object(line)),
              case .success(.present(let request)) = ServiceProtocol.event(data, allowed: [.present]) else {
            FileHandle.standardError.write(Data("cubi: Cubi would refuse this present\n".utf8))
            return false
        }
        if loud {
            let screen = CGSize(width: 1512, height: 982)
            let view = ServiceLoudView(request: request, plugin: "LAN Nudge", screen: screen, reduceMotion: reduce, frozenAt: moment ?? 1)
                .frame(width: screen.width, height: screen.height)
                .background(desktop(env["CUBI_RENDER_BG"]))
            return writePNG(ImageRenderer(content: scheme(view, colorScheme)), scale: 1, to: path)
        }
        // The panel at the screen's bottom-right corner, as it sits, on a stretch of desktop.
        let view = ServiceOverlayView(request: request, plugin: "LAN Nudge", reduceMotion: reduce, frozenAt: moment ?? 0,
                                      onConfirm: request.sticky ? {} : nil)
            .frame(width: ServiceOverlay.size.width, height: ServiceOverlay.size.height)
            .padding(.leading, 120)
            .padding(.top, 40)
            .background(desktop(env["CUBI_RENDER_BG"]))
        return writePNG(ImageRenderer(content: scheme(view, colorScheme)), scale: 2, to: path)
    }

    /// Design (75d): Cubi Cat as a `companion` would draw it, `idle` or taking `knock`, `zap`, `shake`,
    /// `face` (CompanionMotion) with a bubble beside it; `layers` is `idle` as CompanionLayers shows it
    /// (its layers set to that moment), in the same place, to compare with `idle` pixel for pixel.
    /// CUBI_RENDER_T the moment (default 0, or a second into the face), CUBI_RENDER_REDUCE=1 (not for
    /// `layers`), CUBI_RENDER_COLOR (default yellow), CUBI_RENDER_BG.
    @MainActor
    static func renderCompanion(_ effect: String, to path: String, colorScheme: ColorScheme? = nil) -> Bool {
        let env = ProcessInfo.processInfo.environment
        guard effect == "idle" || effect == "layers" || ServiceProtocol.effects.contains(effect) || effect == "face" else {
            FileHandle.standardError.write(Data("cubi: unknown companion pose \(effect)\n".utf8))
            return false
        }
        let t = env["CUBI_RENDER_T"].flatMap(Double.init) ?? (effect == "face" ? 1 : 0)
        let reduce = env["CUBI_RENDER_REDUCE"] == "1"
        let (pose, rainbow) = effect == "idle" || effect == "layers"
            ? (CompanionMotion.idle(at: t, reduceMotion: reduce), NudgeMotion.Rainbow())
            : CompanionMotion.react(effect: effect, at: t, reduceMotion: reduce)
        let index = env["CUBI_RENDER_COLOR"].flatMap(Int.init).flatMap { SessionPalette.colors.indices.contains($0) ? $0 : nil } ?? 7
        let side = CompanionLayers.side
        var layered: CGImage?
        if effect == "layers" {
            let layers = CompanionLayers(color: SessionPalette.colors[index], scale: 2)
            layers.set(at: t)
            guard let picture = layers.picture(scale: 2) else {
                FileHandle.standardError.write(Data("cubi: the layers drew nothing\n".utf8))
                return false
            }
            layered = picture
        }
        // Room right of the cat for its tail.
        let view = HStack(alignment: .bottom, spacing: 8) {
            if effect != "idle" && effect != "layers" {
                NudgeBubble(title: ServiceOverlay.title(effect: effect, from: "alpha"), plugin: "LAN Nudge").padding(.bottom, 20)
            }
            Group {
                if let layered {
                    // The box (catRoom × side) on the same centre as NudgeCubi's canvas, past the frame as its cat is.
                    Image(decorative: layered, scale: 2)
                } else {
                    NudgeCubi(pose: pose, color: SessionPalette.colors[index])
                }
            }
            .frame(width: side, height: side)
            .rainbowMouth()
        }
        .padding(.trailing, 40)
        .padding(.leading, 40)
        .padding(.top, 50)
        .padding(.bottom, 20)
        .rainbow(rainbow, pose: pose)
        .background(desktop(env["CUBI_RENDER_BG"]))
        return writePNG(ImageRenderer(content: scheme(view, colorScheme)), scale: 2, to: path)
    }

    /// CUBI_RENDER_BG: what the frameless overlay is seen on. white, black, noise (bright confetti) or
    /// photo (sky over dark trees); otherwise mid grey. Deterministic, so pictures compare.
    @MainActor
    static func desktop(_ name: String?) -> some View {
        Canvas { ctx, size in
            switch name {
            case "white": ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            case "black": ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            case "noise":
                var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
                func next() -> Double { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double(seed >> 11) / Double(1 << 53) }
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.55)))
                for _ in 0..<2500 {
                    let r = CGRect(x: next() * size.width, y: next() * size.height, width: 2 + next() * 10, height: 2 + next() * 10)
                    ctx.fill(Path(ellipseIn: r), with: .color(Color(hue: next(), saturation: 0.8, brightness: next())))
                }
            case "photo":
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [Color(red: 0.55, green: 0.78, blue: 0.98), Color(red: 0.98, green: 0.93, blue: 0.80)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.6)))
                for i in 0..<14 {
                    let x = Double(i) / 13 * size.width, h = size.height * (0.35 + 0.25 * sin(Double(i) * 1.7))
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 50, y: size.height - h, width: 110, height: h * 1.4)),
                             with: .color(Color(red: 0.08, green: 0.22 + 0.05 * sin(Double(i)), blue: 0.10)))
                }
            default: ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.35)))
            }
        }
    }
}
