import Foundation

/// The Pet's speech bubble, drawn in a chunky pixel style:
/// 'D' outline (a dark brown), 'W' white fill, '.' transparent.
/// The bubble body scales to fit its text; a two-row tail points down at the
/// Pet so the bubble reads as part of him.
enum SpeechBubbleSprite {
    /// Rows appended below the body for the tail.
    static let tailRows = 2

    /// Smallest drawable body: enough for two border columns, a tail, and a
    /// fill row. Callers sizing a panel must apply the same floor.
    static let minColumns = 10
    static let minRows = 4

    static let palette: [Character: RGBA] = [
        "D": RGBA(0x7A4A00),
        "W": RGBA(0xFFFFFF),
    ]

    /// Builds the bubble map. `columns` × `rows` is the bubble body including
    /// its one-pixel border (clamped to a drawable minimum); the tail hangs
    /// from `tailColumn`, with the fill flowing through a gap in the bottom
    /// border down to a one-pixel tip.
    static func map(columns: Int, rows: Int, tailColumn: Int) -> [String] {
        let columns = max(columns, minColumns)
        let rows = max(rows, minRows)
        let tail = min(max(tailColumn, 2), columns - 4)

        var result: [[Character]] = []

        // Top border with notched corners.
        var top = Array(repeating: Character("."), count: columns)
        for x in 1..<(columns - 1) { top[x] = "D" }
        result.append(top)

        for _ in 1..<(rows - 1) {
            var row = Array(repeating: Character("W"), count: columns)
            row[0] = "D"
            row[columns - 1] = "D"
            result.append(row)
        }

        // Bottom border with a fill gap where the tail joins the body.
        var bottom = Array(repeating: Character("."), count: columns)
        for x in 1..<(columns - 1) { bottom[x] = "D" }
        bottom[tail] = "W"
        bottom[tail + 1] = "W"
        result.append(bottom)

        var narrowing = Array(repeating: Character("."), count: columns)
        narrowing[tail - 1] = "D"
        narrowing[tail] = "W"
        narrowing[tail + 1] = "D"
        result.append(narrowing)

        var tip = Array(repeating: Character("."), count: columns)
        tip[tail] = "D"
        result.append(tip)

        return result.map { String($0) }
    }
}
