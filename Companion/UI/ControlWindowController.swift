import AppKit
import SwiftUI

/// Hosts the control window. Built on first request and kept afterwards, so
/// the app launches with nothing on screen and reopening is instant.
@MainActor
final class ControlWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var hasContent = false

    func show(state: AppState) {
        let window = self.window ?? makeWindow()
        self.window = window
        if !hasContent {
            window.contentView = NSHostingView(rootView: ControlView(state: state))
            hasContent = true
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// The window is cheap to keep; its hosting view is not. `ControlView`
    /// shows the live Pet, so left in place it would keep re-rendering at the
    /// engine's tick rate behind a closed window.
    func windowWillClose(_ notification: Notification) {
        guard let window else { return }
        window.contentView = NSView(frame: window.contentView?.frame ?? .zero)
        hasContent = false
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: ControlView.contentSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Companion"
        window.delegate = self
        // Closing must hide the window, not destroy it — the controller keeps
        // the reference so the next Preferences click reuses it.
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
