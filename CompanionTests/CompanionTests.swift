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

    // MARK: - The standard every Companion meets
    //
    // These run over every case, so a new dog is checked by adding it to the
    // enum. They mirror the contract `Scripts/dog-art/kit.py` enforces on
    // export, from the app's side of the bundle.

    @Test func everyCompanionShipsTheStandardSetOfFrames() {
        let manifest = SpriteManifest.bundled
        for companion in Companion.allCases {
            #expect(manifest.frames(for: companion, .wander).count == 4, "\(companion) walk")
            #expect(manifest.frames(for: companion, .sit).count == 2, "\(companion) sit")
            #expect(manifest.frames(for: companion, .play).count == 3, "\(companion) play")
            #expect(manifest.frames(for: companion, .plead).count == 2, "\(companion) plead")
            // One frame, which the library breathes, or four of its own.
            #expect([1, 4].contains(manifest.frames(for: companion, .sleep).count), "\(companion) sleep")
            // Optional: a dog without its own gallops on its walk.
            #expect([0, 3].contains(manifest.frames(for: companion, .zoomies).count), "\(companion) zoomies")
            #expect(manifest.frames(for: companion, .hop).isEmpty, "the hop is the play, bounced")
        }
    }

    @Test func everyCompanionStandsOnTheSameGround() throws {
        // Props land beside a dog on one floor, and a Pet must not sink or
        // float when it changes Behavior. A run is the exception: it has air
        // under it.
        let manifest = SpriteManifest.bundled
        for companion in Companion.allCases {
            for behavior in Behavior.allCases where behavior != .zoomies {
                let count = manifest.frames(for: companion, behavior).count
                guard count > 0 else { continue }
                var lowest = 0
                for index in 0..<count {
                    let art = try bitmap(named: companion.resourceName(for: behavior, index: index))
                    let scale = art.pixelsHigh / manifest.grid
                    for row in stride(from: manifest.grid - 1, through: 0, by: -1) {
                        let y = row * scale + scale / 2
                        let filled = (0..<manifest.grid).contains { (art.colorAt(x: $0 * scale + scale / 2, y: y)?.alphaComponent ?? 0) > 0.5 }
                        if filled {
                            lowest = max(lowest, row)
                            break
                        }
                    }
                }
                #expect(lowest == manifest.ground, "\(companion) \(behavior) rests on row \(lowest), not the ground")
            }
        }
    }

    @Test func everyAnchorSitsOnTheDog() throws {
        // A stale manifest would hang a ball in mid-air beside the Pet.
        let manifest = SpriteManifest.bundled
        for companion in Companion.allCases {
            for behavior in Behavior.allCases {
                for (index, anchors) in manifest.frames(for: companion, behavior).enumerated() {
                    let art = try bitmap(named: companion.resourceName(for: behavior, index: index))
                    let scale = art.pixelsHigh / manifest.grid
                    for (name, point) in [("nose", anchors.nose), ("crown", anchors.crown)] {
                        let alpha = art.colorAt(x: point.x * scale + scale / 2, y: point.y * scale + scale / 2)?.alphaComponent ?? 0
                        #expect(alpha > 0.5, "\(companion) \(behavior) \(index): the \(name) is off the dog")
                    }
                }
            }
        }
    }

    @Test func everyBehaviorHasSomewhereToHangThings() {
        // Hearts, dreams and a carried ball are placed off the frame that is
        // showing, borrowed art included, on every tick.
        let grid = SpriteManifest.bundled.grid
        for companion in Companion.allCases {
            for behavior in Behavior.allCases {
                for tick in 0..<24 {
                    guard let anchors = companion.anchors(for: behavior, frameIndex: tick) else {
                        Issue.record("\(companion) \(behavior) has no anchors on tick \(tick)")
                        continue
                    }
                    #expect(anchors.nose.x > grid / 2, "\(companion) \(behavior): the nose is at the front")
                    #expect(anchors.crown.x >= grid / 2, "\(companion) \(behavior): so is the head")
                    #expect(anchors.crown.y <= anchors.nose.y, "\(companion) \(behavior): the crown is above the nose")
                }
            }
        }
    }

    @Test func aStretchIsThePlayBowHeld() throws {
        #expect(SpriteLibrary.stretchPoses.count == BehaviorEngine.stretchTicks)
        #expect(SpriteLibrary.stretchPoses.first == 0)
        #expect(SpriteLibrary.stretchPoses.last == 0)
        for companion in Companion.allCases {
            for tick in 0..<BehaviorEngine.stretchTicks {
                let pose = SpriteLibrary.pose(companion: companion, behavior: .stretch, frameIndex: tick)
                #expect(pose.art == .play)
                #expect(pose.index == SpriteLibrary.stretchPoses[tick])
            }
            // Circling is the walk, a frame a tick.
            #expect(SpriteLibrary.pose(companion: companion, behavior: .settle, frameIndex: 3).art == .wander)
            #expect(SpriteLibrary.pose(companion: companion, behavior: .settle, frameIndex: 3).index == 3)
        }
    }

    private func bitmap(named name: String) throws -> NSBitmapImageRep {
        let image = try #require(Bundle(for: BehaviorEngine.self).image(forResource: name), "missing \(name).png")
        let cgImage = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        return NSBitmapImageRep(cgImage: cgImage)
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

    @Test func noDogCastsAShadow() throws {
        // The ground shadows were taken out of the art: a lifted dog carried
        // its shadow up with it. Every pixel is either the dog or empty.
        for companion in Companion.allCases {
            for behavior in Behavior.allCases {
                for pose in 0..<max(companion.frameCount(for: behavior), 1) {
                    let image = try #require(SpriteLibrary.frame(companion: companion, behavior: behavior, frameIndex: pose, facingRight: true))
                    let tiff = try #require(image.tiffRepresentation)
                    let rep = try #require(NSBitmapImageRep(data: tiff))
                    for y in stride(from: 0, to: rep.pixelsHigh, by: 6) {
                        for x in stride(from: 0, to: rep.pixelsWide, by: 6) {
                            let alpha = try #require(rep.colorAt(x: x, y: y)).alphaComponent
                            #expect(alpha < 0.01 || alpha > 0.99, "\(companion) \(behavior) \(pose) has a shadow at \(x),\(y)")
                        }
                    }
                }
            }
        }
    }
}
