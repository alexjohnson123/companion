import Testing
@testable import Companion

@MainActor
struct DogPartyModelTests {
    @Test func everyDogComesToThePartyWandering() {
        let model = DogPartyModel()
        #expect(model.guests.map(\.companion) == Companion.allCases)
        #expect(model.guests.allSatisfy { $0.behavior == .wander })
    }

    @Test func aDogsButtonStepsThroughEveryAnimationThenWraps() throws {
        let model = DogPartyModel()
        let dog = try #require(Companion.allCases.first)
        var seen: [Behavior] = []
        for _ in DogPartyModel.cycle {
            seen.append(try #require(model.guests.first?.behavior))
            model.advance(dog)
        }
        #expect(seen == DogPartyModel.cycle)
        #expect(model.guests.first?.behavior == .wander, "the cycle didn't wrap back to the start")
        // Settling and stretching are the moment between two of these, not
        // something a dog is left doing.
        let lasting = Behavior.allCases.filter { BehaviorEngine.destination(of: $0) == nil }
        #expect(Set(DogPartyModel.cycle) == Set(lasting), "a Behavior can't be reached at the party")
    }

    @Test func oneDogsButtonLeavesTheOthersAlone() throws {
        let model = DogPartyModel()
        let dog = try #require(Companion.allCases.first)
        model.advance(dog)
        #expect(model.guests.dropFirst().allSatisfy { $0.behavior == .wander })
    }

    @Test func walkingDogsStayInTheirOwnPatch() {
        let model = DogPartyModel()
        for _ in 0..<600 {
            model.update(by: 1.0 / 30)
            for motion in model.motions {
                #expect(abs(motion.offset) <= DogPartyModel.patchHalfWidth)
            }
        }
        // Long enough to cross a patch, so every dog has turned at least once.
        #expect(model.motions.allSatisfy { $0.offset != 0 })
    }

    @Test func aDogThatIsntWalkingStaysPut() throws {
        let model = DogPartyModel()
        let dog = try #require(Companion.allCases.first)
        model.advance(dog)   // zoomies, still moving
        model.advance(dog)   // play
        let before = try #require(model.motions.first?.offset)
        model.update(by: 1)
        #expect(model.motions.first?.offset == before)
    }

    @Test func aDogWithTheZoomiesOutrunsAWanderingOne() throws {
        let model = DogPartyModel()
        let dogs = Array(Companion.allCases.prefix(2))
        try #require(dogs.count == 2)
        model.advance(dogs[0])   // zoomies
        // A tenth of a second: short enough that neither reaches a patch edge.
        model.update(by: 0.1)
        let zoomer = try #require(model.motions.first)
        let walker = model.motions[1]
        #expect(abs(zoomer.offset) > 1.5 * abs(walker.offset))
    }

    @Test func aDogWithTheZoomiesDoesntFlickerBackAndForth() throws {
        let model = DogPartyModel()
        let dog = try #require(Companion.allCases.first)
        model.advance(dog)   // zoomies
        var turns = 0
        var heading = try #require(model.motions.first?.heading)
        // Ten seconds at 30 frames a second.
        for _ in 0..<300 {
            model.update(by: 1.0 / 30)
            let now = try #require(model.motions.first?.heading)
            if now != heading { turns += 1; heading = now }
        }
        #expect(turns <= 12, "a zooming dog turned \(turns) times in ten seconds")
        #expect(turns >= 4, "a zooming dog barely moved")
    }
}
