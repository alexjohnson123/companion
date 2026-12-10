import AppKit
import Observation
import SwiftUI

/// A small pixel thing loose on the screen: the ball, or a treat.
///
/// Its own borderless window, the size of its sprite, moved about by whoever
/// owns it. It lets clicks through unless it is given something to do with
/// one. Nothing is created until it is first shown.
@MainActor
final class PropWindow {
    private var panel: NSPanel?
    private let model = PropModel()
    private var flight: Task<Void, Never>?
    private(set) var centre: CGPoint = .zero

    /// What a click on it does. Nil, the usual case, lets clicks through.
    var onClick: (() -> Void)? {
        didSet { panel?.ignoresMouseEvents = onClick == nil }
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    /// The screen it is on, once shown.
    var screen: NSScreen? { panel?.screen }

    /// Shows `image` with its centre at `centre`, each art pixel `unit` points
    /// across, on top of whatever else is there.
    func show(_ image: NSImage, unit: CGFloat, centre: CGPoint) {
        flight?.cancel()
        let size = NSSize(width: image.size.width * unit, height: image.size.height * unit)
        let panel = self.panel ?? makePanel()
        self.panel = panel
        model.image = image
        model.size = size
        self.centre = centre
        panel.setFrame(NSRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height), display: true)
        panel.alphaValue = 1
        panel.ignoresMouseEvents = onClick == nil
        panel.orderFrontRegardless()
    }

    /// Swaps the sprite without moving it. The new one must be the same size.
    func setImage(_ image: NSImage) {
        model.image = image
    }

    func move(centre: CGPoint) {
        guard let panel else { return }
        self.centre = centre
        panel.setFrameOrigin(NSPoint(x: centre.x - panel.frame.width / 2, y: centre.y - panel.frame.height / 2))
    }

    /// Brings it in front of the Pets, for a ball held in a mouth.
    func raise() {
        panel?.orderFrontRegardless()
    }

    /// Flies it along `toss`, smoothly rather than on the engine's tick, and
    /// calls `land` when it comes to rest.
    func toss(_ toss: Toss, then land: @escaping @MainActor () -> Void) {
        flight?.cancel()
        flight = Task { [weak self] in
            let clock = ContinuousClock()
            let start = clock.now
            while !Task.isCancelled {
                let elapsed = clock.now - start
                let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                guard let self else { return }
                self.move(centre: toss.position(at: seconds))
                if seconds >= toss.duration { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard !Task.isCancelled else { return }
            land()
        }
    }

    func close() {
        flight?.cancel()
        flight = nil
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel.overlay(size: NSSize(width: 10, height: 10))
        let view = PropHostingView(rootView: PropView(model: model))
        view.onClick = { [weak self] in self?.onClick?() }
        panel.contentView = view
        return panel
    }
}

@MainActor
@Observable
private final class PropModel {
    var image: NSImage?
    var size: NSSize = .zero
}

private struct PropView: View {
    let model: PropModel

    var body: some View {
        Group {
            if let image = model.image {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
            }
        }
        .frame(width: model.size.width, height: model.size.height)
    }
}

/// Hears the click, which SwiftUI content with nothing interactive in it
/// would let fall through.
private final class PropHostingView: NSHostingView<PropView> {
    var onClick: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}
