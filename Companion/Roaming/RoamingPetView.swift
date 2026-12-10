import SwiftUI

/// Renders the Pet inside the roaming panel. Facing is baked into the composed
/// frame; drawing rules are `PetPortrait`'s, shared with every other surface.
struct RoamingPetView: View {
    let state: AppState
    let companion: Companion
    let pose: RoamingPose

    private var engine: BehaviorEngine { state.engine }

    /// The badge's share of the Pet's height, and how far it sits in from the
    /// trailing edge. Taken from how the badge looked at the size the Pet used
    /// to be fixed at, so the proportions are unchanged and only the scale
    /// moves — a 22pt "z Z" over a Pet shrunk to a quarter would be most of
    /// the animal, and a speck over one grown to 300%.
    private static let badgeHeightRatio: CGFloat = 22 / 140
    private static let badgeInsetRatio: CGFloat = 10 / 140

    /// The Dock tile sizes its badge off the tile the same way; both surfaces
    /// scale the badge with whatever the Pet is drawn at.
    private var badgeSize: CGFloat { state.petSide * Self.badgeHeightRatio }

    /// What this Pet is showing: its own trick if it is in the middle of
    /// one, and otherwise what every Pet is doing.
    private var behavior: Behavior { pose.behavior ?? engine.behavior }
    private var frameIndex: Int { pose.behavior == nil ? engine.frameIndex : pose.frameIndex }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            PetPortrait(
                companion: companion,
                behavior: behavior,
                frameIndex: frameIndex,
                facingRight: pose.facingRight,
                side: state.petSide,
                lift: pose.lift
            )
            // A dream takes the z's place while it lasts.
            if let badge = behavior.badge, engine.dream == nil {
                Text(badge)
                    .font(.system(size: badgeSize, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    // Scaled too, or the shadow reads as a smudge on a small
                    // Pet and vanishes on a large one.
                    .shadow(color: .black.opacity(0.6), radius: badgeSize / 22, x: 1, y: 1)
                    .padding(.trailing, state.petSide * Self.badgeInsetRatio)
                    .transition(.opacity)
            }
        }
        .frame(width: state.petSide, height: state.petSide, alignment: .bottom)
    }
}

/// How one roaming Pet is drawn, where that is its own business rather than
/// the shared engine's. Observed by its view.
@MainActor
@Observable
final class RoamingPose {
    /// Each roaming Pet walks its own path, so it faces its own way.
    var facingRight = true
    /// The bounce of its step, in canvas points: drawn inside the panel
    /// rather than by moving it, so a dog at the top of the screen never
    /// bounces into the menu bar.
    var lift: CGFloat = 0
    /// Set while this Pet is busy with a trick of its own (being petted,
    /// after a ball, eating a treat), which the others are not doing. Nil,
    /// the usual case, shows what the engine says.
    var behavior: Behavior?
    /// The tick of that trick's animation; read only while `behavior` is set.
    var frameIndex = 0
}
