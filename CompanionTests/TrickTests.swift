import AppKit
import Testing
@testable import Companion

/// The parts of the Tricks that are arithmetic: which are on, the day's
/// treats, what counts as a rub, and the path of a throw.
struct TrickTests {
    private func makeDefaults(_ name: String) throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    // MARK: - Which are on

    @Test func everyTrickStartsOn() throws {
        #expect(Trick.load(from: try makeDefaults("TrickTests.fresh")) == Set(Trick.allCases))
    }

    @Test func switchingTricksOffIsRemembered() throws {
        let defaults = try makeDefaults("TrickTests.saved")
        Trick.save([.pets, .dreams], to: defaults)
        #expect(Trick.load(from: defaults) == [.pets, .dreams])
        Trick.save([], to: defaults)
        #expect(Trick.load(from: defaults).isEmpty)
    }

    @Test func aTrickNobodyHasBeenAskedAboutIsOn() throws {
        // What is stored is the ones switched off, so a Trick added by a
        // later version is on for someone who set their choices before it.
        let defaults = try makeDefaults("TrickTests.newcomer")
        defaults.set(["fetch", "a-trick-from-the-future"], forKey: "tricks")
        #expect(Trick.load(from: defaults) == Set(Trick.allCases).subtracting([.fetch]))
    }

    @Test func everyTrickExplainsItself() {
        for trick in Trick.allCases {
            #expect(!trick.title.isEmpty)
            #expect(!trick.caption.isEmpty)
        }
    }

    // MARK: - Treats

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func day(_ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    @Test func treatsAddUpThroughTheDay() {
        var tally = TreatTally()
        #expect(tally.count(on: day(9), calendar: calendar) == 0)
        tally.earn(on: day(9, hour: 9), calendar: calendar)
        tally.earn(on: day(9, hour: 17), calendar: calendar)
        #expect(tally.count(on: day(9, hour: 23), calendar: calendar) == 2)
    }

    @Test func theCountStartsOverEachDay() {
        var tally = TreatTally()
        tally.earn(on: day(9), calendar: calendar)
        tally.earn(on: day(9), calendar: calendar)
        // Yesterday's treats don't show this morning, even before the first
        // one of today.
        #expect(tally.count(on: day(10), calendar: calendar) == 0)
        tally.earn(on: day(10), calendar: calendar)
        #expect(tally.count(on: day(10), calendar: calendar) == 1)
    }

    @Test func theTallySurvivesARelaunch() throws {
        let defaults = try makeDefaults("TrickTests.tally")
        var tally = TreatTally()
        tally.earn(on: day(9), calendar: calendar)
        tally.save(to: defaults)
        #expect(TreatTally.load(from: defaults) == tally)
        #expect(TreatTally.load(from: defaults).count(on: day(9), calendar: calendar) == 1)
    }

    @MainActor @Test func theMenuCountsTreatsInWords() {
        #expect(StatusItemController.treatsLine(0) == "No treats yet today")
        #expect(StatusItemController.treatsLine(1) == "1 treat today")
        #expect(StatusItemController.treatsLine(7) == "7 treats today")
    }

    @MainActor @Test func theActionMenuLeavesSettlingOut() {
        #expect(!StatusItemController.actionBehaviors.contains(.settle))
        #expect(StatusItemController.actionBehaviors.count == Behavior.allCases.count - 1)
    }

    // MARK: - Pets

    /// Sweeps the pointer left and right across a Pet `side` wide, `passes`
    /// times, and returns the hearts that earned.
    private func rubbing(_ detector: inout RubDetector, side: CGFloat, passes: Int, from start: TimeInterval = 0) -> Int {
        var hearts = 0
        var time = start
        var x: CGFloat = 0
        hearts += detector.moved(to: CGPoint(x: x, y: 0), at: time)
        for pass in 0..<passes {
            let direction: CGFloat = pass.isMultiple(of: 2) ? 1 : -1
            for _ in 0..<8 {
                x += direction * side * 0.7 / 8
                time += 0.02
                hearts += detector.moved(to: CGPoint(x: x, y: 0), at: time)
            }
        }
        return hearts
    }

    @Test func aPointerPassingOverIsNotARub() {
        // Corner to corner is the longest straight line across a Pet.
        var detector = RubDetector(side: 70)
        var hearts = 0
        for step in 0...20 {
            let along = CGFloat(step) / 20 * 70
            hearts += detector.moved(to: CGPoint(x: along, y: along), at: Double(step) * 0.01)
        }
        #expect(hearts == 0)
    }

    @Test func goingBackAndForthIsARub() {
        var detector = RubDetector(side: 70)
        let brief = rubbing(&detector, side: 70, passes: 2)
        #expect(brief == 0, "two passes is still short of a rub")
        var keen = RubDetector(side: 70)
        let long = rubbing(&keen, side: 70, passes: 6)
        #expect(long >= 3)
    }

    @Test func aRubIsMeasuredAgainstThePet() {
        // The same hand movement that pets a small Pet only brushes a big one.
        var small = RubDetector(side: 40)
        var large = RubDetector(side: 200)
        let onSmall = rubbing(&small, side: 70, passes: 4)
        let onLarge = rubbing(&large, side: 70, passes: 4)
        #expect(onSmall > 0)
        #expect(onLarge == 0)
    }

    @Test func aPauseStartsTheStrokeOver() {
        var detector = RubDetector(side: 70)
        _ = rubbing(&detector, side: 70, passes: 2)
        // Long enough for the hand to have stopped.
        let after = rubbing(&detector, side: 70, passes: 2, from: 10)
        #expect(after == 0)
    }

    @Test func leavingThePetStartsTheStrokeOver() {
        var detector = RubDetector(side: 70)
        _ = rubbing(&detector, side: 70, passes: 2)
        detector.left()
        let after = rubbing(&detector, side: 70, passes: 2, from: 0.4)
        #expect(after == 0)
    }

    // MARK: - The throw

    private let toss = Toss(from: CGPoint(x: 100, y: 500), to: CGPoint(x: 400, y: 200), apex: 120, flight: 0.9)

    @Test func aThrowLeavesTheHandAndLandsWhereItWasAimed() {
        #expect(toss.position(at: -1) == CGPoint(x: 100, y: 500))
        #expect(toss.position(at: 0) == CGPoint(x: 100, y: 500))
        let landing = toss.position(at: 0.9)
        #expect(abs(landing.x - 400) < 0.001)
        #expect(abs(landing.y - 200) < 0.001)
    }

    @Test func aThrowArcsAboveTheStraightLine() {
        let middle = toss.position(at: 0.45)
        #expect(abs(middle.x - 250) < 0.001)
        #expect(abs(middle.y - (350 + 120)) < 0.001, "the apex is measured above the line between hand and landing")
    }

    @Test func theBallSkipsOnAndComesToRest() {
        #expect(toss.hops.count == 1 + Toss.bounces.count)
        let rest = toss.rest
        #expect(rest.x > 400, "it carries on the way it was thrown")
        #expect(rest.y == 200, "along the ground it landed on")
        #expect(toss.position(at: toss.duration) == rest)
        #expect(toss.position(at: toss.duration + 60) == rest)
        // Each skip is lower than the one before.
        let heights = toss.hops.map(\.apex)
        #expect(heights == heights.sorted(by: >))
    }

    @Test func aThrowToTheLeftSkipsOnToTheLeft() {
        let left = Toss(from: CGPoint(x: 400, y: 300), to: CGPoint(x: 100, y: 300), apex: 80, flight: 0.9)
        #expect(left.rest.x < 100)
    }

    @Test func aLongThrowSkipsNoFurtherThanAShortOne() {
        // Thrown from the menu bar to a Pet across the screen, the ball must
        // not then roll off the far edge.
        let long = Toss(from: CGPoint(x: 0, y: 900), to: CGPoint(x: 2000, y: 200), apex: 200, flight: 0.9)
        #expect(abs((long.rest.x - 2000) - Toss.roll(forReach: 2000)) < 0.001)
        #expect(Toss.roll(forReach: 2000) == Toss.roll(forReach: Toss.longestRoll))
        #expect(Toss.roll(forReach: 2000) < 60)
    }

    @Test func theBallIsThrownSomewhereItCanBeReached() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        for _ in 0..<200 {
            let from = CGPoint(x: .random(in: 0...1440), y: .random(in: 0...900))
            #expect(screen.contains(FetchBall.target(from: from, in: screen)))
        }
        // Boxed into a corner of a screen too small for a full throw, it
        // still lands on the screen.
        let small = CGRect(x: 0, y: 0, width: 200, height: 150)
        for _ in 0..<50 {
            #expect(small.contains(FetchBall.target(from: CGPoint(x: 5, y: 5), in: small)))
        }
    }

    // MARK: - Props

    @Test func everyPropIsARectangleInKnownColours() {
        for prop in PropSprite.allCases {
            #expect(prop.rows > 0)
            #expect(prop.map.allSatisfy { $0.count == prop.columns }, "\(prop) is ragged")
            for char in prop.map.joined() where char != "." {
                #expect(PropSprite.palette[char] != nil, "\(prop) uses '\(char)', which has no colour")
            }
        }
    }

    @Test func theBoneIsEatenFromThePetsEnd() {
        let whole = PropSprite.bone.map
        for columns in PropSprite.boneBites {
            let fromLeft = PropSprite.boneMap(columns: columns, eatenFromLeft: true)
            let fromRight = PropSprite.boneMap(columns: columns, eatenFromLeft: false)
            #expect(fromLeft.allSatisfy { $0.count == columns })
            #expect(fromRight.allSatisfy { $0.count == columns })
            for (row, full) in whole.enumerated() {
                // The far end is untouched; only the bitten edge changes.
                #expect(fromLeft[row].dropFirst() == full.suffix(columns).dropFirst())
                #expect(fromRight[row].dropLast() == full.prefix(columns).dropLast())
            }
        }
        #expect(PropSprite.boneBites == PropSprite.boneBites.sorted(by: >), "each bite leaves less")
    }

    @Test func aDreamBubbleBuildsUpFromTheHead() {
        let dot = DreamSprite.map(dreaming: .bone, stage: 0)
        let dots = DreamSprite.map(dreaming: .bone, stage: 1)
        let full = DreamSprite.map(dreaming: .bone, stage: 2)
        func filled(_ map: [String]) -> Int { map.joined().filter { $0 != "." }.count }
        #expect(filled(dot) < filled(dots))
        #expect(filled(dots) < filled(full))
        for map in [dot, dots, full] {
            #expect(map.count == DreamSprite.rows)
            #expect(map.allSatisfy { $0.count == DreamSprite.columns })
        }
        // It starts at the bottom corner nearest the head, and the box sits
        // at the top.
        #expect(dot.last == String(repeating: ".", count: DreamSprite.columns))
        #expect(dot[DreamSprite.rows - 3].contains("W"))
        #expect(full[0].contains("O"))
    }

    @Test func aFlippedDreamMirrorsTheBubbleButNotTheDream() {
        let plain = DreamSprite.map(dreaming: .pointer)
        let flipped = DreamSprite.map(dreaming: .pointer, flipped: true)
        // The first dot moves to the other bottom corner.
        let dotRow = DreamSprite.rows - 3
        #expect(Array(plain[dotRow])[3] == "W")
        #expect(Array(flipped[dotRow])[DreamSprite.columns - 4] == "W")
        #expect(plain[dotRow].reversed() == Array(flipped[dotRow]))
        // The box slides across to the other side with the dream in it,
        // exactly as it was. A pointer arrow is not symmetrical, and mirrored
        // it would point the wrong way.
        let boxRows = 15
        for row in 0..<boxRows {
            #expect(plain[row].dropFirst(4) == flipped[row].dropLast(4), "row \(row) of the box changed when it moved")
        }
    }

    @Test func theDreamDriftsWhileItShows() {
        #expect(DreamSprite.map(dreaming: .ball, bob: false) != DreamSprite.map(dreaming: .ball, bob: true))
        #expect(Dream(icon: .ball, age: 0).stage == 0)
        #expect(Dream(icon: .ball, age: 1).stage == 1)
        #expect(Dream(icon: .ball, age: 20).stage == DreamSprite.stages - 1)
        #expect(Dream(icon: .ball, age: 3).bob != Dream(icon: .ball, age: 9).bob)
    }

    @Test func everyDogDreamsOfSomethingOfItsOwn() {
        let firsts = Companion.allCases.map { $0.dreams.first }
        #expect(Set(firsts).count == Companion.allCases.count, "each dog leads with a dream no other dog has")
        for companion in Companion.allCases {
            #expect(companion.dreams.count >= 2)
            // The dreams come round in order, however many it has had.
            #expect(companion.dream(0, age: 5).icon == companion.dreams[0])
            #expect(companion.dream(companion.dreams.count, age: 5).icon == companion.dreams[0])
            #expect(companion.dream(1, age: 5).icon == companion.dreams[1])
        }
    }

    @Test func aHeartRisesAndIsGone() {
        var heart = Heart(id: 1, x: 16, y: 10)
        #expect(heart.opacity == 1)
        var heights: [CGFloat] = [heart.y]
        while !heart.isSpent {
            heart.rise()
            heights.append(heart.y)
        }
        #expect(heights == heights.sorted(by: >), "it only goes up")
        #expect(heart.opacity == 0)
        #expect(abs(heart.x - 16) <= 2, "it sways; it doesn't wander off")
    }
}
