import CoreGraphics
import Foundation

/// Tells a rub from a pointer that is only passing over the Pet.
///
/// Travel over the Pet adds up and drains away again with time. The bar is
/// set above the longest straight line across the Pet, so crossing it never
/// counts: only going back and forth over it does. Once over the bar, every
/// further stretch of rubbing earns a heart.
///
/// Pure arithmetic on points and times, so it is testable without a window.
struct RubDetector: Equatable, Sendable {
    /// The Pet's side length; every distance here is measured against it.
    var side: CGFloat

    /// Travel that makes a rub, in Pet sides. A diagonal crossing is 1.41.
    static let bar: CGFloat = 1.6
    /// Further travel per heart, in Pet sides.
    static let perHeart: CGFloat = 0.45
    /// How fast unfinished rubbing drains, in Pet sides a second.
    static let drain: CGFloat = 0.9
    /// A pause longer than this starts the stroke over.
    static let pause: TimeInterval = 0.4

    private var last: CGPoint?
    private var lastTime: TimeInterval = 0
    private var travel: CGFloat = 0
    private var owed: CGFloat = 0

    init(side: CGFloat) {
        self.side = side
    }

    /// Takes one pointer position over the Pet, and returns the hearts that
    /// move earned: none until the rubbing has gone on long enough.
    mutating func moved(to point: CGPoint, at time: TimeInterval) -> Int {
        defer {
            last = point
            lastTime = time
        }
        guard let last, time - lastTime <= Self.pause else {
            travel = 0
            owed = 0
            return 0
        }
        let step = hypot(point.x - last.x, point.y - last.y)
        travel = max(0, travel - Self.drain * side * CGFloat(time - lastTime)) + step
        guard travel >= Self.bar * side else { return 0 }
        owed += step
        let hearts = Int(owed / (Self.perHeart * side))
        owed -= CGFloat(hearts) * Self.perHeart * side
        return hearts
    }

    /// The pointer left the Pet: the next visit starts from nothing.
    mutating func left() {
        last = nil
        travel = 0
        owed = 0
    }
}
