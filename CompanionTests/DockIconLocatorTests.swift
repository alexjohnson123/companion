import AppKit
import Testing
@testable import Companion

@MainActor
struct DockIconLocatorTests {
    /// The Dock files an icon under the app's display name, which for this
    /// bundle is not the executable name — matching on the process name alone
    /// found nothing, and every Bubble silently fell back to the screen edge.
    @Test func theDisplayNameIsTriedBeforeTheExecutableName() {
        let candidates = DockIconLocator.dockTitleCandidates(
            bundle: .main,
            processName: "Companion"
        )
        let display = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        if let display, !display.isEmpty {
            #expect(candidates.first == display)
        }
        #expect(candidates.contains("Companion"), "the executable name stays as a fallback")
    }

    /// A user is free to rename the `.app`, which renames its Dock item too.
    @Test func theBundleFileNameIsACandidate() {
        let candidates = DockIconLocator.dockTitleCandidates(
            bundle: .main,
            processName: "Companion"
        )
        let fileName = Bundle.main.bundleURL.deletingPathExtension().lastPathComponent
        #expect(candidates.contains(fileName))
    }

    @Test func candidatesAreDeduplicatedAndNeverEmpty() {
        let candidates = DockIconLocator.dockTitleCandidates(
            bundle: .main,
            processName: "Companion"
        )
        #expect(!candidates.isEmpty)
        #expect(candidates.allSatisfy { !$0.isEmpty })
        #expect(Set(candidates).count == candidates.count)
    }

    /// Accessibility reports positions from the primary display's top-left;
    /// AppKit measures from the bottom-left. A machine whose primary display
    /// is a different height flips to a different place.
    @Test func flippingIsMeasuredAgainstThePrimaryDisplayHeight() {
        let dockIcon = CGRect(x: 500, y: 860, width: 64, height: 64)
        let flipped = DockIconLocator.flippedToScreenCoordinates(dockIcon, primaryHeight: 900)
        #expect(flipped.minX == 500, "horizontal position is unchanged")
        #expect(flipped.minY == 900 - dockIcon.maxY)
        #expect(flipped.size == dockIcon.size)
    }
}
