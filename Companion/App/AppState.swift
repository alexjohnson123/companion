import AppKit
import Foundation
import Observation

/// Where the Pet currently lives.
enum Habitat: String, CaseIterable, Sendable {
    case dock
    case roaming
}

/// Who leaves the Dock when the Pet roams the screen.
enum RoamMode: String, CaseIterable, Sendable {
    /// Just the chosen Companion.
    case single
    /// Every Companion checked in Preferences, each walking its own path.
    case checked
}

/// Composition root: owns the behavior engine and both Habitat renderers,
/// and routes each engine tick to whichever Habitat is active.
///
/// Building one has no side effects — no timers, no filesystem watchers, no
/// Dock tile. `start()` is what brings it to life, so a test can construct the
/// whole graph, drive it by hand, and never touch the real machine.
@MainActor
@Observable
final class AppState {
    let engine: BehaviorEngine
    let agents: AgentSessionMonitor

    var habitat: Habitat = .dock {
        didSet {
            guard habitat != oldValue else { return }
            applyHabitat()
        }
    }

    /// How large the Pet draws, as a percentage of its natural size. Applies
    /// to the roaming Habitat; a Dock tile is sized by macOS. Persisted.
    var petScale: Int {
        didSet {
            guard petScale != oldValue else { return }
            defaults.set(petScale, forKey: Self.petScaleKey)
            for roamer in roamers.values { roamer.resize(to: petSide) }
            appearanceDidChange()
        }
    }

    /// The range the Preferences slider offers, and the value it starts at.
    static let petScaleRange = 25...300
    static let defaultPetScale = 100
    private static let petScaleKey = "petScale"

    /// The side length the roaming Pet draws at, after the size preference.
    var petSide: CGFloat {
        RoamingController.basePetSize * CGFloat(petScale) / 100
    }

    /// Which Pet the user keeps; persisted across launches.
    var companion: Companion {
        didSet {
            guard companion != oldValue else { return }
            companion.save(to: defaults)
            syncRoamers()
            appearanceDidChange()
        }
    }

    /// Called when the Pet's look changes, for surfaces that draw it outside a
    /// Habitat and so don't re-render on a tick — the status item's icon.
    var onAppearanceChange: (() -> Void)?

    /// Whether roaming takes just the chosen Companion or every checked one.
    /// Persisted.
    var roamMode: RoamMode {
        didSet {
            guard roamMode != oldValue else { return }
            defaults.set(roamMode.rawValue, forKey: Self.roamModeKey)
            syncRoamers()
        }
    }

    /// The Companions checked to roam together. Persisted; every dog starts
    /// checked, so switching to "all checked" puts them all out at once.
    var roamingDogs: Set<Companion> {
        didSet {
            guard roamingDogs != oldValue else { return }
            defaults.set(roamingDogs.map(\.rawValue).sorted(), forKey: Self.roamingDogsKey)
            syncRoamers()
        }
    }

    private static let roamModeKey = "roamMode"
    private static let roamingDogsKey = "roamingDogs"

    /// Who is on screen while roaming, in Companion order. With nothing
    /// checked the chosen Companion roams alone, so leaving the Dock never
    /// leaves the screen empty.
    var roamingCompanions: [Companion] {
        switch roamMode {
        case .single:
            return [companion]
        case .checked:
            let checked = Companion.allCases.filter(roamingDogs.contains)
            return checked.isEmpty ? [companion] : checked
        }
    }

    private let dockTile: any PetTileRendering
    /// One roaming window per Companion on screen.
    private var roamers: [Companion: RoamingController] = [:]
    private let makeRoamer: () -> RoamingController
    private let bubble: MessageBubbleController
    private let defaults: UserDefaults
    /// Asking for Accessibility puts a system dialog on screen, so it is a
    /// seam: tests supply a no-op rather than prompting whoever runs them.
    private let requestBubbleAnchorAccess: () -> Void

    init(
        engine: BehaviorEngine = BehaviorEngine(),
        agents: AgentSessionMonitor = AgentSessionMonitor(),
        dockTile: any PetTileRendering = DockTileController(),
        makeRoamer: @escaping () -> RoamingController = { RoamingController() },
        bubble: MessageBubbleController = MessageBubbleController(),
        defaults: UserDefaults = .standard,
        requestBubbleAnchorAccess: @escaping () -> Void = { DockIconLocator.requestAccessIfNeeded() }
    ) {
        self.engine = engine
        self.agents = agents
        self.dockTile = dockTile
        self.makeRoamer = makeRoamer
        self.bubble = bubble
        self.defaults = defaults
        self.requestBubbleAnchorAccess = requestBubbleAnchorAccess
        companion = Companion.load(from: defaults)
        roamMode = defaults.string(forKey: Self.roamModeKey).flatMap(RoamMode.init(rawValue:)) ?? .single
        let storedDogs = (defaults.stringArray(forKey: Self.roamingDogsKey) ?? []).compactMap(Companion.init(rawValue:))
        roamingDogs = defaults.object(forKey: Self.roamingDogsKey) == nil ? Set(Companion.allCases) : Set(storedDogs)
        // Clamped on the way in: a value hand-edited into defaults, or left by
        // an older build with a different range, must not size the Pet off the
        // screen or down to nothing.
        let stored = defaults.object(forKey: Self.petScaleKey) as? Int ?? Self.defaultPetScale
        petScale = min(max(stored, Self.petScaleRange.lowerBound), Self.petScaleRange.upperBound)
    }

    /// Wires the collaborators together and starts them. Call once, at launch.
    func start() {
        engine.onTick = { [weak self] in
            self?.renderTick()
        }
        agents.onMessage = { [weak self] message in
            self?.present(message)
        }
        // The Pet is a readout of the Agent Sessions, so Status drives Behavior.
        agents.onStatusChange = { [weak self] status in
            self?.engine.reflect(status)
        }
        // Deliberately not through `present`: a greeting must not set the Pet
        // playing, because the play would cut short the plea it belongs to.
        engine.onPlead = { [weak self] in
            self?.showBubble(Self.greeting)
        }
        engine.start()
        agents.start()
        applyHabitat()
    }

    func stop() {
        engine.stop()
        agents.stop()
    }

    func toggleHabitat() {
        habitat = habitat == .dock ? .roaming : .dock
    }

    /// Shows a Bubble the way a real Agent Session would, for demonstrating
    /// one without waiting for a session to say something.
    func presentSampleBubble() {
        present("companion — wants to run: git push")
    }

    /// What the Pet says while it has your eye. A plea is the Pet asking for
    /// something to do; this is that ask in words.
    private static let greeting = "hi"

    /// Puts a Bubble over the Pet and sets it playing — how an Agent Session's
    /// message arrives.
    private func present(_ message: String) {
        showBubble(message)
        engine.celebrate()
    }

    /// Puts a Bubble over the Pet, wherever it currently lives. The one path a
    /// Bubble reaches the screen by.
    private func showBubble(_ message: String) {
        bubble.show(message, above: habitat == .roaming ? bubbleAnchor : nil)
    }

    /// The roaming window a Bubble rides on: the chosen Companion's, or the
    /// first dog out if the chosen one isn't roaming.
    private var bubbleAnchor: NSWindow? {
        roamers[companion]?.petWindow
            ?? roamingCompanions.lazy.compactMap { self.roamers[$0]?.petWindow }.first
    }

    /// Redraws every surface that shows the Pet but isn't driven by a tick.
    private func appearanceDidChange() {
        // The roaming view re-renders via Observation; only the Dock tile
        // needs an explicit redraw.
        if habitat == .dock { renderTick() }
        onAppearanceChange?()
    }

    private func applyHabitat() {
        switch habitat {
        case .dock:
            for roamer in roamers.values { roamer.hide() }
            roamers = [:]
            // Bubbles can only point at the Dock icon with Accessibility
            // access; ask on the way in, not at launch.
            requestBubbleAnchorAccess()
            renderTick()
        case .roaming:
            dockTile.clear()
            syncRoamers()
        }
    }

    /// Puts exactly `roamingCompanions` on screen: sends home any dog no
    /// longer wanted and lets each newcomer walk on, spaced along the bottom
    /// of the screen. Dogs already out keep walking where they are.
    private func syncRoamers() {
        guard habitat == .roaming else { return }
        let wanted = roamingCompanions
        for (companion, roamer) in roamers where !wanted.contains(companion) {
            roamer.hide()
            roamers[companion] = nil
        }
        for (slot, companion) in wanted.enumerated() where roamers[companion] == nil {
            let roamer = makeRoamer()
            roamers[companion] = roamer
            roamer.show(state: self, companion: companion, slot: slot, of: wanted.count)
        }
    }

    private func renderTick() {
        switch habitat {
        case .dock:
            dockTile.render(
                companion: companion,
                behavior: engine.behavior,
                frameIndex: engine.frameIndex,
                facingRight: engine.facingRight
            )
        case .roaming:
            // The SwiftUI pet view re-renders via Observation; only movement is manual.
            for roamer in roamers.values { roamer.step(engine: engine) }
        }
    }
}
