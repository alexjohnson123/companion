import Foundation
import Observation

/// One dog at the Dog Party and the animation it is showing: what its button
/// says.
struct PartyGuest: Identifiable, Equatable {
    let companion: Companion
    var behavior: Behavior = .wander

    var id: Companion { companion }
}

/// Where a dog is in its own patch of grass. Kept apart from `PartyGuest` so
/// the buttons, which read only the guests, don't redraw on every frame of
/// movement.
struct PartyMotion: Equatable {
    /// How far it has walked from the middle of its patch, in scene points.
    var offset: CGFloat = 0
    /// Which way it is walking: +1 right, -1 left.
    var heading: CGFloat
    /// Seconds into its current run of zoomies, which sets its pace.
    var zoomiesTime: TimeInterval = 0
}

/// The Dog Party window's state: every Companion out in the field at once,
/// each switched between animations by its own button. Nothing here reads the
/// Agent Sessions — the party is for showing the dogs off, not a readout.
@MainActor
@Observable
final class DogPartyModel {
    /// The order a dog's button steps through, starting where every dog does.
    /// The settle and the stretch are left out: they are the moment between
    /// two of these rather than something a dog is left doing.
    static let cycle: [Behavior] = [.wander, .zoomies, .play, .hop, .sit, .plead, .sleep]

    /// How far a walking dog strays from the middle of its patch, and how
    /// fast, in scene points. Each dog keeps to its own patch so they never
    /// walk through one another.
    static let patchHalfWidth: CGFloat = 60
    static let walkSpeed: CGFloat = 70
    /// Zoomies get more room, and only half the extra speed they have on the
    /// screen: at full pace in a walking patch a dog turned round twice a
    /// second, and the sprint read as a flicker.
    static let zoomiesHalfWidth: CGFloat = 80
    static func partyPace(_ screenPace: CGFloat) -> CGFloat { 1 + (screenPace - 1) / 2 }

    private(set) var guests: [PartyGuest]
    /// Each guest's movement, in the same order as `guests`.
    private(set) var motions: [PartyMotion]

    init() {
        guests = Companion.allCases.map { PartyGuest(companion: $0) }
        motions = Companion.allCases.indices.map { PartyMotion(heading: $0.isMultiple(of: 2) ? 1 : -1) }
    }

    /// Moves a dog on to its next animation, wrapping back to the first.
    func advance(_ companion: Companion) {
        guard let index = guests.firstIndex(where: { $0.companion == companion }) else { return }
        let current = Self.cycle.firstIndex(of: guests[index].behavior) ?? 0
        guests[index].behavior = Self.cycle[(current + 1) % Self.cycle.count]
        motions[index].zoomiesTime = 0
    }

    /// Walks every walking dog on by `seconds`, turning at the edges of its
    /// patch. A dog with the zoomies runs at the same changing pace as one
    /// roaming the screen. A dog doing anything else stays where it stopped.
    func update(by seconds: TimeInterval) {
        for index in guests.indices where Self.walks(guests[index].behavior) {
            var motion = motions[index]
            var pace: CGFloat = 1
            var halfWidth = Self.patchHalfWidth
            if guests[index].behavior == .zoomies {
                pace = Self.partyPace(RoamingWalk.zoomiesPace(atTick: Int(motion.zoomiesTime * BehaviorEngine.ticksPerSecond)))
                halfWidth = Self.zoomiesHalfWidth
                motion.zoomiesTime += seconds
            }
            motion.offset += motion.heading * Self.walkSpeed * pace * CGFloat(seconds)
            if abs(motion.offset) >= halfWidth {
                motion.offset = motion.offset > 0 ? halfWidth : -halfWidth
                motion.heading = -motion.heading
            }
            motions[index] = motion
        }
    }

    static func walks(_ behavior: Behavior) -> Bool {
        behavior == .wander || behavior == .zoomies
    }

    /// What a dog's button says it is doing. Shorter than `displayName`, which
    /// reads as a Status ("Waiting on you") rather than what the dog is up to.
    static func label(for behavior: Behavior) -> String {
        switch behavior {
        case .wander: "Wander"
        case .zoomies: "Zoomies"
        case .play: "Play"
        case .hop: "Hop"
        case .sit: "Sit"
        case .plead: "Plead"
        case .sleep: "Sleep"
        case .settle: "Settle"
        case .stretch: "Stretch"
        }
    }
}
