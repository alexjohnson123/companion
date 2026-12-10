import AppKit

/// Loads and caches the bundled sprite-sheet Companion frames, mirrored to
/// match the walk direction.
@MainActor
enum SpriteLibrary {
    /// Canvas edge in points every frame is drawn at: 12× the 32-pixel grid
    /// every Companion is drawn on, and 1:1 with the exported 384px frames, so
    /// nearest-neighbour scaling lands each art pixel on an equal square block.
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

    /// How far the sprite rises, in canvas points, on each tick of a hop:
    /// two ticks on the ground to push off, then a short, sharp arc of three,
    /// coming down a little faster than it went up. Five ticks is a hop every
    /// 0.625 seconds at the engine's 8 fps, with under 0.4 of it in the air:
    /// a longer, rounder arc read as floating rather than jumping. Negative
    /// is up. Kept within the empty space every Companion's art leaves above
    /// its head.
    static let hopOffsets: [CGFloat] = [0, 0, -46, -58, -40]

    /// Which frame of the play bow a stretch shows on each of its ticks:
    /// down into the bow, rump up and held, then back out of it.
    nonisolated static let stretchPoses = [0, 0, 0, 0, 1, 1, 1, 1, 1, 0, 0, 0]

    /// Which bundled frame a Behavior shows on a given tick: the art it draws
    /// from, and the index into that art.
    nonisolated static func pose(companion: Companion, behavior: Behavior, frameIndex: Int) -> (art: Behavior, index: Int) {
        let art = companion.artBehavior(for: behavior)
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
        if behavior == .zoomies, art == .wander, frames == 4 {
            pose = step.isMultiple(of: 2) ? 0 : 2
        }
        if behavior == .stretch, art == .play, frames == 3 {
            pose = stretchPoses[frameIndex % stretchPoses.count]
        }
        return (art, pose)
    }

    /// `frameIndex` is the engine's raw tick counter; how long each frame is
    /// held is the Behavior's business. `lift` raises the dog by that many
    /// canvas points on top of anything the Behavior does, for a Habitat's
    /// own bounce. The art has no ground shadow, so nothing is left behind.
    static func frame(
        companion: Companion,
        behavior: Behavior,
        frameIndex: Int,
        facingRight: Bool,
        lift: CGFloat = 0
    ) -> NSImage? {
        let frames = max(companion.frameCount(for: behavior), 1)
        let step = frameIndex / Companion.ticksPerFrame(for: behavior)
        let pose = pose(companion: companion, behavior: behavior, frameIndex: frameIndex).index
        // A Behavior with one bundled frame would otherwise sit perfectly
        // still, which reads as frozen rather than resting.
        let motion: CGFloat = if behavior == .hop {
            hopOffsets[frameIndex % hopOffsets.count]
        } else if frames == 1 {
            breathOffsets[step % breathOffsets.count]
        } else {
            0
        }
        let offset = motion - lift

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
            NSGraphicsContext.saveGraphicsState()
            if !facingRight {
                let transform = NSAffineTransform()
                transform.translateX(by: bounds.width, yBy: 0)
                transform.scaleX(by: -1, yBy: 1)
                transform.concat()
            }
            // Flipped context: a positive offset settles the dog downward, a
            // negative one lifts it.
            base.draw(in: bounds.offsetBy(dx: 0, dy: offset))
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
    }
}
