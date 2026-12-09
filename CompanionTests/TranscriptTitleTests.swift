import Foundation
import Testing
@testable import Companion

struct TranscriptTitleTests {
    private func write(_ lines: [String]) throws -> String {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("transcript-title-test-\(UUID().uuidString).jsonl")
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url.path
    }

    @Test func lastTitleWins() throws {
        let path = try write([
            #"{"type":"user","message":"hi"}"#,
            #"{"type":"ai-title","aiTitle":"Early topic","sessionId":"x"}"#,
            #"{"type":"assistant","message":"…"}"#,
            #"{"type":"ai-title","aiTitle":"Rogue status bubbles","sessionId":"x"}"#,
            #"{"type":"assistant","message":"…"}"#,
        ])
        #expect(TranscriptTitle.title(atTranscriptPath: path) == "Rogue status bubbles")
    }

    @Test func longTitlesAreTruncated() throws {
        let long = String(repeating: "a very long topic ", count: 10)
        let path = try write([#"{"type":"ai-title","aiTitle":"\#(long)","sessionId":"x"}"#])
        let title = try #require(TranscriptTitle.title(atTranscriptPath: path))
        #expect(title.count <= BubbleText.labelMaxLength)
        #expect(title.hasSuffix("…"))
    }

    @Test func missingTitlesAndFilesReturnNil() throws {
        let path = try write([#"{"type":"user","message":"no titles here"}"#])
        #expect(TranscriptTitle.title(atTranscriptPath: path) == nil)
        #expect(TranscriptTitle.title(atTranscriptPath: "/nonexistent/nope.jsonl") == nil)
        #expect(TranscriptTitle.title(atTranscriptPath: nil) == nil)
    }
}
