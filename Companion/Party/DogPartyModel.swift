import Foundation
import Observation

/// One dog at the Dog Party: the animation it is showing, and where it is in
/// its own patch of grass.
struct PartyGuest: Identifiable, Equatable {
    let companion: Companion
    var behavior: Behavior = .wander
    /// How far it has walked from the middle of its patch, in scene points.
    var offset: CGFloat = 0
    /// Which way it is walking: +1 right, -1 left.
    var heading: CGFloat
    /// Seconds into its current run of zoomies, which sets its pace.
    var zoomiesTime: TimeInterval = 0

    var id: Companion { companion }
}

/// The Dog Party window's state: every Companion out in the field at once,
/// each switched between animations by its own button. Nothing here reads the
/// Agent Sessions — the party is for showing the dogs off, not a readout.
@MainActor
@Observable
final class DogPartyModel {
    /// The order a dog's button steps through, starting where every dog does.
    static let cycle: [Behavior] = [.wander, .zoomies, .play, .hop, .sit, .plead, .sleep]

    /// How far a walking dog strays from the middle of its patch, and how
    /// fast, in scene points. Each dog keeps to its own patch so they never
    /// walk through one another.
    static let patchHalfWidth: CGFloat = 60
    static let walkSpeed: CGFloat = 70

    private(set) var guests: [PartyGuest]

    init() {
        guests = Companion.allCases.enumerated().map { index, companion in
            PartyGuest(companion: companion, heading: index.isMultiple(of: 2) ? 1 : -1)
        }
    }

    /// Moves a dog on to its next animation, wrapping back to the first.
    func advance(_ companion: Companion) {
        guard let index = guests.firstIndex(where: { $0.companion == companion }) else { return }
        let current = Self.cycle.firstIndex(of: guests[index].behavior) ?? 0
        guests[index].behavior = Self.cycle[(current + 1) % Self.cycle.count]
        guests[index].zoomiesTime = 0
    }

    /// Walks every walking dog on by `seconds`, turning at the edges of its
    /// patch. A dog with the zoomies runs at the same changing pace as one
    /// roaming the screen. A dog doing anything else stays where it stopped.
    func update(by seconds: TimeInterval) {
        for index in guests.indices where Self.walks(guests[index].behavior) {
            var guest = guests[index]
            var pace: CGFloat = 1
            if guest.behavior == .zoomies {
                pace = RoamingWalk.zoomiesPace(atTick: Int(guest.zoomiesTime * 8))
                guest.zoomiesTime += seconds
            }
            guest.offset += guest.heading * Self.walkSpeed * pace * CGFloat(seconds)
            if abs(guest.offset) >= Self.patchHalfWidth {
                guest.offset = guest.offset > 0 ? Self.patchHalfWidth : -Self.patchHalfWidth
                guest.heading = -guest.heading
            }
            guests[index] = guest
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
        }
    }
}
