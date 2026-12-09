import AppKit

/// The surface a Pet is drawn onto when it lives in the Dock.
///
/// A protocol because the Dock tile is process-global AppKit state: a test
/// that wants to check what the Pet would draw must not install anything on
/// the real Dock.
@MainActor
protocol PetTileRendering: AnyObject {
    func render(
        companion: Companion,
        behavior: Behavior,
        frameIndex: Int,
        facingRight: Bool
    )

    /// Restores the plain app icon (used while the pet roams the screen).
    func clear()
}

/// Renders the Pet inside the app's Dock tile by installing a custom content
/// view and redrawing it on each tick.
@MainActor
final class DockTileController: PetTileRendering {
    private let tileView = DockTileView()
    private var installed = false
    private var lastImage: NSImage?
    private var lastBehavior: Behavior?

    func render(
        companion: Companion,
        behavior: Behavior,
        frameIndex: Int,
        facingRight: Bool
    ) {
        let image = PetRenderer.frame(
            companion: companion,
            behavior: behavior,
            frameIndex: frameIndex,
            facingRight: facingRight
        )

        // Poses are held for several ticks and repeated within a Behavior, so
        // most ticks would push a byte-identical tile. The renderer caches by
        // pose, so an unchanged pose hands back the same instance — and
        // `dockTile.display()` is the most expensive call on the tick path.
        if installed, image === lastImage, behavior == lastBehavior { return }
        lastImage = image
        lastBehavior = behavior

        if !installed {
            NSApp.dockTile.contentView = tileView
            installed = true
        }
        tileView.frame = NSRect(origin: .zero, size: NSApp.dockTile.size)
        tileView.configure(image: image, behavior: behavior)
        NSApp.dockTile.display()
    }

    func clear() {
        guard installed else { return }
        NSApp.dockTile.contentView = nil
        installed = false
        lastImage = nil
        lastBehavior = nil
        NSApp.dockTile.display()
    }
}

/// Draws one sprite frame filling the Dock tile, with the Behavior's badge
/// over it. Facing is already baked into the composed frame.
private final class DockTileView: NSView {
    private var image: NSImage?
    private var behavior: Behavior = .wander

    func configure(image: NSImage?, behavior: Behavior) {
        self.image = image
        self.behavior = behavior
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        NSGraphicsContext.current?.imageInterpolation = .none

        let target = bounds.insetBy(dx: bounds.width * 0.06, dy: bounds.height * 0.06)
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1)

        if let badge = behavior.badge {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: bounds.height * 0.2),
                .foregroundColor: NSColor.white.withAlphaComponent(0.9),
                .strokeColor: NSColor.black.withAlphaComponent(0.6),
                .strokeWidth: -3.0,
            ]
            NSAttributedString(string: badge, attributes: attributes)
                .draw(at: NSPoint(x: bounds.width * 0.58, y: bounds.height * 0.72))
        }
    }
}
