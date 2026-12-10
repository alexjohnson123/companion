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

    var body: some View {
        ZStack(alignment: .topTrailing) {
            PetPortrait(
                companion: companion,
                behavior: engine.behavior,
                frameIndex: engine.frameIndex,
                facingRight: pose.facingRight,
                side: state.petSide,
                lift: pose.lift
            )
            if let badge = engine.behavior.badge {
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

/// Which way one roaming Pet faces, observed by its view.
@MainActor
@Observable
final class RoamingPose {
    var facingRight = true
    /// The bounce of its step, in canvas points: drawn inside the panel
    /// rather than by moving it, so a dog at the top of the screen never
    /// bounces into the menu bar.
    var lift: CGFloat = 0
}
