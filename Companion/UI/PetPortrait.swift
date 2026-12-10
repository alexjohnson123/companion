import SwiftUI

/// One frame of a Pet, drawn at its native chunky resolution.
struct PetPortrait: View {
    let companion: Companion
    let behavior: Behavior
    let frameIndex: Int
    let facingRight: Bool
    let side: CGFloat
    /// How far the dog is off the ground, in canvas points; its shadow stays.
    var lift: CGFloat = 0

    var body: some View {
        Group {
            if let image = PetRenderer.frame(
                companion: companion,
                behavior: behavior,
                frameIndex: frameIndex,
                facingRight: facingRight,
                lift: lift
            ) {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "pawprint.fill")
                    .font(.system(size: side * 0.4))
                    .foregroundStyle(.orange)
            }
        }
        .frame(width: side, height: side)
    }
}
