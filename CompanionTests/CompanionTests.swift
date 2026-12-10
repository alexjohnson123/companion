import AppKit
import Testing
@testable import Companion

@MainActor
@Suite(.serialized)
struct CompanionTests {
    @Test func aCompanionUsesItsOwnArtBeforeBorrowing() {
        // Rogue ships his own play and plead frames, so neither may fall back.
        #expect(Companion.rogue.artBehavior(for: .play) == .play)
        #expect(Companion.rogue.artBehavior(for: .plead) == .plead)
        // Rogue has zoomies art of his own; the others run on their walk.
        #expect(Companion.rogue.artBehavior(for: .zoomies) == .zoomies)
        #expect(Companion.zara.artBehavior(for: .zoomies) == .wander)
    }

    @Test func everyBehaviorResolvesToArtThatExists() {
        // Guards the mapping rather than the pixels: a Behavior that resolved
        // to zero frames would ask for `<companion>--1.png` and draw nothing.
        for companion in Companion.allCases {
            for behavior in Behavior.allCases {
                #expect(companion.frameCount(for: behavior) > 0,
                        "\(companion)/\(behavior) resolves to no frames")
            }
        }
    }

    @Test func everySpriteCompanionShipsEveryFrameItPromises() {
        // A missing PNG would leave the Pet invisible in its Habitat, so the
        // declared frame counts and the bundled art must agree.
        let bundle = Bundle(for: BehaviorEngine.self)
        for companion in Companion.allCases {
            for behavior in Behavior.allCases {
                #expect(companion.frameCount(for: behavior) > 0)
                for index in 0..<companion.frameCount(for: behavior) {
                    let name = companion.resourceName(for: behavior, index: index)
                    #expect(bundle.image(forResource: name) != nil, "missing \(name).png")
                }
            }
        }
    }

    @Test func zaraShipsItsOwnBundledFrames() throws {
        // Zoomies art is Rogue's alone so far; the others borrow their walk.
        for behavior in Behavior.allCases where behavior != .zoomies {
            let own = Companion.zara.frameCount(for: behavior)
            #expect(own == Companion.rogue.frameCount(for: behavior), "\(behavior) should mirror the sheet Rogue uses")
            for index in 0..<own {
                _ = try #require(
                    frame(.zara, behavior, frameIndex: index * Companion.ticksPerFrame(for: behavior)),
                    "zara \(behavior) frame \(index) is missing from the bundle"
                )
            }
        }
    }

    @Test func beanShipsItsOwnBundledFrames() throws {
        // Zoomies art is Rogue's alone so far; the others borrow their walk.
        for behavior in Behavior.allCases where behavior != .zoomies {
            let own = Companion.bean.frameCount(for: behavior)
            let expected = behavior == .sleep ? 4 : Companion.rogue.frameCount(for: behavior)   // Bean animates her sleep
            #expect(own == expected, "\(behavior) frame count")
            for index in 0..<own {
                _ = try #require(
                    frame(.bean, behavior, frameIndex: index * Companion.ticksPerFrame(for: behavior)),
                    "bean \(behavior) frame \(index) is missing from the bundle"
                )
            }
        }
    }

    @Test func yetiShipsItsOwnBundledFrames() throws {
        // Zoomies art is Rogue's alone so far; the others borrow their walk.
        for behavior in Behavior.allCases where behavior != .zoomies {
            let own = Companion.yeti.frameCount(for: behavior)
            let expected = behavior == .sleep ? 4 : Companion.rogue.frameCount(for: behavior)   // Yeti animates her sleep
            #expect(own == expected, "\(behavior) frame count")
            for index in 0..<own {
                _ = try #require(
                    frame(.yeti, behavior, frameIndex: index * Companion.ticksPerFrame(for: behavior)),
                    "yeti \(behavior) frame \(index) is missing from the bundle"
                )
            }
        }
    }

    @Test func spriteFramesAdvanceThenLoopWithinABehavior() throws {
        let frames = Companion.rogue.frameCount(for: .wander)
        let ticks = Companion.ticksPerFrame(for: .wander)

        let first = try #require(frame(.rogue, .wander, frameIndex: 0))
        let second = try #require(frame(.rogue, .wander, frameIndex: ticks))
        let wrapped = try #require(frame(.rogue, .wander, frameIndex: ticks * frames))

        #expect(pixels(of: first) != pixels(of: second))
        #expect(pixels(of: first) == pixels(of: wrapped))
    }

    @Test func everyBehaviorAnimatesForEveryCompanion() throws {
        // Guards the whole path, not just the pose maps: a Pet that renders one
        // unchanging image in any state looks like the app has hung.
        for companion in Companion.allCases {
            for behavior in Behavior.allCases {
                let rendered = try (0..<24).map { tick in
                    try #require(
                        PetRenderer.frame(
                            companion: companion,
                            behavior: behavior,
                            frameIndex: tick,
                            facingRight: true
                        ),
                        "\(companion)/\(behavior) produced no frame"
                    )
                }
                let distinct = Set(rendered.compactMap { pixels(of: $0) })
                #expect(distinct.count > 1, "\(companion) is frozen while \(behavior)")
            }
        }
    }

    @Test func singleFrameBehaviorsStillBreathe() throws {
        // Rogue's sleep ships one frame, so without a synthesized breath the
        // Pet would sit perfectly still while asleep.
        #expect(Companion.rogue.frameCount(for: .sleep) == 1)
        let ticks = Companion.ticksPerFrame(for: .sleep)

        let rest = try #require(frame(.rogue, .sleep, frameIndex: 0))
        let mid = try #require(frame(.rogue, .sleep, frameIndex: ticks * 2))
        let back = try #require(frame(.rogue, .sleep, frameIndex: ticks * SpriteLibrary.breathOffsets.count))

        #expect(pixels(of: rest) != pixels(of: mid), "sleep never moves")
        #expect(pixels(of: rest) == pixels(of: back), "the breath must loop")
    }

    @Test func multiFrameBehaviorsAreNotAlsoBreathing() throws {
        // Art that animates on its own must not be nudged around as well.
        let ticks = Companion.ticksPerFrame(for: .wander)
        let frames = Companion.rogue.frameCount(for: .wander)
        let first = try #require(frame(.rogue, .wander, frameIndex: 0))
        let looped = try #require(frame(.rogue, .wander, frameIndex: ticks * frames))
        #expect(pixels(of: first) == pixels(of: looped))
    }

    @Test func aFrameIsHeldForItsBehaviorsTickCount() throws {
        let ticks = Companion.ticksPerFrame(for: .sit)
        let start = try #require(frame(.rogue, .sit, frameIndex: 0))
        let held = try #require(frame(.rogue, .sit, frameIndex: ticks - 1))
        #expect(pixels(of: start) == pixels(of: held))
    }

    @Test func facingLeftMirrorsTheFrame() throws {
        let right = try #require(frame(.rogue, .sit, frameIndex: 0, facingRight: true))
        let left = try #require(frame(.rogue, .sit, frameIndex: 0, facingRight: false))
        #expect(pixels(of: right) != pixels(of: left))
    }

    @Test func everyCompanionRendersAtTheSameCanvasSize() throws {
        for companion in Companion.allCases {
            let image = try #require(
                PetRenderer.frame(
                    companion: companion,
                    behavior: .sit,
                    frameIndex: 0,
                    facingRight: true
                ),
                "\(companion) produced no frame"
            )
            #expect(image.size.width == SpriteLibrary.canvasSize)
            #expect(image.size.height == SpriteLibrary.canvasSize)
        }
    }

    @Test func eachCompanionDrawsSomethingOfItsOwn() throws {
        // Two Companions that rendered identically would mean one is drawing
        // the other's art — the failure a shared renderer invites.
        let rendered = try Companion.allCases.map { companion in
            try #require(
                PetRenderer.frame(
                    companion: companion,
                    behavior: .sit,
                    frameIndex: 0,
                    facingRight: true
                ),
                "\(companion) produced no frame"
            )
        }
        let distinct = Set(rendered.compactMap { pixels(of: $0) })
        #expect(distinct.count == Companion.allCases.count)
    }

    @Test func theStoredCompanionSurvivesARoundTrip() throws {
        let suite = "CompanionTests.companion"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)

        #expect(Companion.load(from: defaults) == .rogue, "an unset preference keeps the dog the app is named for")
        Companion.zara.save(to: defaults)
        #expect(Companion.load(from: defaults) == .zara)

        // A Companion that has since been retired falls back rather than
        // leaving the Pet with no art.
        defaults.set("retired-pet", forKey: "companion")
        #expect(Companion.load(from: defaults) == .rogue)
        defaults.set("classic", forKey: "companion")
        #expect(Companion.load(from: defaults) == .rogue, "the retired hand-built Pet falls back too")
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: - Helpers

    @Test func aHopIsThePlayWithABounce() throws {
        for companion in Companion.allCases {
            #expect(companion.artBehavior(for: .hop) == .play, "\(companion) hops on its own art")
            // Same pose (tick 4 is the same play frame either way), different
            // height: the hop is at the top of its arc there.
            let played = try #require(frame(companion, .play, frameIndex: 4))
            let hopped = try #require(frame(companion, .hop, frameIndex: 4))
            #expect(pixels(of: played) != pixels(of: hopped), "\(companion) didn't leave the ground")
            // On the ground at the start of the arc, it is exactly the play.
            let landed = try #require(frame(companion, .hop, frameIndex: 0))
            let standing = try #require(frame(companion, .play, frameIndex: 0))
            #expect(pixels(of: landed) == pixels(of: standing))
        }
    }

    @Test func noCompanionHopsOutOfItsFrame() throws {
        // The hop lifts the art inside its canvas; a head drawn near the top
        // would be cut off at the top of the arc.
        let lift = try #require(SpriteLibrary.hopOffsets.min()).magnitude
        let bundle = Bundle(for: BehaviorEngine.self)
        for companion in Companion.allCases {
            for index in 0..<companion.frameCount(for: .play) {
                let name = companion.resourceName(for: .play, index: index)
                let image = try #require(bundle.image(forResource: name))
                let cgImage = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
                let bitmap = NSBitmapImageRep(cgImage: cgImage)
                let rows = Int((lift / SpriteLibrary.canvasSize * CGFloat(bitmap.pixelsHigh)).rounded(.up))
                for y in 0..<rows {
                    for x in 0..<bitmap.pixelsWide {
                        let alpha = bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0
                        #expect(alpha == 0, "\(name) has art in its top \(rows) rows, which a hop would clip")
                        if alpha != 0 { break }
                    }
                }
            }
        }
    }

    private func frame(
        _ companion: Companion,
        _ behavior: Behavior,
        frameIndex: Int,
        facingRight: Bool = true
    ) -> NSImage? {
        SpriteLibrary.frame(
            companion: companion,
            behavior: behavior,
            frameIndex: frameIndex,
            facingRight: facingRight
        )
    }

    /// Rasterizes so two renders can be compared by what they actually draw.
    private func pixels(of image: NSImage) -> Data? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
    }

    @Test func zoomiesOnBorrowedWalkArtStrideEveryTick() throws {
        // Without frames of its own, a zooming dog swaps between its walk's two
        // full strides on every tick, twice the walk's cadence.
        for companion in Companion.allCases where companion.artBehavior(for: .zoomies) == .wander {
            func image(_ behavior: Behavior, _ index: Int) throws -> Data? {
                try #require(SpriteLibrary.frame(companion: companion, behavior: behavior, frameIndex: index, facingRight: true)).tiffRepresentation
            }
            let strideA = try image(.wander, 0), strideB = try image(.wander, 2)
            #expect(strideA != strideB)
            for tick in 0..<6 {
                #expect(try image(.zoomies, tick) == (tick.isMultiple(of: 2) ? strideA : strideB), "\(companion) tick \(tick)")
            }
        }
    }

    /// The lowest row holding a semi-transparent pixel (the shadow) and the
    /// lowest holding an opaque one (the dog), top-down, in a rendered frame.
    private func lowestRows(_ image: NSImage) throws -> (shadow: Int, dog: Int) {
        let tiff = try #require(image.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        var shadow = -1, dog = -1
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                let alpha = try #require(rep.colorAt(x: x, y: y)).alphaComponent
                if alpha > 0.99 { dog = y } else if alpha > 0.01 { shadow = y }
            }
        }
        return (shadow, dog)
    }

    @Test func aLiftedDogLeavesItsShadowOnTheGround() throws {
        var shadowed = 0
        for companion in Companion.allCases {
            let grounded = try #require(SpriteLibrary.frame(companion: companion, behavior: .wander, frameIndex: 0, facingRight: false))
            let lifted = try #require(SpriteLibrary.frame(companion: companion, behavior: .wander, frameIndex: 0, facingRight: false, lift: 40))
            let down = try lowestRows(grounded), up = try lowestRows(lifted)
            // Rogue's art ships without the source sheet's shadow.
            guard down.shadow >= 0 else { continue }
            shadowed += 1
            #expect(up.shadow == down.shadow, "\(companion)'s shadow rose with it")
            #expect(up.dog < down.dog, "\(companion) didn't lift")
        }
        #expect(shadowed >= 3, "the drawn dogs lost their shadows")
    }
}
