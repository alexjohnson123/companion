import Foundation

/// What a session is doing right now, read from the tail of its transcript:
/// the tool the agent most recently reached for, and the last thing it said.
///
/// Bubbles pair this with the session title so a glance answers "why do I
/// care", not just "which session".
struct TranscriptActivity: Equatable, Sendable {
    /// The most recent tool call, already phrased for a Bubble
    /// ("run: git push origin").
    var tool: String?
    /// The first sentence of the most recent thing the agent said.
    var message: String?

    /// Only the tail of a transcript is scanned — enough to cover the current
    /// turn without paying for a long session's whole history.
    static let scanWindow = 256 * 1024


    static func read(atTranscriptPath path: String?) -> TranscriptActivity? {
        guard
            let path, !path.isEmpty,
            let data = try? Data(contentsOf: URL(filePath: path), options: .mappedIfSafe)
        else { return nil }
        return read(tail: data.suffix(scanWindow))
    }

    /// Walks the lines backwards, keeping the first tool call and the first
    /// spoken text it meets. They can come from different turns: the agent
    /// often speaks, then runs several tools before blocking on one.
    static func read(tail: Data) -> TranscriptActivity? {
        var result = TranscriptActivity()
        let decoder = JSONDecoder()

        // The first line of a tail slice is usually cut mid-record; it simply
        // fails to decode and is skipped like any other non-assistant line.
        for line in tail.split(separator: UInt8(ascii: "\n")).reversed() {
            guard
                let entry = try? decoder.decode(AssistantLine.self, from: line),
                entry.type == "assistant"
            else { continue }

            // Within one entry, later blocks are more recent.
            for block in entry.message.content.reversed() {
                switch block.type {
                case "tool_use" where result.tool == nil:
                    result.tool = block.name.map { phrase(tool: $0, input: block.input) }
                case "text" where result.message == nil:
                    result.message = block.text.flatMap(firstSentence)
                default:
                    break
                }
            }
            if result.tool != nil, result.message != nil { break }
        }

        return result == TranscriptActivity() ? nil : result
    }

    /// Names the tool the way a person would say it, preferring the argument
    /// that identifies *which* thing over the tool's own name.
    static func phrase(tool name: String, input: ToolInput?) -> String {
        let detail: String? = switch name {
        case "Bash": input?.command
        case "Read", "Edit", "Write", "NotebookEdit": input?.filePath.map { URL(filePath: $0).lastPathComponent }
        case "Grep", "Glob": input?.pattern
        case "Skill": input?.skill.map { "/\($0)" }
        case "Task", "Agent": input?.description
        default: nil
        }
        guard let detail = detail?.trimmingCharacters(in: .whitespacesAndNewlines), !detail.isEmpty else {
            return "use \(name)"
        }
        let verb = name == "Bash" ? "run" : name.lowercased()
        return BubbleText.truncated("\(verb): \(collapsingWhitespace(detail))")
    }

    /// A sentence shorter than this is treated as a lead-in ("OK.", "Done.")
    /// rather than the point, and the scan continues past it.
    static let minSentenceLength = 12

    /// The headline sentence of a message: agents open with the conclusion, so
    /// the first substantial sentence usually carries it.
    static func firstSentence(_ text: String) -> String? {
        let trimmed = collapsingWhitespace(strippingMarkdown(text))
        guard !trimmed.isEmpty else { return nil }

        // Break on sentence-ending punctuation followed by a space or the end
        // of the text, so "e.g. foo" and version numbers don't split the line.
        var searchStart = trimmed.startIndex
        while let punctuation = trimmed.range(
            of: #"[.!?](\s|$)"#,
            options: .regularExpression,
            range: searchStart..<trimmed.endIndex
        ) {
            let sentence = String(trimmed[trimmed.startIndex..<punctuation.lowerBound])
            // Accept a short sentence only when nothing follows it anyway.
            if sentence.count >= minSentenceLength || punctuation.upperBound >= trimmed.endIndex {
                return BubbleText.truncated(sentence)
            }
            searchStart = punctuation.upperBound
        }
        return BubbleText.truncated(trimmed)
    }

    static func collapsingWhitespace(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Drops the Markdown agents write in. A Bubble renders plain text, so the
    /// syntax arrives as literal noise — "**Done** — see `Foo.swift`" has to
    /// read as "Done — see Foo.swift" to be worth the space it takes.
    ///
    /// Runs before whitespace is collapsed: the block markers are line-anchored.
    /// Single `*` and `_` are left alone — inline emphasis is rare in agent
    /// prose next to the identifiers they'd corrupt (`file_path`, `a*b`).
    static func strippingMarkdown(_ text: String) -> String {
        var result = text
        // A link's text is the part that fits; the URL never does.
        result = result.replacingOccurrences(
            of: #"\[([^\]\n]*)\]\([^)\n]*\)"#,
            with: "$1",
            options: .regularExpression
        )
        // Line-leading block markers: headings, quotes, bullets, numbered items.
        result = result.replacingOccurrences(
            of: #"(?m)^[ \t]*(?:[#>]+[ \t]+|[-*+][ \t]+|\d+\.[ \t]+)"#,
            with: "",
            options: .regularExpression
        )
        // Paired delimiters — the markers only, keeping what they wrapped.
        return result.replacingOccurrences(
            of: #"(?:\*\*|~~|`+)"#,
            with: "",
            options: .regularExpression
        )
    }


    // MARK: - Transcript shape

    /// The subset of a transcript's assistant entry the Bubble needs.
    private struct AssistantLine: Decodable {
        struct Message: Decodable {
            let content: [Block]
        }

        struct Block: Decodable {
            let type: String
            let text: String?
            let name: String?
            let input: ToolInput?
        }

        let type: String
        let message: Message
    }

    /// The identifying arguments of a tool call.
    struct ToolInput: Decodable, Equatable, Sendable {
        let command: String?
        let filePath: String?
        let pattern: String?
        let description: String?
        let skill: String?

        fileprivate enum CodingKeys: String, CodingKey {
            case command
            case filePath = "file_path"
            case pattern
            case description
            case skill
        }
    }
}

// Declared in an extension so the memberwise initializer survives — which is
// what lets tests build a fixture directly instead of through JSON.
extension TranscriptActivity.ToolInput {
    /// Every field is read defensively: tool inputs are free-form, so a key
    /// that exists with a non-string value must not fail the whole decode.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            command: try? container.decodeIfPresent(String.self, forKey: .command),
            filePath: try? container.decodeIfPresent(String.self, forKey: .filePath),
            pattern: try? container.decodeIfPresent(String.self, forKey: .pattern),
            description: try? container.decodeIfPresent(String.self, forKey: .description),
            skill: try? container.decodeIfPresent(String.self, forKey: .skill)
        )
    }
}
