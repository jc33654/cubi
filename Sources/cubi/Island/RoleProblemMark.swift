import SwiftUI

/// The mark on a robot opened in a role it did not come back with (C5b, design A2): a small yellow
/// warning triangle with a dark rim, at the robot's lower left, clear of the approval badge at the top
/// right. `size`: the robot's.
struct RoleProblemMark: View {
    let size: CGFloat

    var body: some View {
        let s = size * 0.32
        triangle(s).fill(Color.yellow)
            .overlay(triangle(s).stroke(Color.black.opacity(0.85), lineWidth: 1.5))
            .overlay(Text("!").font(.system(size: s * 0.6, weight: .heavy)).foregroundStyle(Color.black).offset(y: s * 0.08))
            .frame(width: s, height: s)
            .offset(x: -size * 0.07, y: size * 0.07)
            .allowsHitTesting(false)
    }

    private func triangle(_ s: CGFloat) -> Path {
        Path { q in
            q.move(to: CGPoint(x: s / 2, y: 0))
            q.addLine(to: CGPoint(x: s, y: s * 0.9))
            q.addLine(to: CGPoint(x: 0, y: s * 0.9))
            q.closeSubpath()
        }
    }
}
