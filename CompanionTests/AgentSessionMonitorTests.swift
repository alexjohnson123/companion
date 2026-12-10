import Foundation
import Testing
@testable import Companion

struct AgentSessionMonitorTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func session(_ state: AgentSession.State, age: TimeInterval = 0) -> AgentSession {
        AgentSession(state: state, label: "repo", timestamp: now.timeIntervalSince1970 - age)
    }

    @Test func waitingWinsOverWorking() {
        let activity = AgentSessionMonitor.aggregate(
            [session(.working), session(.waiting), session(.waiting), session(.idle)],
            now: now
        )
        #expect(activity == .waiting(count: 2))
    }

    @Test func workingWhenNobodyWaits() {
        let activity = AgentSessionMonitor.aggregate(
            [session(.working), session(.idle)],
            now: now
        )
        #expect(activity == .working(count: 1))
    }

    @Test func quietWhenAllIdleOrEmpty() {
        #expect(AgentSessionMonitor.aggregate([], now: now) == .quiet)
        #expect(AgentSessionMonitor.aggregate([session(.idle)], now: now) == .quiet)
    }

    @Test func deadSessionsAreIgnored() {
        let activity = AgentSessionMonitor.aggregate(
            [session(.waiting, age: AgentSessionMonitor.sessionTimeToLive + 1)],
            now: now
        )
        #expect(activity == .quiet)
    }

    @Test func messagesAnnounceNewlyWaitingAndFreshlyFinishedSessions() {
        let previous = [
            "a": session(.working),
            "b": session(.working),
            "c": session(.idle),
            "d": session(.waiting),
        ]
        let current = [
            "a": session(.waiting), // became blocked on the user
            "b": session(.idle),    // finished its turn
            "c": session(.idle),    // unchanged
            "d": session(.waiting), // still waiting — already announced
        ]
        let messages = AgentSessionMonitor.messages(from: previous, to: current, activityResolver: { _ in nil })
        #expect(messages == ["repo ready", "repo — needs you"])
    }

    @Test func eachMessageSaysWhatKindOfNewsItIs() {
        // A finished task earns the Pet a treat; a session asking for
        // something does not. The text alone can't be relied on to tell them
        // apart, since both carry whatever the session last said.
        let events = AgentSessionMonitor.events(
            from: ["a": session(.working), "b": session(.working)],
            to: ["a": session(.waiting), "b": session(.idle)],
            activityResolver: { _ in nil }
        )
        #expect(events == [
            AgentMessage(text: "repo ready", kind: .finished),
            AgentMessage(text: "repo — needs you", kind: .waiting),
        ])
    }

    @Test func labelChainPrefersCmuxThenTranscriptThenFolder() {
        var subject = session(.idle)
        subject.workspace = "ws-1"
        subject.transcriptPath = "/tmp/whatever.jsonl"

        #expect(AgentSessionMonitor.label(
            for: subject,
            workspaceTitle: { _ in "Fixing PDF export bug" },
            transcriptTitle: { _ in "Transcript topic" }
        ) == "Fixing PDF export bug")

        #expect(AgentSessionMonitor.label(
            for: subject,
            workspaceTitle: { _ in nil },
            transcriptTitle: { _ in "Transcript topic" }
        ) == "Transcript topic")

        #expect(AgentSessionMonitor.label(
            for: subject,
            workspaceTitle: { _ in nil },
            transcriptTitle: { _ in nil }
        ) == "repo")
    }

    @Test func messagesUseTheResolvedLabel() {
        let messages = AgentSessionMonitor.messages(
            from: ["a": session(.working)],
            to: ["a": session(.idle)],
            labelResolver: { _ in "Day One collections bug tickets" },
            activityResolver: { _ in nil }
        )
        #expect(messages == ["Day One collections bug tickets ready"])
    }

    @Test func waitingPhraseCompressesTheNotificationMessage() {
        #expect(AgentSessionMonitor.waitingPhrase(from: "Claude needs your permission to use Bash") == "wants to use Bash")
        #expect(AgentSessionMonitor.waitingPhrase(from: "Claude is waiting for your input") == "needs you")
        #expect(AgentSessionMonitor.waitingPhrase(from: nil) == "needs you")
    }

    @Test func newAndDepartedSessionsStayQuiet() {
        // A brand-new working session and a removed one say nothing; a session
        // that appears already-idle (SessionStart) says nothing either.
        #expect(AgentSessionMonitor.messages(
            from: ["gone": session(.working)],
            to: ["fresh": session(.idle)],
            activityResolver: { _ in nil }
        ).isEmpty)
        #expect(AgentSessionMonitor.messages(
            from: [:],
            to: ["fresh": session(.working)],
            activityResolver: { _ in nil }
        ).isEmpty)
    }

    @Test func nonDefaultAgentsAreNamedInTheLabel() {
        var codex = session(.idle)
        codex.agent = "Codex"
        #expect(AgentSessionMonitor.label(
            for: codex,
            workspaceTitle: { _ in nil },
            transcriptTitle: { _ in nil }
        ) == "repo (Codex)")

        var claude = session(.idle)
        claude.agent = "Claude"
        #expect(AgentSessionMonitor.label(
            for: claude,
            workspaceTitle: { _ in nil },
            transcriptTitle: { _ in nil }
        ) == "repo")
    }

    @Test func waitingSaysWhatTheSessionIsBlockedOn() {
        var subject = session(.waiting)
        subject.message = "Claude is waiting for your input"

        // The transcript's actual pending call beats the generic hook text.
        #expect(AgentSessionMonitor.waitingPhrase(
            for: subject,
            activity: TranscriptActivity(tool: "run: git push origin", message: nil)
        ) == "wants to run: git push origin")

        // With no transcript yet, the hook's tool name is the next best thing.
        subject.toolName = "Bash"
        #expect(AgentSessionMonitor.waitingPhrase(for: subject, activity: nil) == "wants to use Bash")

        subject.toolName = nil
        #expect(AgentSessionMonitor.waitingPhrase(for: subject, activity: nil) == "needs you")
    }

    @Test func finishedSessionsReportWhatTheyDid() {
        var subject = session(.idle)

        // Codex supplies its closing message directly on the hook payload.
        subject.summary = "Fixed the sync bug in EntryStore. Tests pass."
        #expect(AgentSessionMonitor.finishedPhrase(for: subject, activity: nil) == "Fixed the sync bug in EntryStore")

        // Claude's equivalent comes from the transcript.
        subject.summary = nil
        #expect(AgentSessionMonitor.finishedPhrase(
            for: subject,
            activity: TranscriptActivity(tool: nil, message: "Reviewed the PR")
        ) == "Reviewed the PR")

        // Nothing to say means the Bubble falls back to a plain "ready".
        #expect(AgentSessionMonitor.finishedPhrase(for: subject, activity: nil) == nil)
    }

    @Test func finishedMessageIsAppendedToTheLabel() {
        var done = session(.idle)
        done.summary = "Renamed the export column."
        let messages = AgentSessionMonitor.messages(
            from: ["a": session(.working)],
            to: ["a": done],
            activityResolver: { _ in nil }
        )
        #expect(messages == ["repo — Renamed the export column"])
    }

    @Test func sessionFilesFromTheHookScriptDecode() throws {
        let json = Data(#"""
        {"state": "waiting", "label": "companion", "agent": "Codex", "toolName": "Bash",
         "summary": "Done.", "timestamp": 1753000000.12}
        """#.utf8)
        let decoded = try JSONDecoder().decode(AgentSession.self, from: json)
        #expect(decoded.state == .waiting)
        #expect(decoded.label == "companion")
        #expect(decoded.agent == "Codex")
        #expect(decoded.toolName == "Bash")
        #expect(decoded.summary == "Done.")
    }

    // MARK: - Dead sessions

    private func spool(_ files: [String: String]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("spool-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (name, json) in files {
            try Data(json.utf8).write(to: directory.appendingPathComponent("\(name).json"))
        }
        return directory
    }

    private func remaining(in directory: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: directory.path))
    }

    @MainActor
    @Test func aSessionWhoseAgentHasExitedIsRemoved() throws {
        let stamp = Int(now.timeIntervalSince1970)
        let directory = try spool([
            "closed": #"{"state":"waiting","label":"a","timestamp":\#(stamp),"pid":111}"#,
            "running": #"{"state":"working","label":"b","timestamp":\#(stamp),"pid":222}"#,
        ])
        let monitor = AgentSessionMonitor(directory: directory, now: { now }, isAlive: { $0 == 222 })
        monitor.refresh()
        #expect(monitor.status == .working(count: 1), "a closed terminal kept the Pet waiting")
        #expect(try remaining(in: directory) == ["running.json"])
    }

    @MainActor
    @Test func anExpiredSessionIsRemoved() throws {
        let old = Int(now.timeIntervalSince1970 - AgentSessionMonitor.sessionTimeToLive - 1)
        let directory = try spool(["stale": #"{"state":"waiting","label":"a","timestamp":\#(old)}"#])
        let monitor = AgentSessionMonitor(directory: directory, now: { now }, isAlive: { _ in true })
        monitor.refresh()
        #expect(monitor.status == .quiet)
        #expect(try remaining(in: directory).isEmpty)
    }

    @MainActor
    @Test func aSessionWithoutAPidIsKept() throws {
        // Files from before the hook recorded a pid, or where it couldn't find
        // one, expire by age alone.
        let stamp = Int(now.timeIntervalSince1970)
        let directory = try spool(["old-hook": #"{"state":"working","label":"a","timestamp":\#(stamp)}"#])
        let monitor = AgentSessionMonitor(directory: directory, now: { now }, isAlive: { _ in false })
        monitor.refresh()
        #expect(monitor.status == .working(count: 1))
    }

    @Test func thisProcessIsAlive() {
        #expect(AgentSessionMonitor.processIsAlive(getpid()))
    }

    // MARK: - The real hook script

    /// Runs Scripts/rogue-event.sh as an agent would, against a throwaway
    /// home, and returns that home's spool.
    private func runHook(_ state: String, payload: String) throws -> URL {
        let script = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Scripts/rogue-event.sh")
        let home = FileManager.default.temporaryDirectory.appending(path: "hook-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(filePath: "/bin/bash")
        process.arguments = [script.path, state]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        process.standardInput = input
        try process.run()
        input.fileHandleForWriting.write(Data(payload.utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0, "the hook must never fail the agent")
        return home.appending(path: ".companion/sessions")
    }

    @Test func theHookScriptWritesAFileTheAppCanRead() throws {
        let payload = #"""
        {"session_id": "../../etc/x y", "cwd": "/tmp/my \"odd\" project",
         "message": "Claude needs your permission to use Bash\nline two",
         "tool_name": "Bash"}
        """#
        let spool = try runHook("waiting", payload: payload)
        let files = try FileManager.default.contentsOfDirectory(atPath: spool.path)
        // The id can only ever name a file inside the spool, and nothing
        // half-written is left beside it.
        #expect(files == ["....etcxy.json"])
        let data = try Data(contentsOf: spool.appending(path: "....etcxy.json"))
        let session = try JSONDecoder().decode(AgentSession.self, from: data)
        #expect(session.state == .waiting)
        #expect(session.label == "my \"odd\" project")
        #expect(session.message == "Claude needs your permission to use Bash\nline two")
        #expect(session.toolName == "Bash")
        #expect(session.agent == "Claude")
        #expect(session.pid != nil, "the hook didn't record the agent's process")
    }

    @Test func theHookScriptIgnoresASessionWithoutAnID() throws {
        let spool = try runHook("working", payload: #"{"cwd": "/tmp"}"#)
        let left = try FileManager.default.contentsOfDirectory(atPath: spool.path)
        #expect(left.isEmpty)
    }

    @Test func theHookScriptRemovesAnEndedSession() throws {
        let spool = try runHook("working", payload: #"{"session_id": "s1"}"#)
        #expect(FileManager.default.fileExists(atPath: spool.appending(path: "s1.json").path))
        let home = spool.deletingLastPathComponent().deletingLastPathComponent()
        let script = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Scripts/rogue-event.sh")
        let process = Process()
        process.executableURL = URL(filePath: "/bin/bash")
        process.arguments = [script.path, "end"]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        process.standardInput = input
        try process.run()
        input.fileHandleForWriting.write(Data(#"{"session_id": "s1"}"#.utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        #expect(!FileManager.default.fileExists(atPath: spool.appending(path: "s1.json").path))
    }
}
