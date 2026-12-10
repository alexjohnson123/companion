import Foundation
import Observation

/// Drives the active Pet's Behavior: advances animation frames on a fixed
/// tick, and takes its Behavior from the Status of the live Agent Sessions
/// rather than from a timer. The Pet is a readout, so what it is doing always
/// answers "what are my agents doing".
@MainActor
@Observable
final class BehaviorEngine {
    /// Seconds between ticks. One tick = one animation frame step (8 fps).
    nonisolated static let tickInterval: Duration = .milliseconds(125)
    /// The same rate as ticks a second, for animations driven by a clock.
    nonisolated static var ticksPerSecond: Double {
        let (seconds, attoseconds) = tickInterval.components
        return 1 / (Double(seconds) + Double(attoseconds) / 1e18)
    }

    private(set) var behavior: Behavior = .sleep
    private(set) var frameIndex = 0
    private(set) var facingRight = true

    /// A Behavior held for demonstration. Nil — the normal case — means the
    /// Pet is a readout of the Agent Sessions.
    private(set) var pinned: Behavior?

    /// How long a celebration lasts — a couple of seconds at the tick rate,
    /// short enough to sit inside the Bubble that prompted it.
    nonisolated static let playTicks = 20

    /// A play happens on the spot, turning to face the other way once per
    /// pass of the bow: three frames held two ticks each.
    nonisolated static let playTurnTicks = 6

    /// How long the Pet looks up at you, and how long it sleeps between those
    /// looks. Varied rather than fixed so the pleas don't land on a metronome;
    /// at the tick rate the wait works out to 5–20 seconds, so an idle Pet asks
    /// for something to do often.
    nonisolated static let pleadTicks = 24
    nonisolated static let ticksBetweenPleas = 40...160

    /// A working Pet's time on the move comes in stretches, each a wander or,
    /// with `zoomiesChance`, a run of zoomies. Equal-length odds make the chance the
    /// share of time spent zooming. 5–15 seconds at the tick rate: long
    /// enough to read as a change of mind rather than a flicker.
    nonisolated static let ticksPerStretch = 40...120
    /// The share of a working Pet's moving time spent on zoomies. A variable
    /// rather than a constant only so tests can make it certain either way.
    var zoomiesChance = 0.15

    /// Settle and stretch: with this on, the Pet doesn't flip a switch. It
    /// turns a few circles before it lies down, and stretches before it sets
    /// off to work. Only those two changes get a bridge. A Pet that needs you
    /// still sits at once.
    var settles = false
    /// How long each bridge lasts, and how often a settling Pet turns round.
    nonisolated static let settleTicks = 12
    nonisolated static let stretchTicks = 12
    nonisolated static let settleTurnTicks = 4
    private var bridgeTicksRemaining = 0

    /// Dreams: with this on, some of a sleeping Pet's naps have a dream in
    /// them. `dream` counts the dreams it has had, and is nil between them;
    /// each Companion turns the number into something of its own to dream of.
    var dreams = false
    private(set) var dream: Int?
    /// The share of naps that have a dream in them. A variable only so tests
    /// can make it certain either way.
    var dreamChance = 0.4
    /// A dream comes a few seconds into a nap, always before the next plea
    /// is due, and lasts three seconds.
    nonisolated static let ticksBeforeDream = 12...32
    nonisolated static let dreamTicks = 24
    private var dreamsHad = 0
    private var ticksUntilDream = 0
    private var dreamTicksRemaining = 0

    private var ticksUntilTurn = 80
    private var ticksUntilStretchEnds = Int.random(in: BehaviorEngine.ticksPerStretch)
    private var ticksUntilPlea = Int.random(in: BehaviorEngine.ticksBetweenPleas)
    private var pleadTicksRemaining = 0

    /// Called after every tick, once state is updated. The composition root
    /// routes this to whichever Habitat is currently rendering.
    var onTick: (() -> Void)?

    /// Called as a plea begins, so the Pet can greet you while it has your eye.
    /// Fires for the Pet's own pleas only — a pinned `.plead` is a
    /// demonstration of the pose, not the Pet actually asking for anything.
    var onPlead: (() -> Void)?

    /// The Status the Pet returns to once a celebration finishes.
    private var status: AgentStatus = .quiet
    private var playTicksRemaining = 0

    private var loop: Task<Void, Never>?

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                // Tolerance lets the OS coalesce these wakeups with others; an
                // 8 fps pet needs nothing like millisecond precision, and a
                // tight timer keeps a laptop out of its idle states.
                try? await Task.sleep(for: Self.tickInterval, tolerance: .milliseconds(40))
                guard let self else { return }
                self.tick()
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    /// Advances one animation step; exposed for tests and manual stepping.
    func tick() {
        frameIndex &+= 1

        // A dream runs its course whoever is in charge of the Pet, so one
        // shown on a Pet held asleep for a demonstration still ends.
        if dreamTicksRemaining > 0 {
            dreamTicksRemaining -= 1
            if dreamTicksRemaining == 0 { dream = nil }
        }

        // These only change `behavior`; the single `onTick` below covers the
        // redraw, so nothing here announces itself separately. A pinned Pet is
        // being demonstrated and holds whatever it was given.
        if pinned == nil {
            if playTicksRemaining > 0 {
                playTicksRemaining -= 1
                if playTicksRemaining == 0 {
                    _ = head(to: Self.behavior(for: status))
                }
            } else if bridgeTicksRemaining > 0 {
                bridgeTicksRemaining -= 1
                if bridgeTicksRemaining == 0 {
                    _ = adopt(Self.behavior(for: status))
                }
            } else if pleadTicksRemaining > 0 {
                pleadTicksRemaining -= 1
                if pleadTicksRemaining == 0 {
                    _ = adopt(Self.behavior(for: status))
                    rearmPlea()
                }
            } else if behavior == .sleep, dream != nil {
                // The plea waits its turn: a dog isn't woken mid-dream.
            } else if behavior == .sleep {
                if ticksUntilDream > 0 {
                    ticksUntilDream -= 1
                    if ticksUntilDream == 0 { startDream() }
                }
                ticksUntilPlea -= 1
                if ticksUntilPlea <= 0 {
                    pleadTicksRemaining = Self.pleadTicks
                    _ = adopt(.plead)
                    onPlead?()
                }
            } else if behavior == .wander || behavior == .zoomies {
                ticksUntilStretchEnds -= 1
                if ticksUntilStretchEnds <= 0 {
                    ticksUntilStretchEnds = Int.random(in: Self.ticksPerStretch)
                    _ = adopt(Double.random(in: 0..<1) < zoomiesChance ? .zoomies : .wander)
                }
            }
        }

        if behavior == .play || behavior == .hop, frameIndex.isMultiple(of: Self.playTurnTicks) {
            facingRight.toggle()
        }
        // Circling: it turns round every few steps, and an even number of
        // turns leaves it lying the way it was facing.
        if behavior == .settle, frameIndex.isMultiple(of: Self.settleTurnTicks) {
            facingRight.toggle()
        }

        // Change walking direction occasionally, like a pet changing its mind.
        if behavior == .wander || behavior == .zoomies {
            ticksUntilTurn -= 1
            if ticksUntilTurn <= 0 {
                facingRight.toggle()
                ticksUntilTurn = Int.random(in: 60...160)
            }
        }

        onTick?()
    }

    /// Adopts the Behavior that `activity` reads as. Idempotent — an unchanged
    /// Status leaves the animation mid-stride instead of restarting it.
    ///
    /// A Status that arrives mid-celebration is remembered, not applied: the
    /// play runs its course and the Pet then lands on the newest Status.
    func reflect(_ status: AgentStatus) {
        self.status = status
        // Remembered but not applied while pinned, so releasing the pin lands
        // the Pet on whatever the sessions are actually doing by then.
        guard pinned == nil, playTicksRemaining == 0 else { return }
        // A plea is idle filler; work arriving is exactly what it was asking
        // for, so it gives way immediately. Re-arming is the load-bearing part:
        // without it the countdown stays expired and the Pet pleads again the
        // instant it next lies down, instead of dozing first.
        rearmPlea()
        let next = Self.behavior(for: status)
        // Zoomies are a stretch of the wander, so a Status that still reads
        // as working leaves it to finish rather than snapping back.
        guard !(next == .wander && behavior == .zoomies) else { return }
        // A bridge already on its way there carries on: a second session
        // starting mid-stretch must not cut the stretch short.
        if bridgeTicksRemaining > 0, Self.destination(of: behavior) == next { return }
        if head(to: next) { onTick?() }
    }

    /// Switches to `next`, by way of a settle or a stretch where one belongs.
    private func head(to next: Behavior) -> Bool {
        if settles, let bridge = Self.bridge(from: behavior, to: next) {
            bridgeTicksRemaining = bridge == .settle ? Self.settleTicks : Self.stretchTicks
            return adopt(bridge)
        }
        bridgeTicksRemaining = 0
        return adopt(next)
    }

    /// The bridge between two Behaviors, if that change gets one: circling
    /// into sleep from anything upright, and a stretch out of it into work.
    nonisolated static func bridge(from current: Behavior, to next: Behavior) -> Behavior? {
        switch (current, next) {
        case (.wander, .sleep), (.zoomies, .sleep), (.sit, .sleep), (.play, .sleep): .settle
        case (.sleep, .wander), (.plead, .wander): .stretch
        default: nil
        }
    }

    /// Where a bridge leads.
    nonisolated static func destination(of bridge: Behavior) -> Behavior? {
        switch bridge {
        case .settle: .sleep
        case .stretch: .wander
        default: nil
        }
    }

    /// Ticks since the current dream began; 0 when there is none.
    var dreamAge: Int {
        dream == nil ? 0 : Self.dreamTicks - dreamTicksRemaining
    }

    private func startDream() {
        dream = dreamsHad
        dreamsHad += 1
        dreamTicksRemaining = Self.dreamTicks
    }

    /// Starts a dream now, for showing one without waiting. Only a sleeping
    /// Pet dreams.
    func dreamNow() {
        guard behavior == .sleep else { return }
        ticksUntilDream = 0
        startDream()
        onTick?()
    }

    /// Ends any plea in progress and sets the wait until the next one.
    private func rearmPlea() {
        pleadTicksRemaining = 0
        ticksUntilPlea = Int.random(in: Self.ticksBetweenPleas)
    }

    /// Interrupts with a short play — what the Pet does when a Bubble arrives.
    func celebrate() {
        guard pinned == nil else { return }
        playTicksRemaining = Self.playTicks
        bridgeTicksRemaining = 0
        // The play replaces any plea in progress, and the countdown starts
        // over, or a Pet that was about to plead would do it the moment the
        // play ends and its "hi" would cut short the Bubble it was playing for.
        rearmPlea()
        if adopt(.play) { onTick?() }
    }

    // MARK: - Demonstrating

    /// Holds `behavior` until released, for showing someone what each state
    /// looks like without waiting for a session to produce it.
    ///
    /// The Status keeps arriving and is remembered throughout; the Pet simply
    /// stops reflecting it, and picks up wherever things stand on release.
    func pin(_ behavior: Behavior) {
        pinned = behavior
        playTicksRemaining = 0
        bridgeTicksRemaining = 0
        rearmPlea()
        if adopt(behavior) { onTick?() }
    }

    /// Hands the Pet back to the Agent Sessions.
    func unpin() {
        guard pinned != nil else { return }
        pinned = nil
        bridgeTicksRemaining = 0
        rearmPlea()
        if adopt(Self.behavior(for: status)) { onTick?() }
    }

    /// Switches Behavior, reporting whether anything actually changed so the
    /// caller can decide whether a redraw is owed.
    @discardableResult
    private func adopt(_ next: Behavior) -> Bool {
        guard next != behavior else { return false }
        behavior = next
        frameIndex = 0
        // Each nap decides afresh whether it has a dream in it. Waking for
        // any reason ends one.
        dream = nil
        dreamTicksRemaining = 0
        ticksUntilDream = next == .sleep && dreams && Double.random(in: 0..<1) < dreamChance
            ? Int.random(in: Self.ticksBeforeDream) : 0
        return true
    }

    /// How each Status reads as a Behavior: an agent at work keeps the Pet
    /// moving, one blocked on the user stops it in place (the Bubble carries
    /// the ask), and nothing running lets it sleep.
    nonisolated static func behavior(for status: AgentStatus) -> Behavior {
        switch status {
        case .working: .wander
        case .waiting: .sit
        case .quiet: .sleep
        }
    }
}
