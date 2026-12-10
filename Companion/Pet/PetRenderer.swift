import AppKit

/// The one place a Habitat asks for "the Pet's current frame".
///
/// Every Companion renders its bundled art as drawn, at the same canvas size
/// with facing already baked in.
@MainActor
enum PetRenderer {
    static func frame(
        companion: Companion,
        behavior: Behavior,
        frameIndex: Int,
        facingRight: Bool,
        lift: CGFloat = 0
    ) -> NSImage? {
        SpriteLibrary.frame(
            companion: companion,
            behavior: behavior,
            frameIndex: frameIndex,
            facingRight: facingRight,
            lift: lift
        )
    }
}
