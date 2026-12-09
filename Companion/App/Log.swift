import Foundation
import os

/// The app's loggers, one per area so Console can be filtered.
///
/// Everything the Pet does is best-effort — a missing sprite, an unreadable
/// session file, a Dock whose geometry we can't see — and none of it should
/// interrupt the user. That silence is what makes a broken integration hard to
/// spot, so the failure paths say so here instead of returning nil quietly.
enum Log {
    /// Taken from the bundle so the subsystem follows the app rather than
    /// being a second copy of its identifier that can quietly fall out of step.
    /// The fallback only applies outside an app bundle, which in practice means
    /// the test runner.
    private static let subsystem = Bundle.main.bundleIdentifier ?? "Companion"

    /// Drawing the Pet: sprite lookup, composition, Habitat rendering.
    static let pet = Logger(subsystem: subsystem, category: "pet")

    /// Reading Agent Sessions out of the hook spool.
    static let agents = Logger(subsystem: subsystem, category: "agents")

    /// Placing Bubbles, which depends on Accessibility.
    static let bubble = Logger(subsystem: subsystem, category: "bubble")
}
