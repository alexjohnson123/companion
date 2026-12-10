import Foundation

/// An optional bit of fun, switched on or off in Preferences. Each is one of
/// the things a Pet does for its own sake rather than to report on the Agent
/// Sessions, so none of them changes what the Status reads as for long.
enum Trick: String, CaseIterable, Sendable {
    /// Rub the pointer over a roaming Pet and hearts float off its head.
    case pets
    /// Throw a ball from the menu bar for the roaming Pets to race after.
    case fetch
    /// A sleeping Pet's z's give way to a thought bubble now and then.
    case dreams
    /// A few circles before lying down, and a stretch before setting off.
    case settle
    /// A finished task earns a bone, and the menu keeps the day's count.
    case treats

    var title: String {
        switch self {
        case .pets: "Pets"
        case .fetch: "Fetch"
        case .dreams: "Dreams"
        case .settle: "Settle and stretch"
        case .treats: "Treats"
        }
    }

    /// One line for Preferences, saying what it does and where.
    var caption: String {
        switch self {
        case .pets: "Rub the pointer over a roaming dog for hearts."
        case .fetch: "\"Throw a Ball\" in the menu bar menu. Roaming dogs race for it."
        case .dreams: "A sleeping dog dreams in a thought bubble now and then."
        case .settle: "Circles before lying down, and a stretch before setting off."
        case .treats: "A finished task earns a bone. A roaming dog eats it; the menu keeps count."
        }
    }

    // MARK: - Persistence

    private static let defaultsKey = "tricks"

    /// The tricks switched on. Every one starts on, and one added by a later
    /// version is on for someone who has never been asked about it.
    static func load(from defaults: UserDefaults = .standard) -> Set<Trick> {
        guard let off = defaults.stringArray(forKey: defaultsKey) else { return Set(allCases) }
        return Set(allCases).subtracting(off.compactMap(Trick.init(rawValue:)))
    }

    /// Stored as the ones switched off, which is what makes a new trick
    /// default to on.
    static func save(_ tricks: Set<Trick>, to defaults: UserDefaults = .standard) {
        defaults.set(Set(allCases).subtracting(tricks).map(\.rawValue).sorted(), forKey: defaultsKey)
    }
}
