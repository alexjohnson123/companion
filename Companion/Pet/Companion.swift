import Foundation

/// A Pet the user can choose to keep. Every one is a bundled sprite sheet and
/// renders its art as drawn.
enum Companion: String, CaseIterable, Codable, Sendable {
    /// Rogue is a dog — a real one, and the one this project is named after.
    /// His frames are a recolour of an open-source staffy sprite sheet with his
    /// own markings painted on; `Scripts/dog-art/` regenerates them.
    case rogue
    /// Zara, a long-haired chocolate dachshund. Drawn from scratch at 32px
    /// from a small CC0 dachshund's proportions; `Scripts/dog-art/zara.py`
    /// regenerates the frames.
    case zara
    /// Bean, a fawn short-coated mutt with a black muzzle and mismatched rose
    /// ears. Drawn from scratch at 32px like Zara; `Scripts/dog-art/bean.py`
    /// regenerates the frames.
    case bean
    /// Yeti, a blue heeler: blue-grey speckled coat, black saddle and ears, white-tipped
    /// brush tail. Drawn from scratch at 32px; `Scripts/dog-art/yeti.py` regenerates the frames.
    case yeti

    var displayName: String {
        switch self {
        case .rogue: "Rogue"
        case .zara: "Zara"
        case .bean: "Bean"
        case .yeti: "Yeti"
        }
    }

    /// Frames this Companion ships art for, before any borrowing. Read from
    /// the manifest the art pipeline writes, so nothing here is per-dog.
    ///
    /// What the standard set looks like: four walk frames, two each to sit
    /// and plead, and three for the play bow. Sleep is one frame, which
    /// `SpriteLibrary` breathes, or four of its own. Zoomies art is
    /// optional (a dog without it gallops on its walk), and the hop never
    /// has any: it is the play, bounced.
    private func ownFrameCount(for behavior: Behavior) -> Int {
        SpriteManifest.bundled.frames(for: self, behavior).count
    }

    /// Frames actually available, after a Behavior with no art of its own
    /// borrows another's.
    func frameCount(for behavior: Behavior) -> Int {
        ownFrameCount(for: artBehavior(for: behavior))
    }

    /// Engine ticks each frame is held for by a sprite-sheet Companion.
    /// Walking reads better fast, a resting Pet slow, and a play somewhere
    /// between the two.
    static func ticksPerFrame(for behavior: Behavior) -> Int {
        switch behavior {
        // The settle is the walk, turned on the spot; the stretch holds its
        // poses by a table of its own in `SpriteLibrary`.
        case .wander, .zoomies, .settle, .stretch: 1
        case .play, .hop: 2
        case .sit, .sleep, .plead: 3
        }
    }

    /// Which Behavior's art a Behavior actually draws from. A Companion that
    /// ships its own frames uses them; one that doesn't borrows. Today only
    /// zoomies (all but Rogue, from the walk) and the hop (everyone, from the
    /// play) borrow. The play and plea fallbacks are for a new Companion that
    /// arrives without that art: the play borrows the walk, which the engine
    /// turns on the beat; the plea borrows the sit, since a sleeping frame
    /// would leave the Pet lying flat while it asks.
    func artBehavior(for behavior: Behavior) -> Behavior {
        guard ownFrameCount(for: behavior) == 0 else { return behavior }
        switch behavior {
        case .play, .zoomies, .settle: return .wander
        case .hop, .stretch: return artBehavior(for: .play)
        case .plead: return .sit
        default: return behavior
        }
    }

    /// Bundled as `<companion>-<behavior>-<index>.png`, so a new sprite-sheet
    /// Companion needs only matching art and a case here.
    func resourceName(for behavior: Behavior, index: Int) -> String {
        let source = artBehavior(for: behavior)
        let frames = max(frameCount(for: source), 1)
        return "\(rawValue)-\(source.rawValue)-\(index % frames)"
    }

    /// What this Companion dreams of, in the order the dreams come round.
    /// Each dog leads with something of its own; the ball, the bone and your
    /// pointer are everyone's.
    var dreams: [PropSprite] {
        switch self {
        case .rogue: [.stick, .ball, .pointer, .bone]
        case .zara: [.sausage, .pointer, .bone, .ball]
        case .bean: [.mail, .bone, .pointer, .ball]
        case .yeti: [.sheep, .ball, .pointer, .bone]
        }
    }

    /// Where things attach to the frame `behavior` shows on tick
    /// `frameIndex`, facing right as drawn. Nil only if the art is missing.
    func anchors(for behavior: Behavior, frameIndex: Int) -> FrameAnchors? {
        let pose = SpriteLibrary.pose(companion: self, behavior: behavior, frameIndex: frameIndex)
        let frames = SpriteManifest.bundled.frames(for: self, pose.art)
        return frames.indices.contains(pose.index) ? frames[pose.index] : nil
    }

    // MARK: - Persistence

    private static let defaultsKey = "companion"

    /// A Companion that has since been retired — the WordPress and Classic
    /// Wapuus, which this app no longer ships — falls back to the default rather than
    /// leaving the Pet with no art at all.
    static func load(from defaults: UserDefaults = .standard) -> Companion {
        defaults.string(forKey: defaultsKey).flatMap(Companion.init(rawValue:)) ?? .rogue
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}
