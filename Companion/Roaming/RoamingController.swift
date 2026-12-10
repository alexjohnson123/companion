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
    /// Sends this Pet after `ball`. Every roaming Pet is sent; one gets it.
    func chase(_ ball: FetchBall)
    /// Drops a treat beside this Pet, which goes and eats it.
    func giveTreat()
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
    private weak var state: AppState?
    private var companion: Companion = .rogue
    /// Which way this Pet faces. Each roaming Pet walks its own path, so its
    /// facing is its own rather than the shared engine's.
    private let pose = RoamingPose()
    /// Hearts and dreams, which rise above the Pet's own panel.
    private let effects = PetEffects()
    /// What this Pet is doing on its own account, apart from the others.
    private var activity: Activity = .none
    /// Ticks into that activity, which is the frame its animation is on.
    private var activityTick = 0
    private var rub = RubDetector(side: RoamingController.basePetSize)
    /// The ball this Pet is after or carrying, while a game is on.
    private weak var ball: FetchBall?
    /// This Pet's treat, where it came to rest, and how much of it is left.
    private let treat = PropWindow()
    private var treatRest: CGPoint = .zero
    private var bitesTaken = 0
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
        rub.side = petSize
        self.state = state
        self.companion = companion
        finishActivity()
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
        rub.side = side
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
        finishActivity()
        effects.close()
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
        effects.tick()
        defer { syncEffects(engine: engine, over: panel) }

        // Hands off while the Pet is actually being held: moving the window
        // under a drag makes it fight the cursor.
        if isBeingDragged(panel) {
            // A ball in its mouth comes along.
            if case .carrying = activity { ball?.carry(at: mouth(at: panel.frame.origin)) }
            return
        }

        // A position we didn't write means the user has just let go, so the
        // Pet carries on from wherever it was dropped.
        if let placed = lastPlacedOrigin, placed.distance(to: panel.frame.origin) > Self.dragTolerance {
            walk.drop(at: panel.frame.origin)
        }

        guard let screen = panel.screen ?? NSScreen.main else { return }
        let bounds = Self.bounds(in: screen.visibleFrame, petSize: petSize)
        if activity == .none {
            roam(engine: engine, in: bounds)
        } else {
            perform(in: bounds)
        }

        // The window server does not early-return on an unchanged origin, so
        // a standing Pet would otherwise pay for a move eight times a second.
        let origin = walk.position
        guard origin != lastPlacedOrigin else { return }
        panel.setFrameOrigin(origin)
        lastPlacedOrigin = origin
    }

    /// The ordinary tick: the Pet does what every Pet is doing.
    private func roam(engine: BehaviorEngine, in bounds: CGRect) {
        // A Pet that has stopped settles down rather than hanging at the top
        // of whichever step it was mid-way through.
        //
        // A play stays put: the Pet bows on the spot and turns to and fro,
        // which the engine handles. So does a settle, which is how it circles.
        var hop: CGFloat = 0
        let zoomies = engine.behavior == .zoomies
        zoomiesTick = zoomies ? zoomiesTick + 1 : 0
        if engine.behavior == .wander || zoomies {
            stepCounter += 1
            // Zoomies weave harder than a stroll, and cut sharply off their
            // line as each dash starts.
            let wobble = RoamingWalk.maxDrift * (zoomies ? 2 : 1)
            var drift = CGFloat.random(in: -wobble...wobble)
            if zoomies, RoamingWalk.zoomiesCutsAt(tick: zoomiesTick - 1) {
                drift += .random(in: 0.6...1.1) * (Bool.random() ? 1 : -1)
            }
            walk.step(
                in: bounds,
                drift: drift,
                pace: zoomies ? RoamingWalk.zoomiesPace(atTick: zoomiesTick - 1) : 1
            )
            pose.facingRight = walk.facingRight
            hop = bounce(atStep: stepCounter, scale: zoomies ? 1.6 : 1)
        } else {
            // Standing still, it faces whichever way the engine says, which
            // is how a play turns to and fro on the spot.
            pose.facingRight = engine.facingRight
        }

        // The bounce is drawn inside the panel, not by moving it: moving the
        // panel lifted a dog at the top of the screen into the menu bar.
        pose.lift = hop
    }

    /// The bounce of a step, in canvas points.
    private func bounce(atStep step: Int, scale: CGFloat = 1) -> CGFloat {
        walk.hop(atStep: step) * scale * SpriteLibrary.canvasSize / Self.basePetSize
    }

    // MARK: - Tricks

    /// What one Pet is busy with on its own account. The engine is shared, so
    /// every Pet out shows the same Behavior; a trick is the exception, and
    /// while one lasts this Pet shows the trick instead.
    private enum Activity: Equatable {
        case none
        /// Being petted: it sits up and wags until the hand goes away.
        case petted(ticksLeft: Int)
        /// Running for the ball.
        case chasing
        /// Bringing the ball back, to stand at this origin.
        case carrying(to: CGPoint)
        /// Ball dropped: a play bow, asking for another throw.
        case bowing(ticksLeft: Int)
        /// Trotting over to a treat.
        case toTreat
        case eating
        /// Treat gone: a look up and a heart.
        case thanking(ticksLeft: Int)
    }

    /// How long a Pet keeps wagging after the last rub: about a second.
    private static let pettedTicks = 9
    /// How fast it goes for a ball and comes back with it, in strolls. A
    /// sprint: the ordinary zoomies would take most of a minute to cross a
    /// screen.
    private static let chasePace: CGFloat = 5.5
    private static let carryPace: CGFloat = 4
    /// The furthest it carries the ball toward the pointer before putting it
    /// down. The whole way is a long wait on a big screen.
    private static let carryReach: CGFloat = 320
    private static let bowTicks = 32
    /// A trot to a treat, ticks per bite, and how long the thanks lasts. The
    /// treat lands a set number of Pet lengths away, so the trot is paced by
    /// the Pet's size and takes a big dog no longer than a small one.
    private static let treatPace: CGFloat = 1.6
    private static let biteTicks = 5
    private static let thanksTicks = 14

    private var grid: CGFloat { CGFloat(SpriteManifest.bundled.grid) }
    /// One art pixel, in points, at the size this Pet is drawn.
    private var unit: CGFloat { petSize / grid }
    /// How far the ground the Pet stands on is above the bottom of its panel.
    private var groundHeight: CGFloat { (grid - CGFloat(SpriteManifest.bundled.ground) - 1) * unit }

    private func begin(_ next: Activity) {
        activity = next
        activityTick = 0
    }

    /// Back to doing what every Pet is doing.
    private func finishActivity() {
        // A Pet called away with the ball in its mouth leaves it where it
        // was, for the others or for another throw.
        if let ball, ball.isHeld(by: self) { ball.drop(at: ball.centre) }
        activity = .none
        activityTick = 0
        pose.behavior = nil
        pose.lift = 0
        treat.close()
        rub.left()
    }

    /// Shows `behavior` on this Pet alone, on tick `frame` of its animation.
    private func show(_ behavior: Behavior, frame: Int, lift: CGFloat = 0) {
        pose.behavior = behavior
        pose.frameIndex = frame
        pose.lift = lift
    }

    /// One tick of whatever trick this Pet is in the middle of.
    private func perform(in bounds: CGRect) {
        activityTick += 1
        switch activity {
        case .none:
            break

        case .petted(let ticksLeft):
            // The plea's own frames, twice as fast: a wag, not a wait.
            show(.plead, frame: activityTick / 2 * Companion.ticksPerFrame(for: .plead))
            if ticksLeft > 1 {
                activity = .petted(ticksLeft: ticksLeft - 1)
            } else {
                finishActivity()
            }

        case .chasing:
            // Someone else has it, or the game is over.
            guard let ball, ball.state == .flying || ball.state == .resting else {
                finishActivity()
                return
            }
            // It runs for where the ball is going from the moment it is
            // thrown, the way a dog watches a ball leave the hand.
            let rest = ball.rest
            let right = rest.x >= walk.position.x + petSize / 2
            let floor = rest.y - CGFloat(PropSprite.ball.rows) / 2 * unit
            let goal = standing(with: nose(for: .zoomies, frame: 0), at: rest.x, floor: floor, facingRight: right)
            let arrived = walk.head(toward: goal, pace: Self.chasePace, in: bounds)
            pose.facingRight = right
            if !arrived {
                show(.zoomies, frame: activityTick, lift: bounce(atStep: activityTick, scale: 1.6))
            } else if ball.claim(by: self) {
                begin(.carrying(to: carryGoal(from: rest)))
                show(.zoomies, frame: 0)
                ball.carry(at: mouth(at: walk.position))
            } else {
                // There first: it bows over the spot until the ball lands.
                show(.play, frame: activityTick)
            }

        case .carrying(let goal):
            guard let ball, ball.isHeld(by: self) else {
                finishActivity()
                return
            }
            let arrived = walk.head(toward: goal, pace: Self.carryPace, in: bounds)
            if !arrived { pose.facingRight = walk.facingRight }
            show(.zoomies, frame: activityTick, lift: arrived ? 0 : bounce(atStep: activityTick, scale: 1.6))
            let held = mouth(at: walk.position)
            ball.carry(at: held)
            if arrived {
                // Put down on the ground it is standing on, just clear of
                // the bow it is about to make.
                let forward: CGFloat = pose.facingRight ? 1 : -1
                let front = inset(ofColumn: CGFloat(nose(for: .play, frame: 0).x) + 1, facingRight: pose.facingRight)
                ball.drop(at: CGPoint(
                    x: walk.position.x + front + forward * (CGFloat(PropSprite.ball.columns) / 2 + 1) * unit,
                    y: walk.position.y + groundHeight + CGFloat(PropSprite.ball.rows) / 2 * unit
                ))
                begin(.bowing(ticksLeft: Self.bowTicks))
                show(.play, frame: 0)
            }

        case .bowing(let ticksLeft):
            show(.play, frame: activityTick)
            if ticksLeft > 1 {
                activity = .bowing(ticksLeft: ticksLeft - 1)
            } else {
                finishActivity()
            }

        case .toTreat:
            let right = treatRest.x >= walk.position.x + petSize / 2
            let pace = Self.treatPace * max(petSize / Self.basePetSize, 1)
            let arrived = walk.head(toward: treatGoal(facingRight: right), pace: pace, in: bounds)
            pose.facingRight = right
            if arrived {
                bitesTaken = 0
                begin(.eating)
                show(.play, frame: 0)
            } else {
                show(.wander, frame: activityTick, lift: bounce(atStep: activityTick))
            }

        case .eating:
            // Head down over it, chewing: the two ends of the play bow.
            let chew = (activityTick / 2).isMultiple(of: 2) ? 0 : 2
            show(.play, frame: chew * Companion.ticksPerFrame(for: .play))
            let bites = (activityTick - 1) / Self.biteTicks
            guard bites != bitesTaken else { return }
            bitesTaken = bites
            if bites <= PropSprite.boneBites.count {
                showBone(columns: PropSprite.boneBites[bites - 1])
            } else {
                treat.close()
                begin(.thanking(ticksLeft: Self.thanksTicks))
                show(.plead, frame: 0)
                addHeart()
            }

        case .thanking(let ticksLeft):
            show(.plead, frame: activityTick)
            if ticksLeft > 1 {
                activity = .thanking(ticksLeft: ticksLeft - 1)
            } else {
                finishActivity()
            }
        }
    }

    // MARK: Where things are

    /// The front of the muzzle on the frame `behavior` shows on tick `frame`.
    private func nose(for behavior: Behavior, frame: Int) -> GridPoint {
        companion.anchors(for: behavior, frameIndex: frame)?.nose
            ?? GridPoint(x: Int(grid) - 4, y: Int(grid) / 2)
    }

    /// How far in from the panel's left edge a column of the art is drawn,
    /// for a Pet facing `facingRight`. Art is drawn facing right and mirrored.
    private func inset(ofColumn column: CGFloat, facingRight: Bool) -> CGFloat {
        (facingRight ? column : grid - column) * unit
    }

    /// The origin to stand at so that `pixel` of the art is at `x`, with the
    /// ground under the Pet's feet at `floor`.
    private func standing(with pixel: GridPoint, at x: CGFloat, floor: CGFloat, facingRight: Bool) -> CGPoint {
        CGPoint(
            x: x - inset(ofColumn: CGFloat(pixel.x) + 0.5, facingRight: facingRight),
            y: floor - groundHeight
        )
    }

    /// Where a carried ball hangs, for a Pet standing at `origin`: just in
    /// front of and below the nose of the frame it is showing.
    private func mouth(at origin: CGPoint) -> CGPoint {
        let nose = nose(for: pose.behavior ?? .wander, frame: pose.frameIndex)
        let forward: CGFloat = pose.facingRight ? 1 : -1
        return CGPoint(
            x: origin.x + inset(ofColumn: CGFloat(nose.x) + 0.5, facingRight: pose.facingRight) + forward * unit,
            y: origin.y + (grid - CGFloat(nose.y) - 1.5) * unit + pose.lift * petSize / SpriteLibrary.canvasSize
        )
    }

    /// Where to bring the ball back to: toward the pointer, which is as near
    /// as a Pet can tell to whoever threw it.
    private func carryGoal(from ball: CGPoint) -> CGPoint {
        let pointer = NSEvent.mouseLocation
        let away = ball.distance(to: pointer)
        let reach = min(away, Self.carryReach)
        let target = away > 1
            ? CGPoint(x: ball.x + (pointer.x - ball.x) / away * reach, y: ball.y + (pointer.y - ball.y) / away * reach)
            : ball
        // Its middle goes to the spot, so it ends up under the hand.
        return CGPoint(x: target.x - petSize / 2, y: target.y - petSize / 2)
    }

    // MARK: Fetch

    func chase(_ ball: FetchBall) {
        guard let panel, panel.isVisible else { return }
        finishActivity()
        self.ball = ball
        begin(.chasing)
    }

    // MARK: Treats

    func giveTreat() {
        guard let panel, panel.isVisible, let screen = panel.screen ?? NSScreen.main else { return }
        // A Pet with a ball to think about leaves the treat for later.
        switch activity {
        case .none, .petted: break
        default: return
        }
        finishActivity()

        // It lands a little way in front of the Pet, or behind it if in front
        // is off the screen, and on the ground the Pet is standing on.
        let origin = panel.frame.origin
        let bone = PropSprite.bone
        let width = CGFloat(bone.columns) * unit
        func landing(_ right: Bool) -> CGFloat {
            origin.x + petSize / 2 + (right ? 1 : -1) * petSize * 1.1
        }
        var x = landing(pose.facingRight)
        let visible = screen.visibleFrame.insetBy(dx: width * 2, dy: 0)
        if x < visible.minX || x > visible.maxX { x = landing(!pose.facingRight) }
        let from = CGPoint(x: origin.x + petSize / 2, y: origin.y + petSize * 1.15)
        let to = CGPoint(x: x, y: origin.y + groundHeight + CGFloat(bone.rows) / 2 * unit)
        let toss = Toss(from: from, to: to, apex: petSize * 0.3, flight: 0.45)
        treatRest = toss.rest
        treat.show(bone.image, unit: unit, centre: from)
        treat.toss(toss) {}
        begin(.toTreat)
    }

    /// The origin to stand at to eat: nose at the near end of the bone.
    private func treatGoal(facingRight right: Bool) -> CGPoint {
        let forward: CGFloat = right ? 1 : -1
        let bone = PropSprite.bone
        let nearEnd = treatRest.x - forward * CGFloat(bone.columns) / 2 * unit
        return standing(
            with: nose(for: .play, frame: 0),
            at: nearEnd - forward * unit / 2,
            floor: treatRest.y - CGFloat(bone.rows) / 2 * unit,
            facingRight: right
        )
    }

    /// Shows what is left of the treat, with its bitten end still at the
    /// Pet's nose.
    private func showBone(columns: Int) {
        let forward: CGFloat = pose.facingRight ? 1 : -1
        let nearEnd = treatRest.x - forward * CGFloat(PropSprite.bone.columns) / 2 * unit
        treat.show(
            PropSprite.bone(columns: columns, eatenFromLeft: pose.facingRight),
            unit: unit,
            centre: CGPoint(x: nearEnd + forward * CGFloat(columns) / 2 * unit, y: treatRest.y)
        )
    }

    // MARK: Pets

    /// The pointer moved over the Pet. Enough of that, back and forth, is a
    /// rub: it sits up and wags, and hearts come off its head.
    private func pointerMoved(to point: CGPoint, at time: TimeInterval) {
        guard state?.tricks.contains(.pets) == true else { return }
        switch activity {
        case .none, .petted: break
        default: return
        }
        let hearts = rub.moved(to: point, at: time)
        guard hearts > 0 else { return }
        if case .petted = activity {
            activity = .petted(ticksLeft: Self.pettedTicks)
        } else {
            begin(.petted(ticksLeft: Self.pettedTicks))
            show(.plead, frame: 0)
        }
        for _ in 0..<hearts { addHeart() }
    }

    /// A heart off the top of the head, wherever that is on the frame showing.
    private func addHeart() {
        guard let crown = companion.anchors(for: pose.behavior ?? .plead, frameIndex: pose.frameIndex)?.crown else { return }
        let column = CGFloat(crown.x) + 0.5
        effects.addHeart(atColumn: pose.facingRight ? column : grid - column, row: CGFloat(crown.y))
        if let panel { effects.sync(with: panel, side: petSize) }
    }

    // MARK: Effects

    /// Keeps the window that hearts and dreams are drawn in up to date.
    private func syncEffects(engine: BehaviorEngine, over panel: NSPanel) {
        effects.setDream(dream(engine: engine))
        effects.sync(with: panel, side: petSize)
    }

    /// This Pet's thought bubble, if it is asleep and dreaming.
    private func dream(engine: BehaviorEngine) -> PlacedDream? {
        guard
            activity == .none, engine.behavior == .sleep, let number = engine.dream,
            let crown = companion.anchors(for: .sleep, frameIndex: engine.frameIndex)?.crown
        else { return nil }
        // The bubble trails back over the body, so it stays above the Pet
        // instead of reaching out past its nose and off the screen.
        let flipped = pose.facingRight
        let column = flipped
            ? crown.x - (DreamSprite.columns - 4)
            : Int(grid) - 1 - crown.x - 3
        return PlacedDream(
            image: companion.dream(number, age: engine.dreamAge).image(flipped: flipped),
            column: column,
            row: crown.y - DreamSprite.rows
        )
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
        pet.onPointerMove = { [weak self] point, time in
            self?.pointerMoved(to: point, at: time)
        }
        pet.onPointerExit = { [weak self] in
            self?.rub.left()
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
    /// The pointer moved over the Pet with no button down: where on the
    /// screen, and when.
    var onPointerMove: ((CGPoint, TimeInterval) -> Void)?
    var onPointerExit: (() -> Void)?
    private var pointerArea: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }

    /// Watches the pointer over the Pet whether or not the app is active:
    /// the Pet sits over other apps' windows, and that is where it is petted.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        // Screen coordinates, so a Pet walking under a still pointer isn't
        // mistaken for a hand moving over a still Pet.
        guard let window else { return }
        onPointerMove?(window.convertPoint(toScreen: event.locationInWindow), event.timestamp)
    }

    override func mouseExited(with event: NSEvent) {
        onPointerExit?()
    }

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
