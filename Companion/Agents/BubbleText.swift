import Foundation

/// Shaping rules for the short lines that go into a Bubble.
///
/// One owner, so the two halves of a Bubble line — the session's label and the
/// phrase describing what it is doing — are never cut by two different
/// policies. Every producer of Bubble text goes through here.
enum BubbleText {
    /// Cap for a phrase: what a session is doing, which is the longer half.
    static let maxLength = 56

    /// Cap for a label: which session it is, which is only ever a prefix.
    static let labelMaxLength = 48

    /// Trims, rejects blank, and truncates — the shape every Bubble label goes
    /// through before it reaches a Bubble.
    static func label(_ text: String?, maxLength: Int = labelMaxLength) -> String? {
        guard
            let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
            !trimmed.isEmpty
        else { return nil }
        return truncated(trimmed, maxLength: maxLength)
    }

    /// Cuts on a word boundary where one is close to the limit — a Bubble
    /// ending mid-word reads like a glitch rather than an abbreviation.
    static func truncated(_ text: String, maxLength: Int = maxLength) -> String {
        guard text.count > maxLength else { return text }
        let clipped = text.prefix(maxLength - 1)
        if let lastSpace = clipped.lastIndex(of: " "), clipped.distance(from: lastSpace, to: clipped.endIndex) < 12 {
            return clipped[clipped.startIndex..<lastSpace] + "…"
        }
        return clipped + "…"
    }
}
