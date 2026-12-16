import Foundation
import Observation
import CubiKit

/// One robot on the island. `model` is advanced by its clock (`advance(to:)`, the island's BotClock
/// on each tick) and kept out of observation on purpose: observing it would re-render the whole
/// island per frame. Everything that changes it from outside goes through `setState`, `setContext`
/// and `look`, which bring its clock up to now first and then tell the clock (`onChange`), so the
/// change is drawn from the next tick. Offline pictures set it up through `withModel`.
@MainActor
@Observable
final class BotRuntime: Identifiable {
    let id: String
    var name: String
    /// The colour the palette assigned; `color` is this unless the user picked one.
    var autoColor: RGB
    var color: RGB
    var shape: BotShape = .square
    /// One line of what the session is doing right now.
    var ticker = ""
    var stateLabel = "idle"
    var contextPercent: Double = 0
    var modelName: String?
    var lastEdit: EditSummary?
    var agent = "claude-code"
    /// In the 晚安 zone: off the wing, listed under its own heading. Back from it, it is on the wing's
    /// clock again, which may be stopped: told, so it moves at once.
    var resting = false {
        didSet { if resting != oldValue { onChange() } }
    }
    var cwd: String?
    var client = HookClient()
    var startedAt: Double = 0
    var prompts = 0
    var toolCalls = 0
    var stats = SessionStats()
    /// When `stats` last changed, so the elapsed time keeps moving between status lines.
    var statsAt: Date?
    var costUSD: Double?
    var transcriptPath: String?
    /// Birth time of the transcript file, looked up once per path by the coordinator.
    var transcriptCreatedAt: Date?
    @ObservationIgnored private(set) var model = BotModel()
    @ObservationIgnored private var pacer = BotPacer()
    /// Something about it changed from outside: its clock should tick again (BotClock.changed).
    @ObservationIgnored var onChange: () -> Void = {}

    init(id: String, name: String, color: RGB) {
        self.id = id
        self.name = name
        self.autoColor = color
        self.color = color
    }

    // MARK: - Its clock

    /// Its clock to `date` (once per moment however often asked): the island's clock on each tick.
    func advance(to date: Date) { advance(to: date.timeIntervalSinceReferenceDate) }

    func setState(_ state: BotState) {
        guard state != model.state else { return }
        advance(to: Date.timeIntervalSinceReferenceDate)
        model.setState(state)
        onChange()
    }

    /// The status line's context and which badge `waiting` shows.
    func setContext(percent: Double, badge: Badge) {
        guard percent != model.contextPercent || badge != model.waitingBadge else { return }
        advance(to: Date.timeIntervalSinceReferenceDate)
        model.contextPercent = percent
        model.waitingBadge = badge
        onChange()
    }

    /// Eyes toward the pointer (both in screen coordinates); drawn again only if that moves where they look.
    func look(at mouse: CGPoint, from centre: CGPoint) {
        var next = model
        guard next.look(at: mouse, from: centre) else { return }
        advance(to: Date.timeIntervalSinceReferenceDate)
        model.look(at: mouse, from: centre)
        onChange()
    }

    /// For offline pictures: set the model up directly, no clock, no drawing.
    func withModel(_ change: (inout BotModel) -> Void) { change(&model) }

    private func advance(to now: TimeInterval) {
        guard let dt = pacer.step(to: now) else { return }
        model.update(dt: dt, random: { Double.random(in: 0..<1) })
    }


    /// What the robot is drawn as (BotLooks.resolved: the user's pick, else its role's look, else the default).
    func apply(_ look: ResolvedLook) {
        if self.shape != look.shape { self.shape = look.shape }
        let color = look.colorIndex.map { SessionPalette.colors[max(0, min(SessionPalette.colors.count - 1, $0))] } ?? autoColor
        if self.color != color { self.color = color }
    }
}
