import Foundation
import CubiKit

/// What the present's routing (ServiceOverlay+Companion) needs of the services' Cubi Cats on the
/// desktop: whether one is up where the user can see it, to hand it a present or a wait for 確認, and
/// to hear when it goes. The cats themselves are drawn elsewhere; until they are, `NoCompanions`.
@MainActor
protocol CompanionStage: AnyObject {
    /// A companion went (its service hid it or ended): whatever it was taking is over, unconfirmed.
    var onGone: (String) -> Void { get set }
    /// Opens the plugin's panel (a double-click on its companion).
    var open: (String) -> Void { get set }

    /// Up, and on the Space in front: a present may go to it (otherwise to the card).
    func isOnScreen(_ id: String) -> Bool
    /// `request` taken by the plugin's companion for its seconds; with `bubble`, its bubble beside it
    /// (staying, with 確認, when `confirm` is given).
    func react(_ id: String, to request: ServiceProtocol.Present, bubble: Bool, confirm: (() -> Void)?)
    /// A sticky one played elsewhere (the giant one) waits for 確認 beside the companion.
    func wait(_ id: String, for request: ServiceProtocol.Present, confirm: @escaping () -> Void)
    func clearBubble(_ id: String)
    /// A service's `companion` line.
    func ask(_ id: String, name: String, show: Bool, color: Int?)
    /// Gone at once: its service ended or hid it.
    func hide(_ id: String)
    /// Forgets where the companions of plugins no longer installed were left.
    func prune(keeping installed: Set<String>)
}

/// No Cubi Cat on the desktop: every present goes to the card, as it always has.
@MainActor
final class NoCompanions: CompanionStage {
    var onGone: (String) -> Void = { _ in }
    var open: (String) -> Void = { _ in }

    func isOnScreen(_ id: String) -> Bool { false }
    func react(_ id: String, to request: ServiceProtocol.Present, bubble: Bool, confirm: (() -> Void)?) {}
    func wait(_ id: String, for request: ServiceProtocol.Present, confirm: @escaping () -> Void) {}
    func clearBubble(_ id: String) {}
    func ask(_ id: String, name: String, show: Bool, color: Int?) {}
    func hide(_ id: String) {}
    func prune(keeping installed: Set<String>) {}
}
