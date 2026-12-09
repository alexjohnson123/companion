import Testing
@testable import Companion

@MainActor
struct BehaviorEngineTests {
    @Test func statusDecidesBehavior() {
        #expect(BehaviorEngine.behavior(for: .working(count: 1)) == .wander)
        #expect(BehaviorEngine.behavior(for: .working(count: 4)) == .wander)
        #expect(BehaviorEngine.behavior(for: .waiting(count: 1)) == .sit)
        #expect(BehaviorEngine.behavior(for: .quiet) == .sleep)
    }

    @Test func nothingRunningMeansAsleep() {
        // Before any session is reported the Pet must not look busy.
        #expect(BehaviorEngine().behavior == .sleep)
    }

    @Test func ticksAdvanceFramesWithoutChangingBehavior() {
        let engine = BehaviorEngine()
        engine.zoomiesChance = 0
        engine.reflect(.working(count: 1))

        for _ in 0..<50 { engine.tick() }

        #expect(engine.behavior == .wander, "only Status may change the Behavior")
        #expect(engine.frameIndex == 50)
    }

    @Test func reflectingANewStatusRestartsTheAnimation() {
        let engine = BehaviorEngine()
        engine.reflect(.working(count: 1))
        engine.tick()
        #expect(engine.frameIndex == 1)

        engine.reflect(.waiting(count: 1))
        #expect(engine.behavior == .sit)
        #expect(engine.frameIndex == 0)
    }

    @Test func reflectingTheSameStatusLeavesTheAnimationAlone() {
        // A refresh that changes nothing must not make the Pet stutter.
        let engine = BehaviorEngine()
        engine.reflect(.working(count: 1))
        engine.tick()
        engine.tick()

        engine.reflect(.working(count: 3))

        #expect(engine.behavior == .wander)
        #expect(engine.frameIndex == 2)
    }

    @Test func aStatusChangeIsRenderedImmediately() {
        // Waiting has to stop the Pet now, not on the next tick.
        let engine = BehaviorEngine()
        var renders = 0
        engine.onTick = { renders += 1 }

        engine.reflect(.waiting(count: 1))

        #expect(renders == 1)
    }

    // MARK: - Celebrating

    @Test func aMessageInterruptsWithAPlay() {
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        #expect(engine.behavior == .sleep)

        engine.celebrate()
        #expect(engine.behavior == .play)
    }

    @Test func thePlayEndsAndHandsThePetBack() {
        let engine = BehaviorEngine()
        engine.reflect(.working(count: 1))
        engine.celebrate()

        for _ in 0..<(BehaviorEngine.playTicks - 1) { engine.tick() }
        #expect(engine.behavior == .play, "the play stopped early")

        engine.tick()
        #expect(engine.behavior == .wander, "the Pet never went back to work")
    }

    @Test func aStatusArrivingMidPlayIsAppliedAfterwards() {
        // The play must not be cut short, but it must not swallow the update
        // either — the Pet lands on the newest Status when it finishes.
        let engine = BehaviorEngine()
        engine.reflect(.working(count: 1))
        engine.celebrate()

        engine.reflect(.quiet)
        #expect(engine.behavior == .play)

        for _ in 0..<BehaviorEngine.playTicks { engine.tick() }
        #expect(engine.behavior == .sleep)
    }

    @Test func thePlayIsAboutACoupleOfSeconds() {
        let seconds = Double(BehaviorEngine.playTicks) * 0.125
        #expect(seconds >= 1.5 && seconds <= 3)
    }

    // MARK: - Pleading

    /// Ticks until the engine starts pleading, or nil if it never does.
    private func ticksUntilPlea(_ engine: BehaviorEngine, limit: Int = 1000) -> Int? {
        for tick in 1...limit {
            engine.tick()
            if engine.behavior == .plead { return tick }
        }
        return nil
    }

    @Test func aSleepingPetLooksUpAtYou() throws {
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        let pleaded = try #require(ticksUntilPlea(engine), "the Pet never looked up")
        #expect(pleaded <= BehaviorEngine.ticksBetweenPleas.upperBound)
    }

    @Test func thePleaEndsAndThePetGoesBackToSleep() throws {
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        _ = try #require(ticksUntilPlea(engine))

        for _ in 0..<(BehaviorEngine.pleadTicks - 1) { engine.tick() }
        #expect(engine.behavior == .plead)

        engine.tick()
        #expect(engine.behavior == .sleep, "the Pet never dozed off again")
    }

    @Test func aWorkingPetNeverStopsToPlead() {
        // Pleading is what an idle Pet does; a busy one has what it asked for.
        let engine = BehaviorEngine()
        engine.zoomiesChance = 0
        engine.reflect(.working(count: 1))
        for _ in 0..<1000 { engine.tick() }
        #expect(engine.behavior == .wander)
    }

    @Test func workArrivingCutsAPleaShort() throws {
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        _ = try #require(ticksUntilPlea(engine))

        engine.reflect(.working(count: 1))
        #expect(engine.behavior == .wander, "a plea outranked the work it was asking for")
    }

    @Test func aBubbleDuringAPleaStillGetsAPlay() throws {
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        _ = try #require(ticksUntilPlea(engine))

        engine.celebrate()
        #expect(engine.behavior == .play)

        for _ in 0..<BehaviorEngine.playTicks { engine.tick() }
        #expect(engine.behavior == .sleep)
    }

    @Test func thePetGreetsYouAsItLooksUp() throws {
        // The greeting has to land with the eyes, not after them — it is the
        // plea's words, and the plea is only a few seconds long.
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        var greetings = 0
        engine.onPlead = { greetings += 1 }

        _ = try #require(ticksUntilPlea(engine), "the Pet never looked up")
        #expect(greetings == 1)

        // And not once per tick for as long as the plea lasts.
        for _ in 0..<(BehaviorEngine.pleadTicks - 1) { engine.tick() }
        #expect(greetings == 1)
    }

    @Test func aSleepingPetGreetsYouOnlyWhenItPleads() {
        // Dozing is silent; the Bubble belongs to the plea.
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        var greetings = 0
        engine.onPlead = { greetings += 1 }

        // One short of the shortest possible wait: the tick that reaches zero
        // is the tick that pleads, so the whole lower bound may already speak.
        for _ in 0..<(BehaviorEngine.ticksBetweenPleas.lowerBound - 1) { engine.tick() }
        #expect(greetings == 0, "the Pet spoke up before it looked up")
    }

    @Test func anInterruptedPleaDoesNotFireAgainImmediately() throws {
        // Work arriving cuts a plea short. If that skipped re-arming the
        // countdown, the Pet would beg the instant it next lay down.
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        _ = try #require(ticksUntilPlea(engine))

        engine.reflect(.working(count: 1))
        #expect(engine.behavior == .wander)

        engine.reflect(.quiet)
        #expect(engine.behavior == .sleep)
        for _ in 0..<(BehaviorEngine.ticksBetweenPleas.lowerBound - 1) {
            engine.tick()
            #expect(engine.behavior == .sleep, "the Pet pleaded before its wait was up")
        }
    }

    @Test func aPlayHappensOnTheSpotTurningToAndFro() {
        let engine = BehaviorEngine()
        engine.reflect(.working(count: 1))
        engine.celebrate()
        let start = engine.facingRight
        var turns = 0
        var last = start
        for _ in 0..<(BehaviorEngine.playTicks - 1) {
            engine.tick()
            if engine.facingRight != last { turns += 1; last = engine.facingRight }
        }
        // About three turns in a 2.5 second play: enough to read as looking
        // about, not so many it reads as spinning.
        #expect(turns == (BehaviorEngine.playTicks - 1) / BehaviorEngine.playTurnTicks)
        #expect(turns >= 2)
    }

    // MARK: - Zoomies

    /// Ticks a working Pet through one full stretch, so the next one is chosen.
    private func finishAStretch(_ engine: BehaviorEngine) {
        for _ in 0..<BehaviorEngine.ticksPerStretch.upperBound { engine.tick() }
    }

    @Test func aWorkingPetTakesItsZoomiesInPlaceOfAWander() {
        let engine = BehaviorEngine()
        engine.zoomiesChance = 1
        engine.reflect(.working(count: 1))
        #expect(engine.behavior == .wander, "a Pet starts work on a wander")

        finishAStretch(engine)
        #expect(engine.behavior == .zoomies)
    }

    @Test func aPetThatNeverRollsZoomiesKeepsWandering() {
        let engine = BehaviorEngine()
        engine.zoomiesChance = 0
        engine.reflect(.working(count: 1))
        for _ in 0..<5 { finishAStretch(engine) }
        #expect(engine.behavior == .wander)
    }

    @Test func aStatusStillReadingAsWorkingLeavesZoomiesAlone() {
        let engine = BehaviorEngine()
        engine.zoomiesChance = 1
        engine.reflect(.working(count: 1))
        finishAStretch(engine)
        #expect(engine.behavior == .zoomies)

        engine.reflect(.working(count: 3))
        #expect(engine.behavior == .zoomies, "a session update snapped zoomies back to a wander")
    }

    @Test func aZoomingPetStopsWhenTheWorkDoes() {
        let engine = BehaviorEngine()
        engine.zoomiesChance = 1
        engine.reflect(.working(count: 1))
        finishAStretch(engine)

        engine.reflect(.waiting(count: 1))
        #expect(engine.behavior == .sit)
    }

    @Test func onlyAMovingPetGetsTheZoomies() {
        // Zoomies stand in for a wander, so nothing else may turn into one.
        let engine = BehaviorEngine()
        engine.zoomiesChance = 1
        engine.reflect(.waiting(count: 1))
        for _ in 0..<5 { finishAStretch(engine) }
        #expect(engine.behavior == .sit)
    }

    @Test func zoomiesAreAboutFifteenPercentInFiveToFifteenSecondStretches() {
        // Product decisions, pinned in seconds rather than ticks.
        let tick = 0.125
        #expect(BehaviorEngine().zoomiesChance == 0.15)
        #expect(Double(BehaviorEngine.ticksPerStretch.lowerBound) * tick == 5)
        #expect(Double(BehaviorEngine.ticksPerStretch.upperBound) * tick == 15)
    }

    // MARK: - Demonstrating

    @Test func pinningHoldsAStateForShowing() {
        let engine = BehaviorEngine()
        engine.reflect(.quiet)

        engine.pin(.play)
        #expect(engine.behavior == .play)

        // Neither the clock nor the sessions may take it back.
        for _ in 0..<(BehaviorEngine.playTicks * 3) { engine.tick() }
        #expect(engine.behavior == .play)

        engine.reflect(.working(count: 2))
        #expect(engine.behavior == .play, "a session pulled the Pet out of a demo")
    }

    @Test func everyStateCanBeDemonstrated() {
        let engine = BehaviorEngine()
        for behavior in Behavior.allCases {
            engine.pin(behavior)
            #expect(engine.behavior == behavior)
            #expect(engine.pinned == behavior)
        }
    }

    @Test func releasingLandsOnWhateverTheSessionsAreDoingNow() {
        // Status keeps arriving while pinned; the Pet just stops reflecting it.
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        engine.pin(.play)

        engine.reflect(.waiting(count: 1))
        #expect(engine.behavior == .play)

        engine.unpin()
        #expect(engine.pinned == nil)
        #expect(engine.behavior == .sit, "the Pet resumed a stale Status")
    }

    @Test func aBubbleDoesNotInterruptADemo() {
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        engine.pin(.sit)

        engine.celebrate()
        #expect(engine.behavior == .sit)
    }

    @Test func aReleasedPetDoesNotPleadImmediately() throws {
        // Releasing into a quiet spell should doze first, like any other time
        // the Pet lies down.
        let engine = BehaviorEngine()
        engine.reflect(.quiet)
        engine.pin(.wander)
        engine.unpin()

        #expect(engine.behavior == .sleep)
        for _ in 0..<(BehaviorEngine.ticksBetweenPleas.lowerBound - 1) {
            engine.tick()
            #expect(engine.behavior == .sleep)
        }
    }

    @Test func theWaitBetweenPleasIsFiveToTwentySeconds() {
        // The range is a product decision, so it is pinned in seconds rather
        // than ticks — the tick rate is free to change under it.
        let tick = 0.125
        #expect(Double(BehaviorEngine.ticksBetweenPleas.lowerBound) * tick == 5)
        #expect(Double(BehaviorEngine.ticksBetweenPleas.upperBound) * tick == 20)
    }

    @Test func aPlayStartsThePleaCountdownOver() {
        // A Pet about to plead when a Bubble arrives must not plead the moment
        // the play ends: its "hi" would cut short the Bubble it played for.
        // The countdown is random, so run enough Pets that one left over from
        // before the play would show up.
        for _ in 0..<20 {
            let engine = BehaviorEngine()
            engine.reflect(.quiet)
            for _ in 0..<(BehaviorEngine.ticksBetweenPleas.lowerBound - 1) { engine.tick() }
            engine.celebrate()
            for _ in 0..<BehaviorEngine.playTicks { engine.tick() }
            #expect(engine.behavior == .sleep)
            for _ in 0..<(BehaviorEngine.ticksBetweenPleas.lowerBound - 1) {
                engine.tick()
                #expect(engine.behavior != .plead, "the Pet pleaded straight after its play")
            }
        }
    }
}
