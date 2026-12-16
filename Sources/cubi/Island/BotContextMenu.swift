import SwiftUI
import CubiKit

/// Right-click menu for one robot: shape and colour (remembered for this session only; picking 方塊 or
/// 自動 is a choice too, over a role's look), 回到角色的外觀 when there is one to go back to, then
/// 去睡覺 / 起床上班 and 放生, then the 開新 session dialog for the same project.
struct BotContextMenu: View {
    let bot: BotRuntime
    let state: IslandState

    var body: some View {
        Menu("形狀") {
            ForEach(BotShape.allCases, id: \.self) { shape in
                Button { state.setShape(shape, for: bot.id) } label: {
                    Text((bot.shape == shape ? "✓ " : "") + shape.displayName)
                }
            }
        }
        Menu("顏色") {
            let picked = state.looks.resolved(for: bot.id).colorIndex
            Button { state.setAutoColor(for: bot.id) } label: {
                Text(picked == nil ? "✓ 自動" : "自動")
            }
            Divider()
            ForEach(Array(SessionPalette.colors.enumerated()), id: \.offset) { i, rgb in
                Button { state.setColorIndex(i, for: bot.id) } label: {
                    Label {
                        Text(picked == i ? "✓ " + SessionPalette.names[i] : SessionPalette.names[i])
                    } icon: {
                        Image(nsImage: Self.swatch(rgb))
                    }
                }
            }
        }
        if let role = state.looks.roleLook(for: bot.id), state.looks.hasChoice(for: bot.id) {
            Button("回到角色的外觀（\(role.name)）") { state.clearChoice(for: bot.id) }
        }
        Divider()
        if bot.resting {
            Button("起床上班") { state.onSessionAction(.wake, bot.id) }
        } else {
            Button("去睡覺") { state.onSessionAction(.rest, bot.id) }
        }
        Button("放生") { state.onSessionAction(.dismiss, bot.id) }
        Divider()
        Button("開新 session（這個專案）…") { state.onNewSession(.dialog(fromSession: bot.id)) }
    }

    private static let swatches: [NSImage] = SessionPalette.colors.map { makeSwatch($0) }
    private static func swatch(_ rgb: RGB) -> NSImage {
        SessionPalette.colors.firstIndex(of: rgb).map { swatches[$0] } ?? makeSwatch(rgb)
    }

    nonisolated private static func makeSwatch(_ rgb: RGB) -> NSImage {
        NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            NSColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4).fill()
            return true
        }
    }
}

/// A tiny filled outline of the robot's shape, for list rows.
struct ShapeSwatch: View {
    let shape: BotShape
    let color: RGB
    var size: CGFloat = 12

    var body: some View {
        Canvas { ctx, sz in
            let body = CGRect(x: sz.width * 0.08, y: sz.height * 0.08, width: sz.width * 0.84, height: sz.height * 0.84)
            ctx.fill(BotPainter.bodyPath(shape, in: body), with: .color(BotPainter.swift(color)))
        }
        .frame(width: size, height: size)
    }
}
