import CoreGraphics
import Testing
@testable import Companion

struct RoamingWalkTests {
    private let bounds = CGRect(x: 0, y: 0, width: 1300, height: 760)

    /// Zero drift keeps the heading fixed, so a run is fully deterministic.
    private func walked(from start: RoamingWalk, ticks: Int) -> [CGPoint] {
        var walk = start
        return (0..<ticks).map { _ in
            walk.step(in: bounds, drift: 0)
            return walk.position
        }
    }

    @Test func aPetGoingSomewhereGoesStraightThereAndStops() {
        var walk = RoamingWalk(position: CGPoint(x: 100, y: 100), angle: 2)
        let target = CGPoint(x: 400, y: 500)
        var ticks = 0
        var last = walk.position.distance(to: target)
        while !walk.head(toward: target, pace: 2, in: bounds) {
            ticks += 1
            let away = walk.position.distance(to: target)
            #expect(abs((last - away) - RoamingWalk.speed * 2) < 0.001, "every stride is a full one, straight at it")
            last = away
            #expect(ticks < 500)
        }
        #expect(walk.position == target)
        #expect(ticks == Int((500 / (RoamingWalk.speed * 2)).rounded(.up)) - 1)
        // Already there: it stays put.
        let still = walk.head(toward: target, pace: 2, in: bounds)
        #expect(still)
        #expect(walk.position == target)
    }

    @Test func aPetHeadingSomewhereFacesIt() {
        var walk = RoamingWalk(position: CGPoint(x: 600, y: 300), angle: 0)
        _ = walk.head(toward: CGPoint(x: 100, y: 320), pace: 1, in: bounds)
        #expect(!walk.facingRight)
        _ = walk.head(toward: CGPoint(x: 900, y: 320), pace: 1, in: bounds)
        #expect(walk.facingRight)
    }

    @Test func aTargetOffTheScreenIsReachedAtItsEdge() {
        // A ball brought back to a pointer up in the menu bar.
        var walk = RoamingWalk(position: CGPoint(x: 600, y: 700), angle: 0)
        let target = CGPoint(x: 620, y: 2000)
        var ticks = 0
        while !walk.head(toward: target, pace: 3, in: bounds), ticks < 500 { ticks += 1 }
        #expect(walk.position == CGPoint(x: 620, y: bounds.maxY))
    }

    @Test func theWalkCoversBothAxes() {
        // The whole point: a Pet that only changed x paced one horizontal line.
        let start = RoamingWalk(position: CGPoint(x: 100, y: 100), angle: .pi / 4)
        let path = walked(from: start, ticks: 40)
        #expect(Set(path.map(\.x)).count > 1)
        #expect(Set(path.map(\.y)).count > 1)
    }

    @Test func theWalkNeverLeavesItsBounds() {
        // Sweep a spread of headings, including ones aimed at a corner.
        for step in 0..<16 {
            let angle = CGFloat(step) * .pi / 8
            var walk = RoamingWalk(position: CGPoint(x: 40, y: 40), angle: angle)
            for _ in 0..<2000 {
                walk.step(in: bounds, drift: 0.03)
                #expect(bounds.minX...bounds.maxX ~= walk.position.x)
                #expect(bounds.minY...bounds.maxY ~= walk.position.y)
            }
        }
    }

    @Test func aVerticalEdgeReversesHorizontalTravelOnly() {
        // Heading due east into the right wall: x must come back, y stay put.
        var walk = RoamingWalk(position: CGPoint(x: bounds.maxX - 1, y: 300), angle: 0)
        walk.step(in: bounds, drift: 0)
        #expect(walk.position.x == bounds.maxX)

        let beforeY = walk.position.y
        walk.step(in: bounds, drift: 0)
        #expect(walk.position.x < bounds.maxX, "the Pet is stuck on the edge")
        #expect(abs(walk.position.y - beforeY) < 0.0001)
    }

    @Test func aHorizontalEdgeReversesVerticalTravelOnly() {
        var walk = RoamingWalk(position: CGPoint(x: 400, y: bounds.maxY - 1), angle: .pi / 2)
        walk.step(in: bounds, drift: 0)
        #expect(walk.position.y == bounds.maxY)

        walk.step(in: bounds, drift: 0)
        #expect(walk.position.y < bounds.maxY, "the Pet is stuck on the ceiling")
    }

    @Test func facingFollowsTheDirectionOfTravel() {
        #expect(RoamingWalk(position: .zero, angle: 0).facingRight)
        #expect(!RoamingWalk(position: .zero, angle: .pi).facingRight)
        #expect(RoamingWalk(position: .zero, angle: -.pi / 4).facingRight)
    }

    // MARK: - Hopping

    @Test func theStepHasABounceInIt() {
        // Travel with no vertical motion reads as gliding.
        let walk = RoamingWalk(position: .zero, angle: 0)
        let cycle = (0..<RoamingWalk.hopOffsets.count).map { walk.hop(atStep: $0) }
        #expect(Set(cycle).count > 1, "the step never leaves the ground")
        #expect(cycle.contains(0), "the step never touches down")
    }

    @Test func theHopLoops() {
        let walk = RoamingWalk(position: .zero, angle: 0)
        let period = RoamingWalk.hopOffsets.count
        for step in 0..<12 {
            #expect(walk.hop(atStep: step) == walk.hop(atStep: step + period))
        }
    }

    // MARK: - Dropping

    @Test func aDroppedPetCarriesOnFromWhereItLands() {
        var walk = RoamingWalk(position: CGPoint(x: 100, y: 100), angle: 0)
        walk.drop(at: CGPoint(x: 640, y: 480))
        #expect(walk.position == CGPoint(x: 640, y: 480))

        walk.step(in: bounds, drift: 0)
        #expect(walk.position.x > 640, "the Pet stopped dead where it was dropped")
        #expect(bounds.minY...bounds.maxY ~= walk.position.y)
    }

    // MARK: - Nudging

    private let petSize = RoamingController.basePetSize

    @Test func aNudgeSendsThePetAwayFromThePointer() {
        let start = CGPoint(x: 600, y: 400)
        var walk = RoamingWalk(position: start, angle: 0)
        // Poked on its left side, level with its middle.
        walk.nudge(awayFrom: CGPoint(x: start.x, y: start.y + petSize / 2), size: petSize, in: bounds)
        #expect(walk.position.x == start.x + RoamingWalk.nudgeDistance)
        #expect(abs(walk.position.y - start.y) < 0.0001)
    }

    @Test func aNudgedPetKeepsGoingRatherThanDoublingBack() {
        // Heading west, poked from the west: it has to turn round to flee.
        var walk = RoamingWalk(position: CGPoint(x: 600, y: 400), angle: .pi)
        walk.nudge(awayFrom: CGPoint(x: 500, y: 400 + petSize / 2), size: petSize, in: bounds)
        #expect(walk.facingRight, "the Pet fled backwards")

        let landed = walk.position
        walk.step(in: bounds, drift: 0)
        #expect(walk.position.x > landed.x, "the Pet turned back towards the pointer")
    }

    @Test func aNudgeNeverPutsThePetOffScreen() {
        // Cornered already, and shooed from the middle of the screen: the only
        // way out is through an edge.
        let corners = [
            CGPoint(x: bounds.minX, y: bounds.minY),
            CGPoint(x: bounds.maxX, y: bounds.minY),
            CGPoint(x: bounds.minX, y: bounds.maxY),
            CGPoint(x: bounds.maxX, y: bounds.maxY)
        ]
        for corner in corners {
            var walk = RoamingWalk(position: corner, angle: 0)
            walk.nudge(awayFrom: CGPoint(x: bounds.midX, y: bounds.midY), size: petSize, in: bounds)
            #expect(bounds.minX...bounds.maxX ~= walk.position.x)
            #expect(bounds.minY...bounds.maxY ~= walk.position.y)
        }
    }

    @Test func aPokeInThePetsCentreKeepsItsHeading() {
        // Nothing to flee from directionally — the Pet leaves on the heading it
        // already had rather than snapping to one.
        let start = CGPoint(x: 600, y: 400)
        var walk = RoamingWalk(position: start, angle: .pi / 2)
        walk.nudge(
            awayFrom: CGPoint(x: start.x + petSize / 2, y: start.y + petSize / 2),
            size: petSize,
            in: bounds
        )
        #expect(walk.angle == .pi / 2)
        #expect(walk.position.y == start.y + RoamingWalk.nudgeDistance, "the Pet went nowhere")
    }

    // MARK: - Sizing

    @Test func aBiggerPetGetsLessRoomToRoam() {
        // Bounds are the screen inset by the Pet, so growing it must shrink
        // them — otherwise a scaled-up Pet walks off the edge.
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let small = RoamingController.bounds(in: screen, petSize: 70)
        let large = RoamingController.bounds(in: screen, petSize: 280)
        #expect(large.width < small.width)
        #expect(large.height < small.height)
    }

    @Test func growingThePetPullsItBackOnScreen() {
        // A Pet parked at the far edge is outside the smaller bounds a larger
        // size leaves it, and has to be brought back rather than left off-screen.
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        var walk = RoamingWalk(position: CGPoint(x: 1370, y: 830), angle: 0)
        let grown = RoamingController.bounds(in: screen, petSize: 280)
        #expect(!(grown.minX...grown.maxX ~= walk.position.x), "the test needs it out of bounds")

        walk.clamp(into: grown)
        #expect(grown.minX...grown.maxX ~= walk.position.x)
        #expect(grown.minY...grown.maxY ~= walk.position.y)
    }

    @Test func clampingLeavesAPetThatIsAlreadyInsideAlone() {
        var walk = RoamingWalk(position: CGPoint(x: 400, y: 300), angle: 0)
        walk.clamp(into: bounds)
        #expect(walk.position == CGPoint(x: 400, y: 300))
    }

    @Test func aScreenSmallerThanThePetIsNotACrash() {
        // `bounds` collapses to zero size rather than going negative.
        let tiny = RoamingController.bounds(in: CGRect(x: 0, y: 0, width: 50, height: 50))
        #expect(tiny.width == 0)
        #expect(tiny.height == 0)

        var walk = RoamingWalk(position: .zero, angle: 0.5)
        walk.step(in: tiny, drift: 0)
        #expect(walk.position.x == 0)
        #expect(walk.position.y == 0)
    }

    // MARK: - Zoomies

    @Test func zoomiesAreAlwaysFasterThanAWander() {
        for tick in 0..<400 {
            #expect(RoamingWalk.zoomiesPace(atTick: tick) > 1)
        }
    }

    @Test func zoomiesOpenWithASprint() {
        let launch = (0..<RoamingWalk.zoomiesLaunchTicks).map(RoamingWalk.zoomiesPace(atTick:))
        let after = (RoamingWalk.zoomiesLaunchTicks..<200).map(RoamingWalk.zoomiesPace(atTick:))
        #expect(launch.allSatisfy { $0 >= 3 })
        #expect(after.reduce(0, +) / CGFloat(after.count) < RoamingWalk.zoomiesLaunchPace)
    }

    @Test func afterTheSprintZoomiesMixDashesAndLopes() {
        let after = (RoamingWalk.zoomiesLaunchTicks..<200).map(RoamingWalk.zoomiesPace(atTick:))
        #expect(after.contains { $0 >= 3 })
        #expect(after.contains { $0 < 2 })
        // A dash starts with a sharp cut, more than once per cycle.
        let cuts = (0..<(RoamingWalk.zoomiesLaunchTicks + RoamingWalk.zoomiesCycleLength))
            .filter(RoamingWalk.zoomiesCutsAt(tick:))
        #expect(cuts.count >= 2)
    }

    @Test func paceScalesTheStep() {
        var slow = RoamingWalk(position: CGPoint(x: 100, y: 100), angle: 0)
        var fast = slow
        slow.step(in: bounds, drift: 0)
        fast.step(in: bounds, drift: 0, pace: 3)
        #expect(fast.position.x - 100 == 3 * (slow.position.x - 100))
    }
}
