import Foundation

/// An animation state of the active Pet.
enum Behavior: String, CaseIterable, Sendable {
    case wander
    /// A burst of speed: a stretch of the wander, taken about 15% of the time
    /// a working Pet is on the move, that opens with a sprint and then mixes
    /// dashes with lopes. Chosen at random rather than derived, but only ever
    /// in place of a wander, so it still reads "my agents are busy".
    case zoomies
    case sit
    case sleep
    /// A brief celebration when a Bubble arrives. Unlike the others this is not
    /// derived from the Status — it interrupts, then hands the Pet back.
    case play
    /// The play with a bounce in it: the same frames, the Pet hopping on the
    /// spot as it bows. Only ever shown on request — from the Action menu or the
    /// Dog Party — never by the Agent Sessions.
    case hop
    /// "Please look at me": a sleeping Pet opens its eyes and looks up at you
    /// for a few seconds before dozing off again. Also self-managed rather
    /// than derived.
    case plead
    /// Turning a few circles on the spot before lying down. A bridge into
    /// sleep rather than a state of its own: it only shows with the Settle
    /// and stretch Trick on, and lasts a second or two.
    case settle
    /// A stretch on getting up to go to work: the play bow, held. The bridge
    /// out of sleep, shown under the same Trick.
    case stretch

    /// Named by what it shows, for the Action menu.
    var displayName: String {
        switch self {
        case .wander: "Wandering"
        case .zoomies: "Zoomies"
        case .sit: "Waiting on you"
        case .sleep: "Asleep"
        case .play: "Playing"
        case .hop: "Hopping"
        case .plead: "Pleading"
        case .settle: "Settling down"
        case .stretch: "Stretching"
        }
    }

    /// Drawn over the Pet in whichever Habitat is showing it. Sleep leans on
    /// this: a sprite Companion ships one sleeping frame, and the badge is
    /// what distinguishes it from simply standing still.
    var badge: String? {
        self == .sleep ? "z Z" : nil
    }
}
