import CoreGraphics
import Foundation

/// The path of something thrown: an arc to where it lands, then a couple of
/// smaller bounces on in the same direction until it rests.
///
/// The screen has no floor to fall to, so the "ground" is simply the line the
/// throw travels along and the height is added on top of it, straight up the
/// screen. Pure geometry, sampled by time, so it is testable without a clock.
struct Toss: Equatable, Sendable {
    struct Hop: Equatable, Sendable {
        let from: CGPoint
        let to: CGPoint
        let apex: CGFloat
        let duration: TimeInterval
    }

    let hops: [Hop]

    /// Each bounce after the first landing, as a share of the first throw's
    /// length, height and time.
    static let bounces: [(reach: CGFloat, height: CGFloat, time: Double)] = [(0.16, 0.3, 0.5), (0.06, 0.1, 0.3)]
    /// The longest throw the bounces are measured against. A ball thrown the
    /// width of the screen still only skips a little way on landing.
    static let longestRoll: CGFloat = 240

    /// How far past its first landing a throw of this length comes to rest.
    static func roll(forReach reach: CGFloat) -> CGFloat {
        min(abs(reach), longestRoll) * bounces.reduce(0) { $0 + $1.reach }
    }

    /// A throw from `from` that first lands at `to`, rising `apex` above the
    /// straight line between them on the way, over `flight` seconds.
    init(from: CGPoint, to: CGPoint, apex: CGFloat, flight: TimeInterval) {
        var hops = [Hop(from: from, to: to, apex: apex, duration: flight)]
        // Bounces carry on along the ground, level with the landing, in the
        // direction the throw was travelling.
        let direction: CGFloat = to.x >= from.x ? 1 : -1
        let reach = min(abs(to.x - from.x), Self.longestRoll)
        var at = to
        for bounce in Self.bounces {
            let next = CGPoint(x: at.x + direction * reach * bounce.reach, y: at.y)
            hops.append(Hop(from: at, to: next, apex: apex * bounce.height, duration: flight * bounce.time))
            at = next
        }
        self.hops = hops
    }

    var duration: TimeInterval { hops.reduce(0) { $0 + $1.duration } }

    /// Where it comes to rest.
    var rest: CGPoint { hops.last?.to ?? .zero }

    /// Where it is `time` seconds after the throw. Before the start it is in
    /// the hand; after the end it is at rest.
    func position(at time: TimeInterval) -> CGPoint {
        guard let first = hops.first else { return .zero }
        if time <= 0 { return first.from }
        var t = time
        for hop in hops {
            if t < hop.duration {
                let u = CGFloat(t / hop.duration)
                return CGPoint(
                    x: hop.from.x + (hop.to.x - hop.from.x) * u,
                    y: hop.from.y + (hop.to.y - hop.from.y) * u + hop.apex * 4 * u * (1 - u)
                )
            }
            t -= hop.duration
        }
        return rest
    }
}
