import CoreGraphics

/// Where the roaming Pet is and which way it is headed.
///
/// The wander is a heading that drifts a little each tick and reflects off the
/// edges of its bounds — enough to cover the whole screen rather than pace one
/// horizontal line, while still curving like an animal rather than jittering.
///
/// Pure geometry, with no AppKit in it, so the wander is testable without a
/// window and without waiting on a clock.
struct RoamingWalk: Equatable, Sendable {
    /// Points moved per engine tick: a stroll at the engine's 8 fps.
    static let speed: CGFloat = 3

    /// The most the heading may drift in a single tick, in radians. Small
    /// enough that the path curves instead of twitching.
    static let maxDrift: CGFloat = 0.09

    /// Height above the ground on each tick of the step cycle. Travel with no
    /// bounce in it reads as gliding rather than walking.
    static let hopOffsets: [CGFloat] = [0, 3, 5, 3]

    /// How far a Nudge sends the Pet. Far enough to clear whatever it was
    /// sitting on top of, short enough to stay on the same screen.
    static let nudgeDistance: CGFloat = 240

    var position: CGPoint
    /// Heading in radians, counter-clockwise from due east.
    var angle: CGFloat

    /// The sprite faces its direction of travel.
    var facingRight: Bool { cos(angle) >= 0 }

    /// Vertical offset of the Pet's step, on top of `position`.
    func hop(atStep step: Int) -> CGFloat {
        Self.hopOffsets[abs(step) % Self.hopOffsets.count]
    }

    /// Call when the user drops the Pet somewhere: it carries on from there.
    mutating func drop(at point: CGPoint) {
        position = point
    }

    /// Pulls the Pet back inside `bounds`. Growing the Pet shrinks the region
    /// its origin may occupy, so a Pet near an edge can find itself outside
    /// bounds it was comfortably within a moment earlier.
    mutating func clamp(into bounds: CGRect) {
        guard bounds.width >= 0, bounds.height >= 0 else { return }
        position = CGPoint(
            x: min(max(position.x, bounds.minX), bounds.maxX),
            y: min(max(position.y, bounds.minY), bounds.maxY)
        )
    }

    /// Sends the Pet bounding away from `pointer` — the hand that shooed it —
    /// and leaves it headed that way, so it carries on outward instead of
    /// wandering straight back.
    ///
    /// `size` is the Pet's side length: the flight is measured from where the
    /// Pet looks like it is rather than from its window origin, so a poke at
    /// its head and one at its feet send it opposite ways.
    mutating func nudge(awayFrom pointer: CGPoint, size: CGFloat, in bounds: CGRect) {
        let dx = position.x + size / 2 - pointer.x
        let dy = position.y + size / 2 - pointer.y
        // A poke at the exact centre gives no direction to flee in, so the Pet
        // keeps the heading it had rather than snapping due east.
        if dx != 0 || dy != 0 {
            angle = atan2(dy, dx)
        }

        position = CGPoint(
            x: min(max(position.x + cos(angle) * Self.nudgeDistance, bounds.minX), bounds.maxX),
            y: min(max(position.y + sin(angle) * Self.nudgeDistance, bounds.minY), bounds.maxY)
        )
    }

    /// Advances one tick inside `bounds`, drifting the heading by `drift` and
    /// bouncing off the edges.
    ///
    /// `bounds` is the region the Pet's *origin* may occupy — the screen inset
    /// by the Pet's own size — so the Pet never walks off an edge.
    mutating func step(in bounds: CGRect, drift: CGFloat) {
        guard bounds.width >= 0, bounds.height >= 0 else { return }
        angle += drift

        var next = CGPoint(
            x: position.x + cos(angle) * Self.speed,
            y: position.y + sin(angle) * Self.speed
        )

        // A vertical edge mirrors the heading across the vertical axis; a
        // horizontal edge mirrors it across the horizontal one.
        if next.x < bounds.minX || next.x > bounds.maxX {
            angle = .pi - angle
            next.x = min(max(next.x, bounds.minX), bounds.maxX)
        }
        if next.y < bounds.minY || next.y > bounds.maxY {
            angle = -angle
            next.y = min(max(next.y, bounds.minY), bounds.maxY)
        }

        position = next
    }
}

extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(other.x - x, other.y - y)
    }
}
