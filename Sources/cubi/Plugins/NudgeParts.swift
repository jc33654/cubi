import SwiftUI
import CubiKit

// The pieces the nudge overlays share: the round Cubi and the speech bubble.

/// A round Cubi in a pose (NudgeMotion), with the zap's glow behind it.
struct NudgeCubi: View {
    let pose: BotPose
    let color: RGB
    var glow = 0.0

    /// The glow's size against the body, and its blur against the canvas: it reaches about
    /// `glowReach` × the canvas's width from the body's centre, past the canvas, so it is drawn
    /// outside it (a Canvas clips to itself).
    static let glowScale = 1.3
    static let glowBlur = 0.06
    static var glowReach: Double { 0.8 * glowScale / 2 + 2 * glowBlur }

    var body: some View {
        painted
        .background {
            if glow > 0 {
                GeometryReader { g in
                    // Where BotPainter puts the body, a little larger, softened.
                    let d = g.size.width * 0.8 * Self.glowScale
                    Circle().fill(.yellow.opacity(0.55 * glow))
                        .frame(width: d, height: d)
                        .blur(radius: g.size.width * Self.glowBlur)
                        .position(x: g.size.width / 2, y: g.size.height * 0.58)
                }
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 6, y: 4)
    }

    /// Cubi Cat's ears and tail reach past the body's canvas: it draws in one `catRoom` times as
    /// large, on the same centre, which the layout does not count (a Canvas clips only to itself).
    static let catRoom = 1.6

    @ViewBuilder
    private var painted: some View {
        if pose.cat == nil {
            Canvas { ctx, size in
                BotPainter.draw(pose, color: color, shape: .circle, in: &ctx, size: size)
            }
        } else {
            GeometryReader { g in
                Canvas { ctx, size in
                    let inner = g.size
                    ctx.translateBy(x: (size.width - inner.width) / 2, y: (size.height - inner.height) / 2)
                    BotPainter.draw(pose, color: color, shape: .circle, in: &ctx, size: inner)
                }
                .frame(width: g.size.width * Self.catRoom, height: g.size.height * Self.catRoom)
                .position(x: g.size.width / 2, y: g.size.height / 2)
            }
        }
    }
}

/// The white speech bubble: who, the message, whose. White with dark text and a shadow, so it reads
/// on any desktop; every line clipped to itself, so a service's text never reaches the plugin's name.
struct NudgeBubble: View {
    let title: String
    var message: String? = nil
    let plugin: String
    var tail: Edge = .trailing
    var scale: CGFloat = 1
    var maxWidth: CGFloat = 250
    /// A `sticky` present's 確認, beside the plugin's name; nil for none.
    var onConfirm: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3 * scale) {
            Text(title).font(.system(size: 14 * scale, weight: .semibold)).foregroundStyle(.black.opacity(0.88))
                .lineLimit(1).clipped()
            if let message {
                Text(message).font(.system(size: 12 * scale)).foregroundStyle(.black.opacity(0.78))
                    // 60 characters (ServiceProtocol.messageLimit) of the widest script fit whole.
                    .lineLimit(5).clipped().fixedSize(horizontal: false, vertical: true)
            }
            if let onConfirm {
                HStack(spacing: 8 * scale) {
                    pluginName
                    Spacer(minLength: 0)
                    Button(action: onConfirm) {
                        Text("確認").font(.system(size: 12 * scale, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14 * scale).padding(.vertical, 4 * scale)
                            .background(Capsule().fill(Color(red: 0.2, green: 0.45, blue: 0.95)))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                pluginName
            }
        }
        .padding(.horizontal, 14 * scale)
        .padding(.vertical, 10 * scale)
        .frame(maxWidth: maxWidth * scale, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14 * scale, style: .continuous).fill(.white))
        .clipShape(RoundedRectangle(cornerRadius: 14 * scale, style: .continuous))
        .background(alignment: tail == .leading ? .bottomLeading : .bottomTrailing) { BubbleTail(edge: tail, scale: scale) }
        .compositingGroup()
        .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
    }
}

extension NudgeBubble {
    fileprivate var pluginName: some View {
        Text(plugin).font(.system(size: 10 * scale)).foregroundStyle(.black.opacity(0.5)).lineLimit(1).clipped()
    }
}

/// The bubble's small tail toward the Cubi: on the right near the bottom, on the left near the bottom
/// (Cubi Cat on the desktop with its bubble on its right), or under it near the right.
struct BubbleTail: View {
    let edge: Edge
    let scale: CGFloat

    private var sideways: Bool { edge == .trailing || edge == .leading }

    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            switch edge {
            case .trailing:
                p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: size.width, y: size.height / 2)); p.addLine(to: CGPoint(x: 0, y: size.height))
            case .leading:
                p.move(to: CGPoint(x: size.width, y: 0)); p.addLine(to: CGPoint(x: 0, y: size.height / 2)); p.addLine(to: CGPoint(x: size.width, y: size.height))
            default:
                p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: size.width / 2, y: size.height)); p.addLine(to: CGPoint(x: size.width, y: 0))
            }
            ctx.fill(p, with: .color(.white))
        }
        .frame(width: (sideways ? 9 : 16) * scale, height: (sideways ? 14 : 9) * scale)
        .offset(x: edge == .trailing ? 8 * scale : edge == .leading ? -8 * scale : -22 * scale, y: sideways ? -14 * scale : 8 * scale)
    }
}
