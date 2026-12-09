import AppKit

/// Loads and caches the bundled sprite-sheet Companion frames, mirrored to
/// match the walk direction.
@MainActor
enum SpriteLibrary {
    /// Canvas edge in points every frame is drawn at. A whole multiple of
    /// every art source in this project — 4× Rogue's 96 and 1:1 with the 384px
    /// sprite sheets — so nearest-neighbour scaling lands each art pixel on an
    /// equal square block.
    static let canvasSize: CGFloat = 384

    private static var cache: [CacheKey: NSImage] = [:]

    private struct CacheKey: Hashable {
        let companion: Companion
        let behavior: Behavior
        let pose: Int
        let facingRight: Bool
        let offset: CGFloat
    }

    /// How far the sprite sinks, in canvas points, on each step of a breath.
    /// Only used where the bundled art is a single frame and so cannot animate
    /// on its own. Measured against `canvasSize` so it stays visible once the
    /// frame is scaled down into a Dock tile.
    static let breathOffsets: [CGFloat] = [0, 3, 6, 3]

    /// How far the sprite rises, in canvas points, on each tick of a hop: a
    /// quick, high arc every three-quarters of a second at the engine's 8 fps.
    /// Negative is up. Kept within the empty space every Companion's art
    /// leaves above its head.
    static let hopOffsets: [CGFloat] = [0, -36, -56, -62, -56, -36]

    /// `frameIndex` is the engine's raw tick counter; how long each frame is
    /// held is the Behavior's business.
    static func frame(
        companion: Companion,
        behavior: Behavior,
        frameIndex: Int,
        facingRight: Bool
    ) -> NSImage? {
        let frames = max(companion.frameCount(for: behavior), 1)
        let step = frameIndex / Companion.ticksPerFrame(for: behavior)
        var pose = step % frames
        // Zoomies on borrowed walk art: alternate the walk's two full strides
        // (frames 0 and 2 in the drawn dogs' WALK tables; 1 and 3 are the
        // passing poses between them) on every tick, which doubles the walk's
        // cadence. A tick is the fastest a frame can change,
        // so this is as quick as the legs can go without frames of their own,
        // and without it the feet slide while the dog covers three times the
        // ground.
        if behavior == .zoomies, companion.artBehavior(for: .zoomies) == .wander, frames == 4 {
            pose = step.isMultiple(of: 2) ? 0 : 2
        }
        // A Behavior with one bundled frame would otherwise sit perfectly
        // still, which reads as frozen rather than resting.
        let offset: CGFloat = if behavior == .hop {
            hopOffsets[frameIndex % hopOffsets.count]
        } else if frames == 1 {
            breathOffsets[step % breathOffsets.count]
        } else {
            0
        }

        let key = CacheKey(
            companion: companion,
            behavior: behavior,
            pose: pose,
            facingRight: facingRight,
            offset: offset
        )
        if let cached = cache[key] { return cached }

        let name = companion.resourceName(for: behavior, index: pose)
        guard let base = Bundle(for: BehaviorEngine.self).image(forResource: name) else {
            // The Habitat draws nothing at all when this happens, so an
            // invisible Pet is otherwise the only symptom.
            Log.pet.error("missing sprite art: \(name, privacy: .public)")
            return nil
        }
        let image = rendered(base, facingRight: facingRight, offset: offset)
        cache[key] = image
        return image
    }

    /// Facing is baked into the frame, so callers must not flip it again.
    private static func rendered(_ base: NSImage, facingRight: Bool, offset: CGFloat) -> NSImage {
        let size = NSSize(width: canvasSize, height: canvasSize)
        return NSImage(size: size, flipped: true) { bounds in
            NSGraphicsContext.current?.imageInterpolation = .none
            // Flipped context: a positive offset settles the Pet downward, a
            // negative one lifts it.
            let target = bounds.offsetBy(dx: 0, dy: offset)
            guard !facingRight else {
                base.draw(in: target)
                return true
            }
            NSGraphicsContext.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: bounds.width, yBy: 0)
            transform.scaleX(by: -1, yBy: 1)
            transform.concat()
            base.draw(in: target)
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
    }
}
