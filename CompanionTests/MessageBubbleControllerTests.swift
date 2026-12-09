import AppKit
import Testing
@testable import Companion

@MainActor
struct MessageBubbleControllerTests {
    private let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    private let bubble = NSSize(width: 200, height: 90)

    @Test func theBubbleNeverOverlapsThePet() {
        // The Pet's tallest pixel is its head, so any overlap lands on its face.
        let pet = NSRect(x: 600, y: 200, width: 140, height: 140)
        let origin = MessageBubbleController.origin(for: bubble, near: pet, in: screen)
        #expect(origin.y >= pet.maxY, "the Bubble sits on top of the Pet")
        #expect(origin.y == pet.maxY + MessageBubbleController.petClearance)
    }

    @Test func theBubbleIsCenteredOverThePet() {
        let pet = NSRect(x: 600, y: 200, width: 140, height: 140)
        let origin = MessageBubbleController.origin(for: bubble, near: pet, in: screen)
        #expect(origin.x + bubble.width / 2 == pet.midX)
    }

    @Test func aPetAtTheScreenEdgeKeepsTheBubbleOnScreen() {
        for petX in [-40.0, 0.0, 1380.0, 1500.0] {
            let pet = NSRect(x: petX, y: 200, width: 140, height: 140)
            let origin = MessageBubbleController.origin(for: bubble, near: pet, in: screen)
            #expect(origin.x >= screen.minX)
            #expect(origin.x + bubble.width <= screen.maxX)
        }
    }

    @Test func aPetNearTheTopDoesNotPushTheBubbleOffScreen() {
        // Dragged to the top of the screen, the Bubble has nowhere above to go.
        let pet = NSRect(x: 600, y: 850, width: 140, height: 140)
        let origin = MessageBubbleController.origin(for: bubble, near: pet, in: screen)
        #expect(origin.y + bubble.height <= screen.maxY)
        #expect(origin.y >= screen.minY)
    }

    @Test func withNoPetToPointAtTheBubbleStaysOnScreen() {
        // No Accessibility access means the Dock icon can't be located.
        let origin = MessageBubbleController.origin(for: bubble, near: nil, in: screen)
        #expect(origin.y >= screen.minY)
        #expect(origin.x >= screen.minX)
        #expect(origin.x + bubble.width <= screen.maxX)
    }

    // MARK: - Which display the Bubble belongs on

    /// A primary display with a second one placed to its right, the way
    /// `NSScreen.screens` reports them. The secondary keeps a full visible
    /// frame — only the primary loses height to the menu bar.
    private let twoDisplays: [(frame: NSRect, visibleFrame: NSRect)] = [
        (
            frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: NSRect(x: 0, y: 0, width: 1440, height: 860)
        ),
        (
            frame: NSRect(x: 1440, y: 0, width: 1920, height: 1080),
            visibleFrame: NSRect(x: 1440, y: 0, width: 1920, height: 1080)
        ),
    ]

    @Test func aPetOnTheSecondDisplayKeepsItsBubbleThere() throws {
        let pet = NSRect(x: 2000, y: 300, width: 140, height: 140)
        let visible = MessageBubbleController.visibleFrame(nearest: pet, in: twoDisplays)
        #expect(visible == twoDisplays[1].visibleFrame, "the Bubble follows the Pet, not the primary display")

        // The bug this guards: clamping to the primary display would drag the
        // Bubble back across the boundary, onto a screen the Pet is not on.
        let origin = MessageBubbleController.origin(for: bubble, near: pet, in: try #require(visible))
        #expect(origin.x >= twoDisplays[1].visibleFrame.minX)
    }

    @Test func aPetStraddlingTwoDisplaysBelongsToTheOneShowingMoreOfIt() {
        // Mostly over the boundary onto the second display.
        let pet = NSRect(x: 1400, y: 300, width: 140, height: 140)
        let visible = MessageBubbleController.visibleFrame(nearest: pet, in: twoDisplays)
        #expect(visible == twoDisplays[1].visibleFrame)
    }

    @Test func aPetOnNoKnownDisplayFallsBackToThePrimary() {
        // A display can be unplugged between placing the Pet and speaking.
        let pet = NSRect(x: 9000, y: 9000, width: 140, height: 140)
        let visible = MessageBubbleController.visibleFrame(nearest: pet, in: twoDisplays)
        #expect(visible == twoDisplays[0].visibleFrame)
    }

    @Test func withNoPetTheBubbleUsesThePrimaryDisplay() {
        let visible = MessageBubbleController.visibleFrame(nearest: nil, in: twoDisplays)
        #expect(visible == twoDisplays[0].visibleFrame)
    }
}
