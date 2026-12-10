import Foundation

/// A Pet the user can choose to keep. Every one is a bundled sprite sheet and
/// renders its art as drawn.
enum Companion: String, CaseIterable, Codable, Sendable {
    /// Rogue is a dog — a real one, and the one this project is named after.
    /// His frames are a recolour of an open-source staffy sprite sheet with his
    /// own markings painted on; `Scripts/rogue-art/` regenerates them.
    case rogue
    /// Zara, a long-haired chocolate dachshund. Drawn from scratch at 32px
    /// from a small CC0 dachshund's proportions; `Scripts/rogue-art/zara.py`
    /// regenerates the frames.
    case zara
    /// Bean, a fawn short-coated mutt with a black muzzle and mismatched rose
    /// ears. Drawn from scratch at 32px like Zara; `Scripts/rogue-art/bean.py`
    /// regenerates the frames.
    case bean
    /// Yeti, a blue heeler: blue-grey speckled coat, black saddle and ears, white-tipped
    /// brush tail. Drawn from scratch at 32px; `Scripts/rogue-art/yeti.py` regenerates the frames.
    case yeti

    var displayName: String {
        switch self {
        case .rogue: "Rogue"
        case .zara: "Zara"
        case .bean: "Bean"
        case .yeti: "Yeti"
        }
    }

    /// Frames this Companion ships art for, before any borrowing.
    private func ownFrameCount(for behavior: Behavior) -> Int {
        switch behavior {
        // Four beats, but frames 0 and 2 draw the same pose: the source
        // sheet separates them only by its ground shadow, which we don't
        // ship. The walk still reads — it passes through that pose twice
        // per cycle — and keeping four holds the artist's rhythm.
        case .wander: return 4
        // Only Rogue has zoomies art of his own so far: his sheet's
        // head-down running row. The others borrow their walk, sped up.
        case .zoomies: return self == .rogue ? 3 : 0
        case .sit: return 2
        case .play: return 3
        // Hop has no art of its own: it is the play, bounced by SpriteLibrary.
        case .hop: return 0
        case .plead: return 2
        // The sheet's two lying poses differ by two pixels, which reads as
        // frozen. One frame instead, so `SpriteLibrary` breathes it — a
        // sink of the whole sprite is far more legible than that.
        //
        // Bean and Yeti are the exception: their sleep is four frames of its own — a
        // breath, an ear flick, a tail thump and floating z's — so the
        // library's one-frame breathing doesn't apply to them.
        case .sleep: return (self == .bean || self == .yeti) ? 4 : 1
        }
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
        case .wander, .zoomies: 1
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
        case .play, .zoomies: return .wander
        case .hop: return .play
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
