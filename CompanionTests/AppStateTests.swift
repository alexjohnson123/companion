import Foundation
import Testing
@testable import Companion

/// Records what the Pet was asked to draw, instead of touching the real Dock.
@MainActor
final class RecordingTile: PetTileRendering {
    struct Frame: Equatable {
        let companion: Companion
        let behavior: Behavior
        let frameIndex: Int
    }

    private(set) var frames: [Frame] = []
    private(set) var clearCount = 0

    func render(
        companion: Companion,
        behavior: Behavior,
        frameIndex: Int,
        facingRight: Bool
    ) {
        frames.append(Frame(companion: companion, behavior: behavior, frameIndex: frameIndex))
    }

    func clear() {
        clearCount += 1
    }
}

@MainActor
@Suite(.serialized)
struct AppStateTests {
    /// A root wired to fakes: an empty spool, a recording tile, throwaway
    /// defaults, and no Accessibility prompt.
    private func makeState(
        directory: URL,
        tile: RecordingTile,
        defaults: UserDefaults
    ) -> AppState {
        AppState(
            agents: AgentSessionMonitor(directory: directory, now: { Date() }),
            dockTile: tile,
            defaults: defaults,
            requestBubbleAnchorAccess: {}
        )
    }

    private func makeDefaults(_ name: String) throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func makeSpool() throws -> URL {
        let directory = URL(filePath: NSTemporaryDirectory())
            .appending(path: "rogue-appstate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @Test func buildingTheRootTouchesNothing() throws {
        // The whole point of the seam: constructing the graph must not start a
        // timer, watch a directory, or install anything on the Dock.
        let tile = RecordingTile()
        let state = makeState(
            directory: try makeSpool(),
            tile: tile,
            defaults: try makeDefaults("AppStateTests.inert")
        )

        #expect(tile.frames.isEmpty)
        #expect(tile.clearCount == 0)
        #expect(state.engine.behavior == .sleep)
    }

    @Test func startingDrawsThePetIntoItsHabitat() throws {
        let tile = RecordingTile()
        let state = makeState(
            directory: try makeSpool(),
            tile: tile,
            defaults: try makeDefaults("AppStateTests.start")
        )

        state.start()
        defer { state.stop() }

        #expect(!tile.frames.isEmpty, "the Dock habitat drew nothing on start")
    }

    @Test func statusReachesThePetThroughTheRoot() throws {
        // The wiring under test: monitor → engine → Habitat.
        let tile = RecordingTile()
        let state = makeState(
            directory: try makeSpool(),
            tile: tile,
            defaults: try makeDefaults("AppStateTests.status")
        )
        state.start()
        defer { state.stop() }

        state.agents.onStatusChange?(.working(count: 1))
        #expect(state.engine.behavior == .wander)
        #expect(tile.frames.last?.behavior == .wander)

        state.agents.onStatusChange?(.waiting(count: 1))
        #expect(state.engine.behavior == .sit)

        state.agents.onStatusChange?(.quiet)
        #expect(state.engine.behavior == .sleep)
    }

    @Test func leavingTheDockClearsTheTile() throws {
        let tile = RecordingTile()
        let state = makeState(
            directory: try makeSpool(),
            tile: tile,
            defaults: try makeDefaults("AppStateTests.habitat")
        )
        state.start()
        defer { state.stop() }

        state.toggleHabitat()
        #expect(state.habitat == .roaming)
        #expect(tile.clearCount == 1, "the Dock kept the Pet after it left")
    }

    @Test func roamingSingleTakesOnlyTheChosenCompanion() throws {
        let state = makeState(directory: try makeSpool(), tile: RecordingTile(), defaults: try makeDefaults("AppStateTests.roamSingle"))
        #expect(state.roamMode == .single, "roaming starts as one dog, as it always did")
        state.companion = .bean
        #expect(state.roamingCompanions == [.bean])
    }

    @Test func roamingCheckedTakesEveryCheckedDogInOrder() throws {
        let state = makeState(directory: try makeSpool(), tile: RecordingTile(), defaults: try makeDefaults("AppStateTests.roamChecked"))
        #expect(state.roamingDogs == Set(Companion.allCases), "every dog starts checked")
        state.roamMode = .checked
        #expect(state.roamingCompanions == Companion.allCases)

        state.roamingDogs = [.yeti, .zara]
        #expect(state.roamingCompanions == [.zara, .yeti])
    }

    @Test func withNothingCheckedTheChosenCompanionStillRoams() throws {
        let state = makeState(directory: try makeSpool(), tile: RecordingTile(), defaults: try makeDefaults("AppStateTests.roamNone"))
        state.roamMode = .checked
        state.roamingDogs = []
        state.companion = .zara
        #expect(state.roamingCompanions == [.zara], "leaving the Dock emptied the screen")
    }

    @Test func theRoamingChoicesPersist() throws {
        let defaults = try makeDefaults("AppStateTests.roamPersist")
        let directory = try makeSpool()

        let first = makeState(directory: directory, tile: RecordingTile(), defaults: defaults)
        first.roamMode = .checked
        first.roamingDogs = [.rogue, .bean]

        let second = makeState(directory: directory, tile: RecordingTile(), defaults: defaults)
        #expect(second.roamMode == .checked)
        #expect(second.roamingDogs == [.rogue, .bean])

        first.roamingDogs = []
        let third = makeState(directory: directory, tile: RecordingTile(), defaults: defaults)
        #expect(third.roamingDogs.isEmpty, "unchecking every dog came back as all checked")
    }

    @Test func theChosenCompanionPersists() throws {
        let defaults = try makeDefaults("AppStateTests.persist")
        let directory = try makeSpool()

        let first = makeState(directory: directory, tile: RecordingTile(), defaults: defaults)
        first.companion = .zara

        let second = makeState(directory: directory, tile: RecordingTile(), defaults: defaults)
        #expect(second.companion == .zara)
    }

    @Test func theSizePreferencePersistsAndScalesThePet() throws {
        let defaults = try makeDefaults("AppStateTests.size")
        let directory = try makeSpool()

        let first = makeState(directory: directory, tile: RecordingTile(), defaults: defaults)
        #expect(first.petScale == AppState.defaultPetScale)
        #expect(first.petSide == RoamingController.basePetSize)
        first.petScale = 50

        let second = makeState(directory: directory, tile: RecordingTile(), defaults: defaults)
        #expect(second.petScale == 50)
        #expect(second.petSide == RoamingController.basePetSize / 2)
    }

    @Test func theScaleIsPinnedToTheNaturalSize() throws {
        // 100% is the natural size, and the natural size is 70pt — the
        // slider's whole scale hangs off this, so it is worth pinning.
        #expect(RoamingController.basePetSize == 70)
        #expect(AppState.petScaleRange.upperBound == 300)
        let state = makeState(
            directory: try makeSpool(),
            tile: RecordingTile(),
            defaults: try makeDefaults("AppStateTests.default-size")
        )
        #expect(state.petSide == 70)
        state.petScale = AppState.petScaleRange.upperBound
        #expect(state.petSide == 210, "300% should be three times the natural size")
    }

    @Test func aStoredSizeOutsideTheRangeIsClamped() throws {
        // Hand-edited defaults, or a value left by a build with a wider range,
        // must not size the Pet off the screen or down to nothing.
        let defaults = try makeDefaults("AppStateTests.size.bogus")
        defaults.set(10_000, forKey: "petScale")
        let state = makeState(directory: try makeSpool(), tile: RecordingTile(), defaults: defaults)
        #expect(state.petScale == AppState.petScaleRange.upperBound)

        defaults.set(-5, forKey: "petScale")
        let floored = makeState(directory: try makeSpool(), tile: RecordingTile(), defaults: defaults)
        #expect(floored.petScale == AppState.petScaleRange.lowerBound)
    }

    @Test func changingTheLookRedrawsTheSurfacesThatDoNotTick() throws {
        let tile = RecordingTile()
        let state = makeState(
            directory: try makeSpool(),
            tile: tile,
            defaults: try makeDefaults("AppStateTests.appearance")
        )
        state.start()
        defer { state.stop() }

        var refreshes = 0
        state.onAppearanceChange = { refreshes += 1 }
        state.companion = .zara

        #expect(refreshes == 1, "the status item's icon would have gone stale")
        #expect(tile.frames.last?.companion == .zara)
    }
}
