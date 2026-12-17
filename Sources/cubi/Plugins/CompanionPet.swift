import AppKit
import SwiftUI
import CubiKit

/// One companion: its window, the cat's layers at rest, the SwiftUI view on top (a present, the bubble,
/// the name) and the pointer's watch. Nothing it does needs a permission: the pointer is read where
/// it is, as the sticky card does, and no event outside its own window is watched.
@MainActor
final class Pet {
    let id: String
    let model: CompanionModel
    let panel: CompanionPanel
    private(set) var layers: CompanionLayers
    /// The square the cat stands in, on the screen.
    private(set) var origin = CGPoint.zero
    var onMoved: (CGPoint) -> Void = { _ in }
    var onDoubleClick: () -> Void = {}
    /// Where the pointer is (AppKit's screen coordinates): the system's; a test's own.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    /// The pointer is checked against the cat and the bubble this often (as the sticky card's).
    static let hoverInterval = ServiceOverlay.hoverInterval

    private let layersHost = NSView()
    private var hover: Timer?
    private var ending: Task<Void, Never>?
    private var shown = false
    /// The screen cannot be seen: the pointer is not watched and the cat does not move.
    private(set) var held = false
    /// The pointer being watched (shown, and the screen can be seen).
    var watching: Bool { hover != nil }
    /// The bubble in the window (the view's top-left coordinates), while it has a 確認. Kept in the
    /// window, not on the screen: dragging moves the window, not the bubble in it.
    private var bubbleInWindow = CGRect.null

    private static var box: CGFloat { CompanionLayers.box }

    init(id: String, name: String, color: RGB, reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        self.id = id
        model = CompanionModel(name: name, color: color, reduceMotion: reduceMotion)
        panel = CompanionPanel(size: CGSize(width: Self.box, height: Self.box))
        layers = CompanionLayers(color: color, scale: panel.backingScaleFactor, born: model.born)
        let root = NSView(frame: CGRect(x: 0, y: 0, width: Self.box, height: Self.box))
        root.wantsLayer = true
        layersHost.wantsLayer = true
        layersHost.frame = root.bounds
        layersHost.layer?.addSublayer(layers.stage)
        let hosting = OverlayHostingView(rootView: CompanionView(model: model))
        hosting.frame = root.bounds
        hosting.autoresizingMask = [.width, .height]
        root.addSubview(layersHost)
        root.addSubview(hosting)
        panel.contentView = root
        model.onBubble = { [weak self] rect in self?.bubbleInWindow = rect }
        panel.isOnCat = { [weak self] in self?.catRect.contains($0) ?? false }
        panel.onDrag = { [weak self] in self?.dragged(to: $0) }
        // Dropped partly off the screen: pulled back whole onto it (CompanionPlace), then kept.
        panel.onDrop = { [weak self] in
            guard let self else { return }
            self.place(saved: self.origin, taken: [])
            self.onMoved(self.origin)
        }
        panel.onDoubleClick = { [weak self] in self?.onDoubleClick() }
    }

    /// Up on the screen: the window in front of ordinary ones (never taking focus), the pointer
    /// watched, the cat moving unless Reduce Motion is on. `window` false: all of it but the window
    /// (a test: nothing appears on the screen).
    func show(window: Bool = true) {
        shown = true
        if window { panel.orderFrontRegardless() }
        if !held { watch() }
        if !model.reduceMotion { layers.start() }
    }

    /// The screen cannot be seen (Companions, for the screen watcher): neither the pointer nor the cat.
    func suspend() {
        held = true
        unwatch()
        layers.suspend()
    }

    /// The screen can be seen again: a shown cat watches the pointer and moves from now.
    func resume() {
        held = false
        if shown { watch() }
        layers.resume()
    }

    private func watch() {
        guard hover == nil else { return }
        hover = Timer.scheduledTimer(withTimeInterval: Self.hoverInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.track() }
        }
        hover?.tolerance = Self.hoverInterval / 2
    }

    private func unwatch() {
        hover?.invalidate()
        hover = nil
    }

    func close() {
        shown = false
        unwatch()
        ending?.cancel()
        layers.stop()
        panel.orderOut(nil)
        panel.contentView = nil
    }

    /// Reduce Motion on: the cat stands still at rest; off again, it moves from now.
    func setReduceMotion(_ reduce: Bool) {
        model.reduceMotion = reduce
        if reduce { layers.stop() } else if shown && model.reaction == nil { layers.start() }
    }

    /// Another colour: the layers drawn again in it, on the same clock, where the old ones were
    /// (held as they were, moving as they were).
    func recolor(_ color: RGB) {
        guard color != model.color else { return }
        model.color = color
        let old = layers
        let new = CompanionLayers(color: color, scale: panel.backingScaleFactor, born: model.born)
        new.stage.isHidden = old.stage.isHidden
        if old.suspended { new.suspend() }
        if old.running { new.start() }
        old.stop()
        layersHost.layer?.replaceSublayer(old.stage, with: new.stage)
        layers = new
        layout()
    }

    /// Where it stands on the screen: the cat's square, without the bubble's room.
    var rect: CGRect { CGRect(x: origin.x, y: origin.y, width: Self.box, height: Self.box) }

    /// Where it was left (`saved`), or, with nowhere left, the main screen's corner above the cards
    /// and clear of the other companions (`taken`).
    func place(saved: CGPoint?, taken: [CGRect]) {
        let screens = NSScreen.screens
        let main = (screens.first ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        origin = CompanionPlace.origin(saved: saved, size: CGSize(width: Self.box, height: Self.box),
                                       screens: screens.map { CompanionPlace.Screen(frame: $0.frame, visible: $0.visibleFrame) },
                                       main: main, cards: ServiceOverlay.size, taken: taken)
        layout()
    }

    // MARK: - Presents

    /// `request` taken for its seconds: SwiftUI draws the cat meanwhile (CompanionMotion.pose, which
    /// starts and ends at rest's pose of that moment), the layers stand hidden and still, and take over
    /// again from that moment once it is over.
    func react(to request: ServiceProtocol.Present, bubble: Bool, confirm: (() -> Void)?) {
        let now = model.clock(Date())
        let reaction = CompanionMotion.Reaction(effect: request.effect, start: now, length: request.seconds)
        CATransaction.begin()
        model.reaction = reaction
        layers.stop()
        layers.stage.isHidden = true
        CATransaction.commit()
        if bubble { showBubble(request, confirm: confirm) }
        ending?.cancel()
        ending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(request.seconds * 1000)))
            guard !Task.isCancelled, let self, self.model.reaction == reaction else { return }
            self.reacted()
            if self.model.bubble?.onConfirm == nil { self.clearBubble() }
        }
    }

    /// The present is over: the layers back, from this moment (a motion going on now joined where it is).
    func reacted() {
        CATransaction.begin()
        model.reaction = nil
        layers.stage.isHidden = false
        if shown && !model.reduceMotion { layers.start() }
        CATransaction.commit()
    }

    func showBubble(_ request: ServiceProtocol.Present, confirm: (() -> Void)?) {
        model.bubble = CompanionModel.Bubble(title: ServiceOverlay.title(effect: request.effect, from: request.from), message: request.message,
                                             start: model.clock(Date()), length: request.seconds, onConfirm: confirm)
        layout()
    }

    func clearBubble() {
        model.bubble = nil
        bubbleInWindow = .null
        layout()
    }

    // MARK: - The window

    /// The cat's square at `origin`; with a bubble, the bubble's room beside it, left unless the
    /// screen ends there. The layers sit where the SwiftUI view leaves the cat's square.
    private func layout() {
        let box = Self.box, room = CompanionView.bubbleRoom
        var frame = CGRect(x: origin.x, y: origin.y, width: box, height: box)
        var cat = CGRect(x: 0, y: 0, width: box, height: box)
        if model.bubble != nil {
            let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: origin.x + box / 2, y: origin.y + box / 2)) }
            let left = origin.x - room.width >= (screen?.visibleFrame.minX ?? 0)
            model.bubble?.onLeft = left
            frame = CGRect(x: left ? origin.x - room.width : origin.x, y: origin.y, width: box + room.width, height: max(box, room.height))
            if left { cat.origin.x = room.width }
        }
        panel.setFrame(frame, display: true)
        layersHost.frame = cat
    }

    /// Where the cat takes the mouse, on the screen: its body and ears, not the room around it.
    private var catRect: CGRect {
        let side = CompanionLayers.side, box = Self.box
        // The body's middle is 0.58 of the cat's frame from its top (BotPainter.bodyGeometry).
        let middle = CGPoint(x: origin.x + box / 2, y: origin.y + box / 2 - (0.58 - 0.5) * side)
        return CGRect(x: middle.x - side * 0.47, y: middle.y - side * 0.45, width: side * 0.94, height: side * 1.05)
    }

    private func dragged(to frameOrigin: CGPoint) {
        let left = model.bubble?.onLeft == true
        origin = CGPoint(x: frameOrigin.x + (left ? CompanionView.bubbleRoom.width : 0), y: frameOrigin.y)
        panel.setFrameOrigin(frameOrigin)
    }

    /// The bubble on the screen now: on the window's frame where it is now, which AppKit counts from the bottom.
    private var bubbleRect: CGRect {
        guard !bubbleInWindow.isNull else { return .null }
        let r = bubbleInWindow, f = panel.frame
        return CGRect(x: f.minX + r.minX, y: f.maxY - r.maxY, width: r.width, height: r.height)
    }

    /// The window takes the mouse only on the cat, on a bubble with 確認, and through a drag; the name
    /// shows while the pointer is on the cat. (Eyes that follow the pointer and watch the keyboard: to come.)
    func track() {
        let mouse = pointer()
        let onCat = catRect.contains(mouse)
        let onBubble = model.bubble?.onConfirm != nil && bubbleRect.insetBy(dx: -4, dy: -4).contains(mouse)
        let take = onCat || onBubble || panel.dragging
        if panel.ignoresMouseEvents == take { panel.ignoresMouseEvents = !take }
        if model.hovering != onCat { model.hovering = onCat }
    }
}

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
