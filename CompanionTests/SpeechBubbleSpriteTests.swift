import Testing
@testable import Companion

struct SpeechBubbleSpriteTests {
    @Test func bubbleMapIsWellFormed() {
        let map = SpeechBubbleSprite.map(columns: 20, rows: 6, tailColumn: 9)

        #expect(map.count == 6 + SpeechBubbleSprite.tailRows)
        #expect(map.allSatisfy { $0.count == 20 })

        // Notched corners, pixel-art style.
        #expect(map[0].first == "." && map[0].last == ".")

        // Bordered fill rows.
        #expect(map[1].hasPrefix("D") && map[1].hasSuffix("D"))
        #expect(map[1].dropFirst().dropLast().allSatisfy { $0 == "W" })

        // The fill flows through the bottom border gap down to a 1-pixel tip.
        #expect(Array(map[5])[9] == "W")
        #expect(Array(map[6])[9] == "W")
        #expect(Array(map[7])[9] == "D")

        // Every non-transparent character is drawable.
        let unknown = map.joined().filter { $0 != "." && SpeechBubbleSprite.palette[$0] == nil }
        #expect(unknown.isEmpty)
    }

    @Test func tinyRequestsAreClampedToADrawableBubble() {
        let map = SpeechBubbleSprite.map(columns: 2, rows: 1, tailColumn: 0)
        #expect(map.count >= 4 + SpeechBubbleSprite.tailRows)
        #expect(map.allSatisfy { $0.count >= 10 })
        #expect(map.joined().contains("W"))
    }
}
