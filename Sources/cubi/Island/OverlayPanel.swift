import AppKit

/// What the notch panel and the floating panel share: transparent, borderless, never activating,
/// a right-click menu, and a fixed size the island is drawn inside of.
class OverlayPanel: NSPanel {
    init(size: CGSize, level: NSWindow.Level, stationary: Bool) {
        super.init(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        self.level = level
        collectionBehavior = stationary
            ? [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isMovableByWindowBackground = false
        ignoresMouseEvents = true
        // Clicking the island never makes Cubi the active app, and AppKit shows no tooltip (.help)
        // for a background app's window unless asked to.
        allowsToolTipsWhenApplicationIsInactive = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        super.appearance = NSAppearance(named: .darkAqua)
    }

    /// Shown on right-click anywhere on the island: the same menu as the menubar item, which the
    /// notch can push out of sight when the menubar is crowded.
    var contextMenu: NSMenu?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// The island is drawn black whatever Cubi's or the system's appearance: always dark (set in init),
    /// so a colour SwiftUI gives per appearance (.orange, .red…) is always its dark one. `final`: no
    /// island panel made from this one can turn it back; setting it later does nothing. Overriding only
    /// the getter does not work: AppKit's effectiveAppearance does not go through it (tried 12-15).
    override final var appearance: NSAppearance? {
        get { super.appearance }
        set {}
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = contextMenu, let view = contentView else { return super.rightMouseDown(with: event) }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }
}
