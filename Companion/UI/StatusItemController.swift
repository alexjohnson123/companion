import AppKit

/// The status item: the app's permanent surface, so it can run with nothing on
/// screen. Names the Status, moves the Pet between Habitats, and opens the
/// control window.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private var state: AppState?
    private var openPreferences: (() -> Void)?
    private var openParty: (() -> Void)?

    func install(state: AppState, openPreferences: @escaping () -> Void, openParty: @escaping () -> Void) {
        self.state = state
        self.openPreferences = openPreferences
        self.openParty = openParty

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item
        refreshIcon()
    }

    /// The Pet's own art identifies the app, so the icon follows the chosen
    /// Companion.
    func refreshIcon() {
        guard let state else { return }
        let icon = MenuBarIcon.image(companion: state.companion)
        // Not a template: the point of the icon is that it's the Pet.
        icon.isTemplate = false
        item?.button?.image = icon
    }

    /// Rebuilt on every open, so the Status line and the Habitat toggle can
    /// never show something stale.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let state else { return }
        menu.removeAllItems()

        let status = NSMenuItem(title: state.agents.status.summary, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if state.tricks.contains(.treats) {
            let treats = NSMenuItem(title: Self.treatsLine(state.treats.count()), action: nil, keyEquivalent: "")
            treats.isEnabled = false
            menu.addItem(treats)
        }
        menu.addItem(.separator())

        let habitat = NSMenuItem(
            title: state.habitat == .dock ? "Roam the Screen" : "Return to the Dock",
            action: #selector(toggleHabitat),
            keyEquivalent: ""
        )
        habitat.target = self
        menu.addItem(habitat)

        if state.tricks.contains(.fetch) {
            // Greyed out in the Dock: there is nowhere to throw it.
            let fetch = NSMenuItem(
                title: "Throw a Ball",
                action: state.canThrowBall ? #selector(throwBall) : nil,
                keyEquivalent: ""
            )
            fetch.target = self
            fetch.isEnabled = state.canThrowBall
            menu.addItem(fetch)
        }

        let party = NSMenuItem(title: "Dog party!", action: #selector(showParty), keyEquivalent: "")
        party.target = self
        menu.addItem(party)
        menu.addItem(.separator())

        let preferences = NSMenuItem(title: "Preferences…", action: #selector(showPreferences), keyEquivalent: ",")
        preferences.target = self
        menu.addItem(preferences)
        menu.addItem(.separator())

        let actions = NSMenuItem(title: "Action", action: nil, keyEquivalent: "")
        actions.submenu = makeActionMenu(state: state)
        menu.addItem(actions)
        menu.addItem(.separator())

        menu.addItem(
            withTitle: "Quit Companion",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
    }

    /// What the Action menu can hold. Settling is left out: held, it is a dog
    /// circling on the spot with no nap to circle into.
    static let actionBehaviors = Behavior.allCases.filter { $0 != .settle }

    /// Holds the Pet in one state so it can be shown to someone, rather than
    /// waiting for a session to produce it. Ticked item = what's being held;
    /// "Follow My Sessions" is ticked when the Pet is a readout again.
    private func makeActionMenu(state: AppState) -> NSMenu {
        let menu = NSMenu()
        for behavior in Self.actionBehaviors {
            let item = NSMenuItem(
                title: behavior.displayName,
                action: #selector(pinBehavior(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = behavior.rawValue
            item.state = state.engine.pinned == behavior ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())
        let bubble = NSMenuItem(title: "Show a Bubble", action: #selector(showSampleBubble), keyEquivalent: "")
        bubble.target = self
        menu.addItem(bubble)
        if state.tricks.contains(.treats) {
            let treat = NSMenuItem(title: "Give a Treat", action: #selector(showSampleTreat), keyEquivalent: "")
            treat.target = self
            menu.addItem(treat)
        }
        if state.tricks.contains(.dreams) {
            let dream = NSMenuItem(title: "Show a Dream", action: #selector(showSampleDream), keyEquivalent: "")
            dream.target = self
            menu.addItem(dream)
        }

        menu.addItem(.separator())
        let live = NSMenuItem(title: "Follow My Sessions", action: #selector(unpinBehavior), keyEquivalent: "")
        live.target = self
        live.state = state.engine.pinned == nil ? .on : .off
        menu.addItem(live)
        return menu
    }

    @objc private func pinBehavior(_ sender: NSMenuItem) {
        guard
            let raw = sender.representedObject as? String,
            let behavior = Behavior(rawValue: raw)
        else { return }
        state?.engine.pin(behavior)
    }

    @objc private func unpinBehavior() {
        state?.engine.unpin()
    }

    @objc private func showSampleBubble() {
        state?.presentSampleBubble()
    }

    @objc private func showSampleTreat() {
        state?.presentSampleTreat()
    }

    @objc private func showSampleDream() {
        state?.showSampleDream()
    }

    @objc private func throwBall() {
        state?.throwBall()
    }

    /// The day's treats, as the menu says it.
    static func treatsLine(_ count: Int) -> String {
        switch count {
        case 0: "No treats yet today"
        case 1: "1 treat today"
        default: "\(count) treats today"
        }
    }

    @objc private func toggleHabitat() {
        state?.toggleHabitat()
    }

    @objc private func showPreferences() {
        openPreferences?()
    }

    @objc private func showParty() {
        openParty?()
    }
}

/// The Pet, shrunk to the menu bar. Habitat frames are cached and shared, so
/// the resize draws into a copy rather than resizing one of them.
@MainActor
enum MenuBarIcon {
    /// Fits the menu bar's icon slot without crowding its neighbours.
    static let side: CGFloat = 18

    private static var cache: [Companion: NSImage] = [:]

    static func image(companion: Companion) -> NSImage {
        if let cached = cache[companion] { return cached }

        let source = PetRenderer.frame(
            companion: companion,
            behavior: .sit,
            frameIndex: 0,
            facingRight: true
        )
        let icon = NSImage(size: NSSize(width: side, height: side), flipped: false) { bounds in
            // Nearest-neighbor turns a 384pt sprite into noise at this size;
            // smoothing keeps the silhouette readable.
            NSGraphicsContext.current?.imageInterpolation = .high
            source?.draw(in: bounds)
            return true
        }
        cache[companion] = icon
        return icon
    }
}
