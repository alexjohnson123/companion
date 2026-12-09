import AppKit
import SwiftUI

/// A transient speech bubble the Pet uses to share one short message
/// ("DayOne-Apple ready"). The bubble is drawn in a pixel-art style
/// (`SpeechBubbleSprite`) with normal readable text inside, its tail anchored
/// to the Pet. Never takes focus or clicks; dismisses itself after
/// `displayDuration` while the Pet carries on.
@MainActor
final class MessageBubbleController {
    static let displayDuration: Duration = .seconds(4)

    /// Points per bubble pixel — chunky enough to read as kin to the Pet.
    private static let unit: CGFloat = 6
    static let font = NSFont.systemFont(ofSize: 13, weight: .medium)

    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    /// Where the Pet is when it lives in the Dock. Injectable for tests.
    var dockIconFrame: () -> CGRect? = { DockIconLocator.iconFrame() }

    /// Shows `text`, replacing any bubble already on screen. When the Pet is
    /// roaming, the bubble attaches to his window as a child window — they
    /// move as one, wandering or dragged. When the Pet is in the Dock, it
    /// anchors to the Dock icon.
    func show(_ text: String, above petWindow: NSWindow?) {
        let textSize = measure(text)
        let columns = max(Int(ceil((textSize.width + 24) / Self.unit)) + 2, SpeechBubbleSprite.minColumns)
        let bodyRows = max(Int(ceil((textSize.height + 12) / Self.unit)) + 2, SpeechBubbleSprite.minRows)
        let size = NSSize(
            width: CGFloat(columns) * Self.unit,
            height: CGFloat(bodyRows + SpeechBubbleSprite.tailRows) * Self.unit
        )

        let anchor = petWindow?.frame ?? dockIconFrame()
        if anchor == nil {
            // Deliberately without the Bubble's text, which is the agent's
            // words and has no business in the system log.
            Log.bubble.notice("no anchor found — placing the Bubble at the screen edge")
        }
        let origin = origin(for: size, near: anchor)
        // The bubble gets clamped away from screen edges, so the tail has to
        // move within the bubble to keep pointing at the Pet.
        let anchorX = anchor?.midX ?? origin.x + size.width / 2
        let tailColumn = Int(((anchorX - origin.x) / Self.unit).rounded()) - 1
        let map = SpeechBubbleSprite.map(columns: columns, rows: bodyRows, tailColumn: tailColumn)
        let bubble = PixelImage.render(map, palette: SpeechBubbleSprite.palette)

        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(
            rootView: MessageBubbleView(
                text: text,
                bubble: bubble,
                size: size,
                bodyHeight: size.height - CGFloat(SpeechBubbleSprite.tailRows) * Self.unit
            )
        )
        panel.parent?.removeChildWindow(panel)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        petWindow?.addChildWindow(panel, ordered: .above)
        // Match whatever the Pet is currently showing at, so a Bubble arriving
        // mid-Nudge is as faint as the Pet it belongs to instead of shouting
        // over it. Nil when the Pet is in the Dock, which is never faded.
        panel.alphaValue = petWindow?.alphaValue ?? 1
        panel.orderFrontRegardless()

        hideTask?.cancel()
        hideTask = Task { [weak panel] in
            try? await Task.sleep(for: Self.displayDuration)
            guard !Task.isCancelled, let panel else { return }
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
    }

    /// Widest the text is allowed to run before wrapping. Roomy enough for a
    /// session title plus what it's doing, over up to `maxLines` lines.
    private static let maxTextWidth: CGFloat = 260
    static let maxLines = 3

    private func measure(_ text: String) -> NSSize {
        let bounds = (text as NSString).boundingRect(
            with: NSSize(width: Self.maxTextWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: [.font: Self.font]
        )
        let lineHeight = ceil(Self.font.boundingRectForFont.height)
        return NSSize(
            width: ceil(bounds.width),
            height: min(ceil(bounds.height), lineHeight * CGFloat(Self.maxLines))
        )
    }

    /// Clearance between the tail tip and the top of the Pet. The Bubble sits
    /// above the frame rather than overlapping into it — an overlap lands on
    /// the Pet's head.
    static let petClearance: CGFloat = 6

    /// Margin kept between the Bubble and the edges of the screen.
    static let screenMargin: CGFloat = 8

    private func origin(for size: NSSize, near petFrame: NSRect?) -> NSPoint {
        let screens = NSScreen.screens.map { (frame: $0.frame, visibleFrame: $0.visibleFrame) }
        guard let visible = Self.visibleFrame(nearest: petFrame, in: screens) else { return .zero }
        return Self.origin(for: size, near: petFrame, in: visible)
    }

    /// Which display's bounds the Bubble is clamped inside: the one the Pet is
    /// actually on. `NSScreen.main` means "screen holding the key window", and
    /// this app spends most of its life with no key window at all — so it would
    /// clamp a Bubble belonging to a Pet on the second display into the first
    /// display's bounds, dropping it on the wrong monitor.
    ///
    /// Falls back to the primary display, which is also the unanchored case.
    static func visibleFrame(
        nearest petFrame: NSRect?,
        in screens: [(frame: NSRect, visibleFrame: NSRect)]
    ) -> NSRect? {
        guard let petFrame else { return screens.first?.visibleFrame }
        // A Pet dragged across a boundary belongs to whichever display is
        // showing more of it.
        let overlapping = screens
            .map { (screen: $0, overlap: $0.frame.intersection(petFrame)) }
            .filter { !$0.overlap.isNull && !$0.overlap.isEmpty }
        let best = overlapping.max { $0.overlap.width * $0.overlap.height < $1.overlap.width * $1.overlap.height }
        return (best?.screen ?? screens.first)?.visibleFrame
    }

    /// The Bubble's bottom-left corner: centered over the Pet and clear of its
    /// head, then clamped inside `visible`. Pure, so the placement rules are
    /// testable without a screen.
    static func origin(for size: NSSize, near petFrame: NSRect?, in visible: NSRect) -> NSPoint {
        var origin: NSPoint = if let petFrame {
            NSPoint(x: petFrame.midX - size.width / 2, y: petFrame.maxY + petClearance)
        } else {
            NSPoint(x: visible.midX - size.width / 2, y: visible.minY + screenMargin)
        }
        origin.x = min(max(origin.x, visible.minX + screenMargin), visible.maxX - size.width - screenMargin)
        // Clamped from both ends: a Pet near the top of the screen would
        // otherwise push the Bubble up under the menu bar.
        origin.y = min(
            max(origin.y, visible.minY + screenMargin),
            visible.maxY - size.height - screenMargin
        )
        return origin
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel.overlay(size: .zero)
        // A Bubble is a label, not a target — clicks belong to whatever is
        // underneath it.
        panel.ignoresMouseEvents = true
        return panel
    }
}

/// The pixel bubble with normal text centered in its body (above the tail).
private struct MessageBubbleView: View {
    let text: String
    let bubble: NSImage
    let size: NSSize
    let bodyHeight: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            Image(nsImage: bubble)
                .interpolation(.none)
                .resizable()
                .frame(width: size.width, height: size.height)
            // Same font and line cap the bubble was measured with, or the
            // pixel frame drawn around this text would be the wrong size.
            Text(text)
                .font(Font(MessageBubbleController.font))
                .foregroundStyle(Color.black)
                .multilineTextAlignment(.center)
                .lineLimit(MessageBubbleController.maxLines)
                .frame(width: size.width - 20, height: bodyHeight)
        }
    }
}
