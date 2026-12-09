import AppKit

/// The app's entry point.
///
/// AppKit owns the shell rather than a SwiftUI `App`. The app's primary
/// surface is a status item whose menu has to open the control window, and
/// SwiftUI offers no way to open a `Window` scene from AppKit code — so the
/// status item and the window are owned together here. The window is then
/// simply never created until it's asked for, rather than relying on
/// launch-suppression. Everything inside the window is still SwiftUI.
@main
@MainActor
enum CompanionMain {
    /// `NSApplication.delegate` is weak, so the delegate is owned here.
    private static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        // `NSApplicationMain` wires the delegate through the main nib's
        // File's Owner, and this project has no nib — so it has to be set by
        // hand or `applicationDidFinishLaunching` never runs.
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

/// Owns the app shell: the status item, the control window, the main menu, and
/// the Dock menu.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The one composition root. Owned here rather than reached for globally,
    /// so nothing below has a hidden dependency on it.
    private let state = AppState()
    private let statusItem = StatusItemController()
    private let controlWindow = ControlWindowController()
    private let partyWindow = DogPartyWindowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.makeMainMenu(target: self)
        statusItem.install(
            state: state,
            openPreferences: { [weak self] in self?.openPreferences() },
            openParty: { [weak self] in self?.partyWindow.show() }
        )
        state.onAppearanceChange = { [weak self] in self?.statusItem.refreshIcon() }
        state.start()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let title = state.habitat == .dock ? "Roam the Screen" : "Return to the Dock"
        menu.addItem(withTitle: title, action: #selector(toggleHabitat), keyEquivalent: "")
        return menu
    }

    /// Clicking the Dock icon is clicking the Pet — it must not summon a
    /// window. Preferences lives in the status item.
    ///
    /// `false` means "do nothing"; `true` would ask AppKit to carry on with
    /// its usual reopen handling, which is the default and the opposite of
    /// what's wanted here.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        false
    }

    @objc private func toggleHabitat() {
        state.toggleHabitat()
    }

    @objc private func openPreferences() {
        controlWindow.show(state: state)
    }

    /// A minimal main menu. The Pet keeps a Dock icon, so the app can become
    /// frontmost and needs the standard shortcuts — but every control that is
    /// actually ours lives in the status item.
    private static func makeMainMenu(target: AppDelegate) -> NSMenu {
        let appMenu = NSMenu()
        let preferences = NSMenuItem(
            title: "Preferences…",
            action: #selector(openPreferences),
            keyEquivalent: ","
        )
        preferences.target = target
        appMenu.addItem(preferences)
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Hide Companion",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit Companion",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        let appItem = NSMenuItem()
        appItem.submenu = appMenu

        let mainMenu = NSMenu()
        mainMenu.addItem(appItem)
        return mainMenu
    }
}
