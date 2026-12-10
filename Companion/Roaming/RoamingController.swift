import AppKit
import SwiftUI

/// What the composition root needs from one roaming Pet. A protocol so tests
/// can stand in a recorder for the real window.
@MainActor
protocol PetRoamer: AnyObject {
    func show(state: AppState, companion: Companion, slot: Int, of count: Int)
    func resize(to side: CGFloat)
    func hide()
    var petWindow: NSWindow? { get }
    func step(engine: BehaviorEngine)
}

extension RoamingController: PetRoamer {}

/// The roaming Habitat: a borderless, transparent, floating panel that walks
/// the Pet around the whole screen, entering from the bottom. The user can
/// drag the pet anywhere; wandering continues from wherever it lands.
@MainActor
final class RoamingController {
    /// The side the Pet draws at with the size preference left alone — what
    /// the slider calls 100%.
    nonisolated static let basePetSize: CGFloat = 70

    /// What it actually draws at now — `basePetSize` scaled by that preference.
    private var petSize: CGFloat = RoamingController.basePetSize

    private var panel: NSPanel?
    /// Which way this Pet faces. Each roaming Pet walks its own path, so its
    /// facing is its own rather than the shared engine's.
    private let pose = RoamingPose()
    private var walk = RoamingWalk(position: .zero, angle: 0)
    /// Where we last put the panel, so a drag can be told from our own moves.
    private var lastPlacedOrigin: CGPoint?
    private var stepCounter = 0
    /// Ticks since the current run of zoomies began; 0 when not zooming.
    private var zoomiesTick = 0
    private var restoreTask: Task<Void, Never>?
    /// Watches for display changes while the Pet is out. A resolution or Dock
    /// change moves the screen's edges, and a Pet that isn't walking would
    /// otherwise stay off the edge until it next set off.
    private var screenObserver: (any NSObjectProtocol)?

    /// Puts `companion` on screen. With several Pets out at once, `slot` of
    /// `count` spaces them along the bottom of the screen and sends alternate
    /// ones off in opposite directions, so they don't set off as a clump.
    func show(state: AppState, companion: Companion, slot: Int = 0, of count: Int = 1) {
        petSize = state.petSide
        if panel == nil {
            panel = makePanel(state: state, companion: companion)
        }
        guard let panel, let screen = Self.entryScreen() else { return }
        panel.setContentSize(NSSize(width: petSize, height: petSize))
        let bounds = Self.bounds(in: screen.visibleFrame, petSize: petSize)
        // Enters from the bottom of the screen at a shallow climb, so the first
        // thing it does is visibly head somewhere.
        let x = bounds.minX + bounds.width * CGFloat(slot + 1) / CGFloat(count + 1)
        walk = RoamingWalk(position: CGPoint(x: x, y: bounds.minY), angle: slot.isMultiple(of: 2) ? .pi / 5 : .pi * 4 / 5)
        stepCounter = 0
        panel.setFrameOrigin(walk.position)
        lastPlacedOrigin = walk.position
        panel.orderFrontRegardless()
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.resize(to: self.petSize)
                }
            }
        }
    }

    /// The display the Pet walks onto. The user reaches this from the status
    /// item or the control window, so the pointer is the one thing known to be
    /// on the display they are looking at — `NSScreen.main` is the key window's
    /// screen, and there is usually no key window to ask about.
    private static func entryScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    /// The region the Pet's window origin may occupy: the visible screen less
    /// the Pet's own size, so no part of it leaves the screen.
    nonisolated static func bounds(in visible: CGRect, petSize: CGFloat = basePetSize) -> CGRect {
        CGRect(
            x: visible.minX,
            y: visible.minY,
            width: max(visible.width - petSize, 0),
            height: max(visible.height - petSize, 0)
        )
    }

    /// Applies a new size to a Pet already on screen. The panel resizes where
    /// it stands, then is pulled back inside the screen — growing the Pet
    /// shrinks the region it may occupy, so one near an edge ends up outside it.
    func resize(to side: CGFloat) {
        petSize = side
        guard let panel, panel.isVisible, let screen = panel.screen ?? NSScreen.main else { return }
        panel.setContentSize(NSSize(width: side, height: side))
        walk.clamp(into: Self.bounds(in: screen.visibleFrame, petSize: side))
        panel.setFrameOrigin(walk.position)
        lastPlacedOrigin = walk.position
    }

    func hide() {
        // Dropping the panel drops its hosting view with it. An ordered-out
        // window still re-renders on every Observation change, so a Pet that
        // had roamed once would keep drawing itself, unseen, for the rest of
        // the app's life. `show()` rebuilds lazily.
        restoreTask?.cancel()
        restoreTask = nil
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        panel?.orderOut(nil)
        panel = nil
    }

    /// The roaming Pet's window, if visible — the speech bubble attaches to
    /// it as a child window so they move together.
    var petWindow: NSWindow? {
        guard let panel, panel.isVisible else { return nil }
        return panel
    }

    /// How faint a Nudged Pet goes, and for how long. Faint enough to read
    /// what it is covering, solid enough to still find on a busy screen.
    private static let nudgedAlpha: CGFloat = 0.15
    private static let nudgeDuration: Duration = .seconds(30)

    /// True while a Nudge is in effect: the Pet is faint and a restore is
    /// pending.
    private var isNudged: Bool { restoreTask != nil }

    /// What a double-click asks for. It shoos a Pet that is at full strength,
    /// and brings back one that is already Nudged — the same gesture undoes
    /// itself, so a Pet shooed by accident comes back with the action that sent
    /// it away rather than by waiting out the half minute.
    func toggleNudge(from pointer: CGPoint) {
        if isNudged {
            restore()
        } else {
            nudge(from: pointer)
        }
    }

    /// Ends a Nudge early, at full strength and where the Pet stands.
    private func restore() {
        restoreTask?.cancel()
        restoreTask = nil
        guard let panel else { return }
        Self.fade(panel, to: 1)
    }

    /// Shoos the Pet: it bounds away from `pointer` and turns faint for
    /// `nudgeDuration`, so whatever it was sitting on can be read, then fades
    /// back in where it landed.
    ///
    /// A Nudged Pet stays draggable and stays double-clickable. That is
    /// deliberately not click-through: making the panel ignore mouse events
    /// would let clicks reach whatever is underneath, but it would also take
    /// the Pet away from the user for the full half minute — no picking it up,
    /// no moving it, no way to call it back.
    private func nudge(from pointer: CGPoint) {
        guard let panel, panel.isVisible, let screen = panel.screen ?? NSScreen.main else { return }

        walk.nudge(awayFrom: pointer, size: petSize, in: Self.bounds(in: screen.visibleFrame, petSize: petSize))
        // Moved here rather than left to the next tick: a shove that takes an
        // eighth of a second to land reads as a missed click.
        panel.setFrameOrigin(walk.position)
        lastPlacedOrigin = walk.position

        Self.fade(panel, to: Self.nudgedAlpha)

        restoreTask?.cancel()
        restoreTask = Task { [weak self, weak panel] in
            try? await Task.sleep(for: Self.nudgeDuration)
            guard !Task.isCancelled, let panel else { return }
            Self.fade(panel, to: 1)
            // Cleared so the next double-click reads as a fresh Nudge rather
            // than as a request to undo one that already ended.
            self?.restoreTask = nil
        }
    }

    /// Fades the Pet and anything riding on it. A Bubble is attached as a child
    /// window, and child windows do not inherit `alphaValue` — left alone, a
    /// message would sit at full strength over a faint Pet, which is the
    /// loudest thing on screen at the moment the user asked for quiet.
    private static func fade(_ panel: NSPanel, to alpha: CGFloat) {
        panel.animator().alphaValue = alpha
        for child in panel.childWindows ?? [] {
            child.animator().alphaValue = alpha
        }
    }

    /// How far the panel may sit from where we last placed it before we treat
    /// it as having been dragged. `setFrameOrigin` snaps to backing-store
    /// pixels, so an exact comparison would report a drag on every tick.
    private static let dragTolerance: CGFloat = 1.5

    /// Moves the panel one step; called on each engine tick while roaming.
    func step(engine: BehaviorEngine) {
        guard let panel, panel.isVisible else { return }

        // Hands off while the Pet is actually being held: moving the window
        // under a drag makes it fight the cursor.
        if isBeingDragged(panel) { return }

        // A position we didn't write means the user has just let go, so the
        // Pet carries on wandering from wherever it was dropped.
        if let placed = lastPlacedOrigin, placed.distance(to: panel.frame.origin) > Self.dragTolerance {
            walk.drop(at: panel.frame.origin)
        }

        // A Pet that has stopped settles down rather than hanging at the top
        // of whichever step it was mid-way through — and asks the screen for
        // nothing, since it spends most of its life not travelling.
        //
        // A play stays put: the Pet bows on the spot and turns to and fro,
        // which the engine handles.
        var hop: CGFloat = 0
        let zoomies = engine.behavior == .zoomies
        zoomiesTick = zoomies ? zoomiesTick + 1 : 0
        if engine.behavior == .wander || zoomies {
            guard let screen = panel.screen ?? NSScreen.main else { return }
            stepCounter += 1
            // Zoomies weave harder than a stroll, and cut sharply off their
            // line as each dash starts.
            let wobble = RoamingWalk.maxDrift * (zoomies ? 2 : 1)
            var drift = CGFloat.random(in: -wobble...wobble)
            if zoomies, RoamingWalk.zoomiesCutsAt(tick: zoomiesTick - 1) {
                drift += .random(in: 0.6...1.1) * (Bool.random() ? 1 : -1)
            }
            walk.step(
                in: Self.bounds(in: screen.visibleFrame, petSize: petSize),
                drift: drift,
                pace: zoomies ? RoamingWalk.zoomiesPace(atTick: zoomiesTick - 1) : 1
            )
            pose.facingRight = walk.facingRight
            hop = walk.hop(atStep: stepCounter) * (zoomies ? 1.6 : 1)
                * SpriteLibrary.canvasSize / Self.basePetSize
        } else {
            // Standing still, it faces whichever way the engine says — which
            // is how a play turns to and fro on the spot.
            pose.facingRight = engine.facingRight
        }

        // The bounce is drawn inside the panel, not by moving it: moving the
        // panel carried the shadow up with the dog and, at the top of the
        // screen, lifted it into the menu bar.
        pose.lift = hop

        // The window server does not early-return on an unchanged origin, so
        // a standing Pet would otherwise pay for a move eight times a second.
        let origin = walk.position
        guard origin != lastPlacedOrigin else { return }
        panel.setFrameOrigin(origin)
        lastPlacedOrigin = origin
    }

    /// True while the mouse is held down over the Pet. Scoped to the Pet's own
    /// frame so holding a click anywhere else on screen doesn't freeze it.
    private func isBeingDragged(_ panel: NSPanel) -> Bool {
        guard NSEvent.pressedMouseButtons != 0 else { return false }
        return panel.frame.insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation)
    }

    private func makePanel(state: AppState, companion: Companion) -> NSPanel {
        let panel = NSPanel.overlay(size: NSSize(width: petSize, height: petSize))
        // The Pet, unlike its Bubble, can be picked up.
        panel.isMovableByWindowBackground = true
        panel.becomesKeyOnlyIfNeeded = true
        let pet = PetHostingView(rootView: RoamingPetView(state: state, companion: companion, pose: pose))
        pet.onDoubleClick = { [weak self] in
            self?.toggleNudge(from: NSEvent.mouseLocation)
        }
        panel.contentView = pet
        return panel
    }
}

/// The roaming Pet's content view, which exists to hear the double-click that
/// Nudges it.
///
/// SwiftUI content with nothing interactive in it hit-tests to nothing, which
/// is what lets the window's own background drag carry the Pet around — and
/// also what keeps clicks from ever reaching a view. Claiming the frame takes
/// the drag away, so ordinary clicks are handed back to the window as one.
private final class PetHostingView: NSHostingView<RoamingPetView> {
    var onDoubleClick: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        // The first click of a pair drags; letting go leaves the second click
        // to arrive here as the Nudge.
        guard event.clickCount == 2 else {
            window?.performDrag(with: event)
            return
        }
        onDoubleClick?()
    }
}
