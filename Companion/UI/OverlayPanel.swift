import AppKit

extension NSPanel {
    /// A borderless, transparent panel that floats over everything and follows
    /// the user across Spaces and full-screen apps.
    ///
    /// Both on-screen surfaces — the roaming Pet and its Bubble — are built
    /// from this. The Bubble is attached to the Pet's panel as a child window,
    /// so the two have to agree on window level and collection behavior;
    /// sharing the factory is what keeps them from drifting apart.
    static func overlay(size: NSSize) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        return panel
    }
}
