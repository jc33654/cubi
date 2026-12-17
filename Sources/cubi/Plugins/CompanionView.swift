import SwiftUI
import CubiKit

/// One Cubi Cat on the desktop (a service's `companion`) as SwiftUI draws what the layers do not: the
/// cat only while it takes a present (CompanionMotion.pose, a few seconds), its bubble, and its plugin's
/// name under it while the pointer is on it. At rest the cat is CompanionLayers, under this view.
@MainActor
@Observable
final class CompanionModel {
    struct Bubble {
        let title: String
        let message: String?
        /// On the companion's clock, and the present's seconds: it pops out and fades as the card's.
        let start: Double
        let length: Double
        /// A sticky present's 確認: it stays until then.
        let onConfirm: (() -> Void)?
        /// Left of the cat, unless there is no room on that side of the screen.
        var onLeft = true
    }

    /// The plugin's name, as its manifest gives it (as on the card): on the bubble and under the cat.
    let name: String
    var color: RGB
    /// The clock's zero, the layers' too: the poses go by the seconds since it came up.
    let born: Date
    var reaction: CompanionMotion.Reaction?
    var bubble: Bubble?
    var hovering = false
    var reduceMotion: Bool
    /// Where the bubble is, in the view's top-left coordinates, as it moves: the mouse may reach its 確認.
    @ObservationIgnored var onBubble: (CGRect) -> Void = { _ in }

    init(name: String, color: RGB, born: Date = Date(), reduceMotion: Bool) {
        self.name = name
        self.color = color
        self.born = born
        self.reduceMotion = reduceMotion
    }

    func clock(_ date: Date) -> Double { date.timeIntervalSince(born) }
}

struct CompanionView: View {
    let model: CompanionModel
    /// One moment on the companion's clock (the offline picture).
    var frozenAt: Double? = nil

    /// The room the bubble takes beside the cat while it is up.
    static let bubbleRoom = CGSize(width: 290, height: 200)

    var body: some View {
        if let frozenAt {
            moment(frozenAt)
        } else if model.reaction != nil || model.bubble != nil {
            // A few seconds of a present, or a bubble popping: drawn with the screen.
            TimelineView(.animation) { moment(model.clock($0.date)) }
        } else {
            // At rest the layers draw the cat; this view is only the name under it.
            moment(model.clock(Date()))
        }
    }

    private func moment(_ t: Double) -> some View {
        let box = CompanionLayers.box, side = CompanionLayers.side
        let taking = model.reaction.map { t >= $0.start && t < $0.start + $0.length } ?? false
        let (pose, rainbow) = CompanionMotion.pose(at: t, reaction: model.reaction, reduceMotion: model.reduceMotion)
        let since = model.reaction.map { t - $0.start } ?? -1
        let glow = model.reaction?.effect == "zap" && since >= 0 ? NudgeMotion.glow(at: since, reduceMotion: model.reduceMotion) : 0
        let cat = ZStack(alignment: .bottom) {
            if taking {
                NudgeCubi(pose: pose, color: model.color, glow: glow)
                    .frame(width: side, height: side)
                    .rainbowMouth()
                    .frame(width: box, height: box)
            }
            if model.hovering { nameTag }
        }
        .frame(width: box, height: box)
        return HStack(alignment: .bottom, spacing: 0) {
            if let bubble = model.bubble, bubble.onLeft { bubbleView(bubble, at: t) }
            cat
            if let bubble = model.bubble, !bubble.onLeft { bubbleView(bubble, at: t) }
        }
        .rainbow(taking ? rainbow : NudgeMotion.Rainbow(), pose: pose)
    }

    private func bubbleView(_ bubble: CompanionModel.Bubble, at t: Double) -> some View {
        let since = t - bubble.start
        let popped = model.reduceMotion ? 1 : NudgeMotion.pop(at: since, start: 0)
        let shown = model.reduceMotion || bubble.onConfirm != nil ? 1 : NudgeMotion.fade(at: since, total: bubble.length)
        return NudgeBubble(title: bubble.title, message: bubble.message, plugin: model.name,
                           tail: bubble.onLeft ? .trailing : .leading, onConfirm: bubble.onConfirm)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [model] in model.onBubble($0) }
            .scaleEffect(popped, anchor: bubble.onLeft ? .trailing : .leading)
            .opacity(popped > 0 ? shown : 0)
            // Level with the cat's body, the tail toward it.
            .padding(bubble.onLeft ? .trailing : .leading, 6)
            .padding(.bottom, 44)
            .frame(width: Self.bubbleRoom.width, height: Self.bubbleRoom.height, alignment: bubble.onLeft ? .bottomTrailing : .bottomLeading)
    }

    private var nameTag: some View {
        Text(model.name)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(.black.opacity(0.62)))
            .padding(.bottom, 4)
            .allowsHitTesting(false)
    }
}
