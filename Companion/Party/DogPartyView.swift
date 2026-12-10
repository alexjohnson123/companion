import SwiftUI

/// Every Companion out in a sunny field at once, each with a button that
/// steps it through its animations. Opened from the status item's
/// "Dog party!".
struct DogPartyView: View {
    @State private var model = DogPartyModel()

    static let contentSize = CGSize(width: 980, height: 640)

    var body: some View {
        VStack(spacing: 14) {
            field
            buttons
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 440)
    }

    private var field: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                context.scaleBy(x: size.width / PartyScene.size.width, y: size.height / PartyScene.size.height)
                PartyScene.draw(in: &context, time: time)
                PartyScene.drawButterflies(in: &context, time: time)
                for (index, guest) in model.guests.enumerated() {
                    PartyGuestDrawing.draw(guest, motion: model.motions[index], at: index, time: time, in: &context)
                }
            }
            .onChange(of: timeline.date) { previous, now in
                // Capped so a window that was hidden doesn't send everyone
                // flying across their patch in one frame.
                model.update(by: min(now.timeIntervalSince(previous), 0.1))
            }
        }
        .aspectRatio(PartyScene.size.width / PartyScene.size.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel("The Companions playing in a grass field")
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            ForEach(model.guests) { guest in
                Button {
                    model.advance(guest.companion)
                } label: {
                    HStack(spacing: 6) {
                        Text(guest.companion.displayName).bold()
                        Text(DogPartyModel.label(for: guest.behavior))
                            .foregroundStyle(.secondary)
                    }
                    .frame(minWidth: 130)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityLabel("\(guest.companion.displayName): \(DogPartyModel.label(for: guest.behavior)). Switch animation")
            }
        }
    }
}

/// Draws one dog into the party scene: a shadow, the sprite frame for what
/// it's doing, its name, and z's while it sleeps.
@MainActor
enum PartyGuestDrawing {
    /// The dogs draw at 192 scene points, four patches 200 apart.
    static let side: CGFloat = 192
    static let firstPatch: CGFloat = 84
    static let patchSpacing: CGFloat = 200

    static func draw(_ guest: PartyGuest, motion: PartyMotion, at index: Int, time: TimeInterval, in context: inout GraphicsContext) {
        let left = firstPatch + CGFloat(index) * patchSpacing + motion.offset
        let centre = left + side / 2
        let ground = PartyScene.ground
        let image = SpriteLibrary.frame(
            companion: guest.companion,
            behavior: guest.behavior,
            // The engine's 8 fps tick, staggered so the dogs aren't in step.
            frameIndex: Int(time * BehaviorEngine.ticksPerSecond) + index * 3,
            facingRight: facingRight(guest, motion: motion, at: index, time: time)
        )
        context.fill(
            Path(CGRect(x: centre - 52, y: ground + 22, width: 104, height: 10)),
            with: .color(.black.opacity(0.22))
        )
        if let image {
            context.draw(
                Image(nsImage: image).interpolation(.none),
                in: CGRect(x: left, y: ground - side + 36, width: side, height: side)
            )
        }
        context.draw(
            Text(guest.companion.displayName)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundStyle(.white),
            at: CGPoint(x: centre, y: ground + 70)
        )
        if let badge = guest.behavior.badge {
            let drift = (time * 0.5).truncatingRemainder(dividingBy: 1)
            context.opacity = 1 - drift
            context.draw(
                Text(badge).font(.system(size: 22, weight: .bold, design: .monospaced)).foregroundStyle(.white),
                at: CGPoint(x: centre + 40 + 20 * drift, y: ground - side + 60 - 40 * drift)
            )
            context.opacity = 1
        }
    }

    /// Walking dogs face where they're going, a playing dog turns to and fro
    /// like the Pet does, and the rest face the middle of the field.
    static func facingRight(_ guest: PartyGuest, motion: PartyMotion, at index: Int, time: TimeInterval) -> Bool {
        if DogPartyModel.walks(guest.behavior) { return motion.heading > 0 }
        if guest.behavior == .play || guest.behavior == .hop { return Int(time / 0.75).isMultiple(of: 2) }
        return index < Companion.allCases.count / 2
    }
}
