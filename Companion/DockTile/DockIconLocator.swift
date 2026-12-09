import AppKit
import ApplicationServices

/// Finds this app's icon inside the Dock, so a Bubble can point at the Pet
/// while it lives in the Dock Habitat.
///
/// The Dock publishes per-icon geometry only through the Accessibility API,
/// which the user has to grant in System Settings. Every lookup degrades to
/// nil when the permission is missing, and callers fall back to a screen
/// position rather than failing.
@MainActor
enum DockIconLocator {
    private static let dockBundleID = "com.apple.dock"
    private static var hasPrompted = false

    /// Our Dock icon's frame in AppKit screen coordinates, or nil when the
    /// Dock can't be read (no permission, hidden Dock, icon not found).
    static func iconFrame(appNames: [String] = dockTitleCandidates()) -> CGRect? {
        guard AXIsProcessTrusted() else { return nil }
        guard
            let dock = NSRunningApplication.runningApplications(withBundleIdentifier: dockBundleID).first,
            let item = dockItem(named: appNames, inDockPID: dock.processIdentifier),
            let position = point(of: item, attribute: kAXPositionAttribute),
            let size = size(of: item, attribute: kAXSizeAttribute)
        else { return nil }
        return flippedToScreenCoordinates(CGRect(origin: position, size: size))
    }

    /// Every name the Dock might file this app's icon under, best first.
    ///
    /// The Dock's title for an icon is the app's *display* name, which is not
    /// the executable name — this bundle is `Companion.app` on disk running
    /// an `Companion` binary, but shows as "Companion". Matching on the
    /// process name alone finds nothing, and the failure is silent: every
    /// Bubble quietly falls back to the screen edge. A user who renames the
    /// `.app` moves the title again, hence the file name is a candidate too.
    nonisolated static func dockTitleCandidates(
        bundle: Bundle = .main,
        processName: String = ProcessInfo.processInfo.processName
    ) -> [String] {
        let names = [
            bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
            bundle.object(forInfoDictionaryKey: "CFBundleName") as? String,
            bundle.bundleURL.deletingPathExtension().lastPathComponent,
            processName,
        ]
        var seen = Set<String>()
        return names.compactMap { $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Whether the Dock can be read. Ad-hoc signed builds lose the grant when
    /// the binary changes, so this is worth showing in the UI.
    static var hasAccess: Bool { AXIsProcessTrusted() }

    /// Opens the pane where the user grants access.
    static func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Asks for Accessibility access the first time the Dock Habitat needs it.
    /// Safe to call repeatedly; the system dialog is shown at most once.
    static func requestAccessIfNeeded() {
        guard !hasPrompted, !AXIsProcessTrusted() else { return }
        hasPrompted = true
        // Spelled out rather than using `kAXTrustedCheckOptionPrompt`, which
        // is a mutable global and so unavailable under strict concurrency.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    // MARK: - Accessibility plumbing

    /// Dock items live one level down, inside the Dock's item list.
    private static func dockItem(named appNames: [String], inDockPID pid: pid_t) -> AXUIElement? {
        let wanted = Set(appNames)
        let dock = AXUIElementCreateApplication(pid)
        for child in children(of: dock) {
            for item in children(of: child) where title(of: item).map(wanted.contains) == true {
                return item
            }
        }
        return nil
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
            let children = value as? [AXUIElement]
        else { return [] }
        return children
    }

    private static func title(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private static func point(of element: AXUIElement, attribute: String) -> CGPoint? {
        guard let value = axValue(of: element, attribute: attribute) else { return nil }
        var result = CGPoint.zero
        guard AXValueGetValue(value, .cgPoint, &result) else { return nil }
        return result
    }

    private static func size(of element: AXUIElement, attribute: String) -> CGSize? {
        guard let value = axValue(of: element, attribute: attribute) else { return nil }
        var result = CGSize.zero
        guard AXValueGetValue(value, .cgSize, &result) else { return nil }
        return result
    }

    /// The CFTypeID check is what makes the bridge safe; `AXValueGetValue`
    /// then rejects a value whose payload isn't the type the caller asked for.
    private static func axValue(of element: AXUIElement, attribute: String) -> AXValue? {
        var value: CFTypeRef?
        guard
            AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
            let raw = value,
            CFGetTypeID(raw) == AXValueGetTypeID()
        else { return nil }
        // CFTypeRef bridges to any CF class unconditionally, so the CFTypeID
        // check above — not the cast — is what proves this is an AXValue.
        return unsafeDowncast(raw, to: AXValue.self)
    }

    /// Accessibility reports a top-left origin measured from the primary
    /// display; AppKit windows use a bottom-left origin.
    static func flippedToScreenCoordinates(_ rect: CGRect, primaryHeight: CGFloat? = nil) -> CGRect {
        let height = primaryHeight ?? NSScreen.screens.first?.frame.height ?? 0
        return CGRect(
            x: rect.minX,
            y: height - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}
