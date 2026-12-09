import Foundation

/// Extracts the auto-generated topic title (the transcript's "ai-title"
/// entries) from a Claude Code session transcript, so Bubbles can say what a
/// session is *about* rather than where it ran. The file is memory-mapped and
/// searched backwards — the most recent title wins.
enum TranscriptTitle {
    private struct Line: Decodable {
        let aiTitle: String
    }

    static func title(atTranscriptPath path: String?) -> String? {
        guard
            let path, !path.isEmpty,
            let data = try? Data(contentsOf: URL(filePath: path), options: .mappedIfSafe),
            let marker = "\"type\":\"ai-title\"".data(using: .utf8),
            let match = data.range(of: marker, options: .backwards)
        else { return nil }

        let newline = UInt8(ascii: "\n")
        let lineStart = data[..<match.lowerBound].lastIndex(of: newline).map { data.index(after: $0) }
            ?? data.startIndex
        let lineEnd = data[match.upperBound...].firstIndex(of: newline) ?? data.endIndex
        guard let line = try? JSONDecoder().decode(Line.self, from: data[lineStart..<lineEnd]) else { return nil }

        return BubbleText.label(line.aiTitle)
    }
}
