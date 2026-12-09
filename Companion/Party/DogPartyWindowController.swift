import AppKit
import SwiftUI

/// Hosts the Dog Party window. Like the control window, it is built on first
/// request, and closing it drops the scene so nothing animates unseen.
@MainActor
final class DogPartyWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        if window.contentView is NSHostingView<DogPartyView> == false {
            window.contentView = NSHostingView(rootView: DogPartyView())
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// The party redraws at 30 fps; left in place behind a closed window it
    /// would keep doing so for the rest of the app's life.
    func windowWillClose(_ notification: Notification) {
        guard let window else { return }
        window.contentView = NSView(frame: window.contentView?.frame ?? .zero)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: DogPartyView.contentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Dog party!"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
