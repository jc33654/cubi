import AppKit

/// Transparent, never key or main, dark whatever the app's appearance (OverlayPanel), above ordinary
/// windows on every Space but full-screen ones (a present goes to the card there). Drags by the cat;
/// a double-click on it is the caller's.
final class CompanionPanel: OverlayPanel {
    var isOnCat: (CGPoint) -> Bool = { _ in false }
    var onDrag: (CGPoint) -> Void = { _ in }
    var onDrop: () -> Void = {}
    var onDoubleClick: () -> Void = {}
    private var grab: CGPoint?
    private(set) var dragging = false

    init(size: CGSize) {
        super.init(size: size, level: .floating, stationary: true)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown where isOnCat(mouse):
            if event.clickCount == 2 { return onDoubleClick() }
            grab = CGPoint(x: mouse.x - frame.minX, y: mouse.y - frame.minY)
            return
        case .leftMouseDragged where grab != nil:
            dragging = true
            onDrag(CGPoint(x: mouse.x - grab!.x, y: mouse.y - grab!.y))
            return
        case .leftMouseUp where grab != nil:
            grab = nil
            if dragging { onDrop() }
            dragging = false
            return
        default:
            super.sendEvent(event)
        }
    }
}
