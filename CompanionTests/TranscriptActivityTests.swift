import Foundation
import Testing
@testable import Companion

struct TranscriptActivityTests {
    /// One transcript line, in the shape Claude Code writes.
    private func assistant(_ blocks: String...) -> String {
        #"{"type":"assistant","message":{"content":[\#(blocks.joined(separator: ","))]}}"#
    }

    private func tool(_ name: String, _ input: String) -> String {
        #"{"type":"tool_use","name":"\#(name)","input":\#(input)}"#
    }

    private func text(_ body: String) -> String {
        #"{"type":"text","text":"\#(body)"}"#
    }

    private func tail(_ lines: String...) throws -> Data {
        try #require(lines.joined(separator: "\n").data(using: .utf8))
    }

    @Test func readsTheMostRecentToolCallAndMessage() throws {
        let data = try tail(
            assistant(text("Starting the review now.")),
            assistant(tool("Bash", #"{"command":"git push origin trunk","description":"Push"}"#))
        )
        let activity = try #require(TranscriptActivity.read(tail: data))
        #expect(activity.tool == "run: git push origin trunk")
        #expect(activity.message == "Starting the review now")
    }

    @Test func laterBlocksInOneEntryWinOverEarlierOnes() throws {
        let data = try tail(
            assistant(
                tool("Read", #"{"file_path":"/tmp/Old.swift"}"#),
                tool("Edit", #"{"file_path":"/Users/me/Sync/EntryStore.swift"}"#)
            )
        )
        let activity = try #require(TranscriptActivity.read(tail: data))
        #expect(activity.tool == "edit: EntryStore.swift")
    }

    @Test func nonAssistantAndTruncatedLinesAreSkipped() throws {
        // A tail slice usually starts mid-record; that leading fragment and
        // any non-assistant entries must not derail the scan.
        let data = try tail(
            #"pe":"assistant","message":{"conte"#,
            #"{"type":"user","message":{"content":[{"type":"text","text":"do it"}]}}"#,
            assistant(text("All done."))
        )
        let activity = try #require(TranscriptActivity.read(tail: data))
        #expect(activity.message == "All done")
        #expect(activity.tool == nil)
    }

    @Test func returnsNilWhenTheTailHasNothingToSay() throws {
        #expect(TranscriptActivity.read(tail: try tail("not json", #"{"type":"user"}"#)) == nil)
        #expect(TranscriptActivity.read(tail: Data()) == nil)
        #expect(TranscriptActivity.read(atTranscriptPath: nil) == nil)
        #expect(TranscriptActivity.read(atTranscriptPath: "/nope/missing.jsonl") == nil)
    }

    @Test func toolInputTolerantOfNonStringValues() throws {
        // Tool inputs are free-form; a numeric or object value on a key we
        // read must not fail the whole decode.
        let data = try tail(assistant(tool("Read", #"{"file_path":"/a/B.swift","limit":40,"extra":{"x":1}}"#)))
        let activity = try #require(TranscriptActivity.read(tail: data))
        #expect(activity.tool == "read: B.swift")
    }

    @Test func toolsWithoutAKnownArgumentFallBackToTheirName() {
        #expect(TranscriptActivity.phrase(tool: "WebSearch", input: nil) == "use WebSearch")
    }

    @Test func toolPhrasesNameWhatTheCallActsOn() {
        let bash = TranscriptActivity.ToolInput.fixture(command: "swift build")
        #expect(TranscriptActivity.phrase(tool: "Bash", input: bash) == "run: swift build")

        let grep = TranscriptActivity.ToolInput.fixture(pattern: "TODO")
        #expect(TranscriptActivity.phrase(tool: "Grep", input: grep) == "grep: TODO")

        let skill = TranscriptActivity.ToolInput.fixture(skill: "code-review")
        #expect(TranscriptActivity.phrase(tool: "Skill", input: skill) == "skill: /code-review")
    }

    @Test func firstSentenceTakesTheHeadlineAndCollapsesWhitespace() {
        #expect(TranscriptActivity.firstSentence("Fixed the crash.  Then refactored.") == "Fixed the crash")
        #expect(TranscriptActivity.firstSentence("Reviewed\n  the   PR") == "Reviewed the PR")
        #expect(TranscriptActivity.firstSentence("   ") == nil)
    }

    @Test func shortLeadingFragmentsDoNotBecomeTheWholeMessage() {
        // "Done." alone is fine, but a stub like "OK." followed by the real
        // content should not truncate to the stub.
        #expect(TranscriptActivity.firstSentence("OK. I rewrote the exporter to stream rows.")
            == "OK. I rewrote the exporter to stream rows")
    }

    @Test func longValuesAreTruncatedToBubbleSize() {
        let long = String(repeating: "a", count: BubbleText.maxLength + 20)
        let truncated = BubbleText.truncated(long)
        #expect(truncated.count == BubbleText.maxLength)
        #expect(truncated.hasSuffix("…"))
    }

    @Test func markdownIsStrippedBeforeItReachesABubble() {
        // A Bubble renders plain text, so syntax arrives as literal noise.
        #expect(TranscriptActivity.firstSentence("**Done** — see `Foo.swift` for the fix.")
            == "Done — see Foo.swift for the fix")
        #expect(TranscriptActivity.firstSentence("Opened [the PR](https://example.com/pr/12) for review.")
            == "Opened the PR for review")
        #expect(TranscriptActivity.firstSentence("## Summary\n- Rewrote the exporter to stream rows.")
            == "Summary Rewrote the exporter to stream rows")
        #expect(TranscriptActivity.firstSentence("~~Reverted~~ the migration and re-ran it.")
            == "Reverted the migration and re-ran it")
    }

    @Test func identifiersSurviveMarkdownStripping() {
        // Underscores and lone asterisks belong to code far more often than to
        // emphasis, so they are left where they are.
        #expect(TranscriptActivity.strippingMarkdown("file_path stays intact") == "file_path stays intact")
        #expect(TranscriptActivity.strippingMarkdown("count a*b pairs") == "count a*b pairs")
    }

    @Test func truncationPrefersAWordBoundary() {
        // A word boundary near the limit wins, so the bubble doesn't end
        // mid-word the way a hard cut would.
        let sentence = "It's the standard macOS paste without bringing the formatting across"
        #expect(BubbleText.truncated(sentence) == "It's the standard macOS paste without bringing the…")

        // A boundary too far back would waste the bubble, so the hard cut stands.
        let unbroken = "Fixed " + String(repeating: "x", count: BubbleText.maxLength)
        #expect(BubbleText.truncated(unbroken).hasSuffix("xxx…"))
    }
}

private extension TranscriptActivity.ToolInput {
    static func fixture(
        command: String? = nil,
        filePath: String? = nil,
        pattern: String? = nil,
        description: String? = nil,
        skill: String? = nil
    ) -> Self? {
        Self(
            command: command,
            filePath: filePath,
            pattern: pattern,
            description: description,
            skill: skill
        )
    }
}
