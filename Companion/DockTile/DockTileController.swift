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
        facingRight: Bool,
        dream: Dream?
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
    private var lastDream: Dream?

    func render(
        companion: Companion,
        behavior: Behavior,
        frameIndex: Int,
        facingRight: Bool,
        dream: Dream?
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
        if installed, image === lastImage, behavior == lastBehavior, dream == lastDream { return }
        lastImage = image
        lastBehavior = behavior
        lastDream = dream

        if !installed {
            NSApp.dockTile.contentView = tileView
            installed = true
        }
        tileView.frame = NSRect(origin: .zero, size: NSApp.dockTile.size)
        // The bubble trails back over the body, as it does on a roaming Pet.
        let thought = dream.flatMap { dream -> DockTileView.Thought? in
            guard let crown = companion.anchors(for: behavior, frameIndex: frameIndex)?.crown else { return nil }
            return DockTileView.Thought(
                image: dream.image(flipped: facingRight),
                crown: crown,
                facingRight: facingRight
            )
        }
        tileView.configure(image: image, behavior: behavior, thought: thought)
        NSApp.dockTile.display()
    }

    func clear() {
        guard installed else { return }
        NSApp.dockTile.contentView = nil
        installed = false
        lastImage = nil
        lastBehavior = nil
        lastDream = nil
        NSApp.dockTile.display()
    }
}

/// Draws one sprite frame filling the Dock tile, with the Behavior's badge
/// over it. Facing is already baked into the composed frame.
private final class DockTileView: NSView {
    /// A thought bubble, and the top of the head it rises from.
    struct Thought {
        let image: NSImage
        let crown: GridPoint
        let facingRight: Bool
    }

    private var image: NSImage?
    private var behavior: Behavior = .wander
    private var thought: Thought?

    /// The bubble is drawn at half the Pet's pixel size. The Pet fills the
    /// tile, so at full size its dream would not fit above it.
    private static let thoughtScale: CGFloat = 0.5

    func configure(image: NSImage?, behavior: Behavior, thought: Thought? = nil) {
        self.image = image
        self.behavior = behavior
        self.thought = thought
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        NSGraphicsContext.current?.imageInterpolation = .none

        let target = bounds.insetBy(dx: bounds.width * 0.06, dy: bounds.height * 0.06)
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1)

        if let thought {
            // A dream takes the z's place while it lasts.
            let grid = CGFloat(SpriteManifest.bundled.grid)
            let unit = target.width / grid
            let pixel = unit * Self.thoughtScale
            let column = CGFloat(thought.crown.x) + 0.5
            let crownX = target.minX + (thought.facingRight ? column : grid - column) * unit
            let crownY = target.minY + (grid - CGFloat(thought.crown.y)) * unit
            let width = CGFloat(DreamSprite.columns) * pixel
            // The first dot of the bubble sits over the crown: fourth column
            // from whichever side the bubble starts on.
            let lead = (thought.facingRight ? CGFloat(DreamSprite.columns) - 3.5 : 3.5) * pixel
            let x = min(max(crownX - lead, bounds.minX), bounds.maxX - width)
            thought.image.draw(
                in: NSRect(x: x, y: crownY, width: width, height: CGFloat(DreamSprite.rows) * pixel),
                from: .zero,
                operation: .sourceOver,
                fraction: 1
            )
        } else if let badge = behavior.badge {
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
