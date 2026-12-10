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
    /// held is the Behavior's business. `lift` raises the dog off the ground
    /// by that many canvas points on top of anything the Behavior does, for a
    /// Habitat's own bounce; its shadow stays where it was.
    static func frame(
        companion: Companion,
        behavior: Behavior,
        frameIndex: Int,
        facingRight: Bool,
        lift: CGFloat = 0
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
        let layers = offset == 0 ? Layers(dog: base, shadow: nil) : layers(of: base, named: name)
        let image = rendered(layers, facingRight: facingRight, offset: offset)
        cache[key] = image
        return image
    }

    /// A frame split into the dog and the shadow it casts on the ground.
    private struct Layers {
        let dog: NSImage
        let shadow: NSImage?
    }

    private static var layerCache: [String: Layers] = [:]

    /// Every frame carries its ground shadow in the art, the only
    /// semi-transparent pixels in it. A dog that hops, bounces or breathes
    /// moves without it, or the shadow rides up stuck to its paws, so the
    /// shadow is lifted out onto a layer of its own that stays put.
    private static func layers(of base: NSImage, named name: String) -> Layers {
        if let cached = layerCache[name] { return cached }
        var proposed = NSRect(origin: .zero, size: base.size)
        guard
            let source = base.cgImage(forProposedRect: &proposed, context: nil, hints: nil),
            let dog = CGContext(
                data: nil, width: source.width, height: source.height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ),
            let shadow = CGContext(
                data: nil, width: source.width, height: source.height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return Layers(dog: base, shadow: nil) }

        let whole = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        dog.draw(source, in: whole)
        shadow.draw(source, in: whole)
        guard let dogPixels = dog.data?.assumingMemoryBound(to: UInt8.self),
              let shadowPixels = shadow.data?.assumingMemoryBound(to: UInt8.self)
        else { return Layers(dog: base, shadow: nil) }
        for row in 0..<source.height {
            for column in 0..<source.width {
                let alpha = row * dog.bytesPerRow + column * 4 + 3
                let opaque = dogPixels[alpha] == 255
                // Premultiplied, so clearing a pixel is zeroing all four bytes.
                for byte in (alpha - 3)...alpha {
                    if opaque { shadowPixels[byte] = 0 } else { dogPixels[byte] = 0 }
                }
            }
        }
        guard let dogImage = dog.makeImage(), let shadowImage = shadow.makeImage() else {
            return Layers(dog: base, shadow: nil)
        }
        let layers = Layers(
            dog: NSImage(cgImage: dogImage, size: base.size),
            shadow: NSImage(cgImage: shadowImage, size: base.size)
        )
        layerCache[name] = layers
        return layers
    }

    /// Facing is baked into the frame, so callers must not flip it again.
    private static func rendered(_ layers: Layers, facingRight: Bool, offset: CGFloat) -> NSImage {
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
            // The shadow stays on the ground. Flipped context: a positive
            // offset settles the dog downward, a negative one lifts it.
            layers.shadow?.draw(in: bounds)
            layers.dog.draw(in: bounds.offsetBy(dx: 0, dy: offset))
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
    }
}
