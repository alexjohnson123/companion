import AppKit

/// The ball in a game of fetch. One ball, shared by every roaming Pet: they
/// all run for it, and the first to reach it once it has landed carries it
/// off. The rest see that it is taken and give up.
@MainActor
final class FetchBall {
    enum State: Equatable {
        /// No game on.
        case gone
        /// In the air, on its way to `rest`.
        case flying
        /// Lying on the ground at `rest`, for the taking.
        case resting
        /// In a Pet's mouth.
        case held
    }

    private(set) var state: State = .gone
    /// Where it will land, or where it lies. Pets run here from the moment it
    /// is thrown, as a dog watches where a ball is going.
    private(set) var rest: CGPoint = .zero
    private weak var holder: AnyObject?
    private let window = PropWindow()
    private var expiry: Task<Void, Never>?

    /// How long a ball lies unclaimed, or lies where it was brought back to,
    /// before the game is over.
    static let patience: Duration = .seconds(10)

    /// What clicking the ball where it lies does: throw it again.
    var onClick: (() -> Void)?

    var centre: CGPoint { window.centre }
    var screen: NSScreen? { window.screen }

    /// Throws it from `from` to land at `to`. `unit` is the size of one art
    /// pixel, so the ball matches the Pets it is thrown for.
    func throwBall(from: CGPoint, to: CGPoint, unit: CGFloat) {
        expiry?.cancel()
        holder = nil
        let distance = hypot(to.x - from.x, to.y - from.y)
        let toss = Toss(from: from, to: to, apex: min(max(distance * 0.25, 60), 220), flight: 0.9)
        rest = toss.rest
        state = .flying
        window.onClick = nil
        window.show(PropSprite.ball.image, unit: unit, centre: from)
        window.toss(toss) { [weak self] in
            self?.lie(at: toss.rest)
        }
    }

    /// Takes the ball, if it is there to be taken. Only one Pet gets it.
    func claim(by pet: AnyObject) -> Bool {
        guard state == .resting else { return false }
        expiry?.cancel()
        holder = pet
        state = .held
        window.onClick = nil
        window.raise()
        return true
    }

    func isHeld(by pet: AnyObject) -> Bool {
        state == .held && holder === pet
    }

    /// Moves it with the mouth that holds it.
    func carry(at mouth: CGPoint) {
        guard state == .held else { return }
        window.move(centre: mouth)
    }

    /// Puts it down at `point`, where it can be clicked to throw again.
    func drop(at point: CGPoint) {
        guard state == .held else { return }
        holder = nil
        window.move(centre: point)
        lie(at: point)
    }

    /// Ends the game and takes the ball away.
    func vanish() {
        expiry?.cancel()
        holder = nil
        state = .gone
        window.close()
    }

    private func lie(at point: CGPoint) {
        rest = point
        state = .resting
        window.onClick = { [weak self] in self?.onClick?() }
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            guard !Task.isCancelled else { return }
            self?.vanish()
        }
    }

    /// Somewhere to throw the ball: a fair run from `origin`, in a random
    /// direction that stays inside `bounds`.
    nonisolated static func target(from origin: CGPoint, in bounds: CGRect, distance: ClosedRange<CGFloat> = 260...420) -> CGPoint {
        for _ in 0..<12 {
            let angle = CGFloat.random(in: 0..<(2 * .pi))
            let reach = CGFloat.random(in: distance)
            let point = CGPoint(x: origin.x + cos(angle) * reach, y: origin.y + sin(angle) * reach)
            if bounds.contains(point) { return point }
        }
        // Boxed in on every side tried: throw toward the middle instead.
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let away = hypot(centre.x - origin.x, centre.y - origin.y)
        guard away > 1 else { return centre }
        let reach = min(distance.lowerBound, away)
        return CGPoint(x: origin.x + (centre.x - origin.x) / away * reach, y: origin.y + (centre.y - origin.y) / away * reach)
    }
}
