import Foundation

/// A pixel on a frame's art grid, counted from its top-left corner.
struct GridPoint: Equatable, Sendable, Decodable {
    let x: Int
    let y: Int

    init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    /// Written as `[x, y]` in the manifest.
    init(from decoder: any Decoder) throws {
        var pair = try decoder.unkeyedContainer()
        x = try pair.decode(Int.self)
        y = try pair.decode(Int.self)
    }
}

/// Where things attach to one frame of a Pet, facing right as drawn.
struct FrameAnchors: Equatable, Sendable, Decodable {
    /// The front of the muzzle: where a carried ball hangs, and what has to
    /// reach a treat before the Pet can eat it.
    let nose: GridPoint
    /// The top of the head: where hearts and thought bubbles rise from.
    let crown: GridPoint
}

/// What the art pipeline knows about the bundled frames: how many each
/// Companion ships for each Behavior, and each frame's anchors.
///
/// `Scripts/dog-art/export.py` writes it beside the frames, so the app reads
/// how a dog is built rather than being told dog by dog. A new Companion's
/// frame counts and anchors arrive with its art.
struct SpriteManifest: Sendable, Decodable {
    /// The side of the art grid, in pixels.
    let grid: Int
    /// The row every Companion's feet rest on.
    let ground: Int
    private let companions: [String: [String: [FrameAnchors]]]

    /// The frames `companion` ships for `behavior` itself, before any
    /// borrowing. Empty when it has none.
    func frames(for companion: Companion, _ behavior: Behavior) -> [FrameAnchors] {
        companions[companion.rawValue]?[behavior.rawValue] ?? []
    }

    static let bundled: SpriteManifest = {
        guard
            let url = Bundle(for: BehaviorEngine.self).url(forResource: "pets", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let manifest = try? JSONDecoder().decode(SpriteManifest.self, from: data)
        else {
            // Every Pet draws nothing without it, so say why.
            Log.pet.error("the sprite manifest (pets.json) is missing or unreadable")
            return SpriteManifest(grid: 32, ground: 27, companions: [:])
        }
        return manifest
    }()
}
