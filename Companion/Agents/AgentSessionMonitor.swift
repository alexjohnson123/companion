import Foundation
import Observation

/// One Claude Code / Codex session as reported by its hooks: a JSON file per
/// session in the spool directory, overwritten on every state change.
struct AgentSession: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable {
        case working
        case waiting
        case idle
    }

    let state: State
    let label: String
    /// Unix epoch seconds of the last hook event; used to expire dead sessions.
    let timestamp: TimeInterval
    /// Path to the session transcript, when the hook provided one — a
    /// fallback source for topic-style Bubble labels.
    var transcriptPath: String?
    /// The notification text for waiting sessions ("Claude needs your
    /// permission to use Bash"), when the hook provided one.
    var message: String?
    /// The cmux workspace the session runs in (`CMUX_WORKSPACE_ID`), when
    /// present — the preferred source for Bubble labels.
    var workspace: String?
    /// The tool a waiting session is blocked on, when the hook named one.
    var toolName: String?
    /// The agent's closing message, when the hook supplied one — Codex sends
    /// it on Stop; Claude's equivalent is read from the transcript instead.
    var summary: String?
    /// Which agent reported this session ("Claude", "Codex").
    var agent: String?
    /// The agent's process, when the hook found it. A session whose process
    /// has exited is over even if no SessionEnd arrived, as when its terminal
    /// was closed.
    var pid: Int32?
}

/// One line worth a Bubble, and what kind of news it is.
struct AgentMessage: Equatable, Sendable {
    enum Kind: Sendable {
        /// A session is blocked on the user.
        case waiting
        /// A session finished what it was doing.
        case finished
    }

    let text: String
    let kind: Kind
}

/// The aggregate Status across all live Agent Sessions. `waiting` wins over
/// `working`: a session blocked on the user is always the headline.
enum AgentStatus: Equatable, Sendable {
    case quiet
    case working(count: Int)
    case waiting(count: Int)

    /// The one line that names the Status, shared by the status-item menu and
    /// the control window so they can never disagree.
    var summary: String {
        switch self {
        case .quiet: "No sessions running"
        case .working(let count): "\(count) session\(count == 1 ? "" : "s") working"
        case .waiting(let count): "\(count) session\(count == 1 ? "" : "s") waiting for you"
        }
    }
}

/// Watches the hook spool directory (`~/.companion/sessions/`) and folds
/// the session files into one `AgentStatus` for the composition root.
@MainActor
@Observable
final class AgentSessionMonitor {
    nonisolated static let defaultDirectory = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent(".companion/sessions", isDirectory: true)

    /// Sessions with no hook event for this long are considered dead.
    nonisolated static let sessionTimeToLive: TimeInterval = 8 * 3600

    private(set) var status: AgentStatus = .quiet

    /// Called with a short user-facing line ("DayOne-Apple ready") whenever a
    /// session transition is worth telling the user about.
    var onMessage: ((AgentMessage) -> Void)?

    /// Called whenever the aggregate Status changes. The Pet's Behavior is
    /// derived from this, so it fires on the first scan too.
    var onStatusChange: ((AgentStatus) -> Void)?

    private let directory: URL
    private let now: () -> Date
    private let isAlive: (Int32) -> Bool
    private var source: (any DispatchSourceFileSystemObject)?
    private var refreshLoop: Task<Void, Never>?
    private var sessionsByID: [String: AgentSession] = [:]
    private var hasLoadedOnce = false

    init(
        directory: URL = AgentSessionMonitor.defaultDirectory,
        now: @escaping () -> Date = { Date() },
        isAlive: @escaping (Int32) -> Bool = AgentSessionMonitor.processIsAlive
    ) {
        self.directory = directory
        self.now = now
        self.isAlive = isAlive
    }

    /// True while `pid` names a running process. EPERM means it exists but
    /// belongs to someone else, which still counts as running.
    nonisolated static func processIsAlive(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno == EPERM
    }

    /// A session that is over without having said so: silent for longer than
    /// the time-to-live, or its agent's process has exited.
    private func isDead(_ session: AgentSession) -> Bool {
        if now().timeIntervalSince1970 - session.timestamp >= Self.sessionTimeToLive { return true }
        if let pid = session.pid, !isAlive(pid) { return true }
        return false
    }

    func start() {
        guard source == nil else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let descriptor = open(directory.path, O_EVTONLY)
        if descriptor >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor,
                eventMask: [.write],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.refresh() }
            }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            self.source = source
        }

        // File events don't fire when a session ages past the TTL or its
        // agent exits, so re-evaluate periodically as well.
        refreshLoop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                self?.refresh()
            }
        }
        refresh()
    }

    func stop() {
        source?.cancel()
        source = nil
        refreshLoop?.cancel()
        refreshLoop = nil
    }

    func refresh() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var sessions: [String: AgentSession] = [:]
        let decoder = JSONDecoder()
        for url in files where url.pathExtension == "json" {
            guard
                let data = try? Data(contentsOf: url),
                let session = try? decoder.decode(AgentSession.self, from: data)
            else {
                // A session the app can't read is a session the Pet will never
                // reflect — the hook looks like it is working from the outside.
                Log.agents.error("unreadable session file: \(url.lastPathComponent, privacy: .public)")
                continue
            }
            // Removed rather than skipped, or the spool fills with every
            // session that ever ended without a SessionEnd.
            if isDead(session) {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            sessions[url.deletingPathExtension().lastPathComponent] = session
        }

        let previous = sessionsByID
        sessionsByID = sessions

        let newStatus = Self.aggregate(Array(sessions.values), now: now())
        if newStatus != status || !hasLoadedOnce {
            status = newStatus
            onStatusChange?(newStatus)
        }

        // Suppress transition messages on the first scan — everything looks
        // "new" then.
        if hasLoadedOnce {
            for message in Self.events(from: previous, to: sessions) {
                onMessage?(message)
            }
        }
        hasLoadedOnce = true
    }

    /// The short lines worth interrupting for: a session newly blocked on the
    /// user, or a working session that just finished. Each says what the
    /// session is actually doing, not just which session it is.
    /// The resolvers are injectable for tests.
    nonisolated static func events(
        from previous: [String: AgentSession],
        to current: [String: AgentSession],
        labelResolver: (AgentSession) -> String = { label(for: $0) },
        activityResolver: (AgentSession) -> TranscriptActivity? = {
            TranscriptActivity.read(atTranscriptPath: $0.transcriptPath)
        }
    ) -> [AgentMessage] {
        var result: [AgentMessage] = []
        for (id, session) in current {
            let before = previous[id]
            if session.state == .waiting, before?.state != .waiting {
                let asking = waitingPhrase(for: session, activity: activityResolver(session))
                result.append(AgentMessage(text: "\(labelResolver(session)) — \(asking)", kind: .waiting))
            } else if session.state == .idle, before?.state == .working {
                let done = finishedPhrase(for: session, activity: activityResolver(session))
                let text = done.map { "\(labelResolver(session)) — \($0)" } ?? "\(labelResolver(session)) ready"
                result.append(AgentMessage(text: text, kind: .finished))
            }
        }
        return result.sorted { $0.text < $1.text }
    }

    /// The same lines as plain text.
    nonisolated static func messages(
        from previous: [String: AgentSession],
        to current: [String: AgentSession],
        labelResolver: (AgentSession) -> String = { label(for: $0) },
        activityResolver: (AgentSession) -> TranscriptActivity? = {
            TranscriptActivity.read(atTranscriptPath: $0.transcriptPath)
        }
    ) -> [String] {
        events(from: previous, to: current, labelResolver: labelResolver, activityResolver: activityResolver).map(\.text)
    }

    /// Bubble label chain: the evolving cmux workspace title the user already
    /// sees, then the transcript topic title, then the session folder name.
    /// Non-default agents are named, so a Codex and a Claude session in the
    /// same folder stay tellable apart.
    nonisolated static func label(
        for session: AgentSession,
        workspaceTitle: (String?) -> String? = { CmuxWorkspaceTitle.title(forWorkspace: $0) },
        transcriptTitle: (String?) -> String? = { TranscriptTitle.title(atTranscriptPath: $0) }
    ) -> String {
        // Only Claude's transcripts carry a topic title. Searching a Codex
        // transcript for one reads the whole file, on the main actor, for
        // nothing.
        let isClaude = (session.agent ?? "Claude") == "Claude"
        let base = workspaceTitle(session.workspace)
            ?? (isClaude ? transcriptTitle(session.transcriptPath) : nil)
            ?? session.label
        guard let agent = session.agent, !agent.isEmpty, agent != "Claude" else { return base }
        return "\(base) (\(agent))"
    }

    /// What a blocked session is asking for. The transcript names the actual
    /// call ("wants to run: git push"); the hook's own text is the fallback
    /// when the transcript hasn't caught up.
    nonisolated static func waitingPhrase(for session: AgentSession, activity: TranscriptActivity?) -> String {
        if let tool = activity?.tool { return "wants to \(tool)" }
        if let toolName = session.toolName, !toolName.isEmpty { return "wants to use \(toolName)" }
        return waitingPhrase(from: session.message)
    }

    /// What a finished session actually did, when it said anything worth
    /// repeating. Nil means the Bubble falls back to a plain "ready".
    ///
    /// The transcript is an autoclosure because reading one means mapping a
    /// file and decoding its tail; the hook's own summary usually answers
    /// first, and then that work is never owed.
    nonisolated static func finishedPhrase(
        for session: AgentSession,
        activity: @autoclosure () -> TranscriptActivity?
    ) -> String? {
        session.summary.flatMap(TranscriptActivity.firstSentence) ?? activity()?.message
    }

    /// Compresses Claude's notification message into bubble-sized words.
    nonisolated static func waitingPhrase(from message: String?) -> String {
        guard let message else { return "needs you" }
        if let range = message.range(of: "permission to use ") {
            let tool = message[range.upperBound...]
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
            if !tool.isEmpty { return "wants to use \(tool)" }
        }
        return "needs you"
    }

    /// Folds session records into the single Status the Pet reflects.
    nonisolated static func aggregate(
        _ sessions: [AgentSession],
        now: Date,
        timeToLive: TimeInterval = AgentSessionMonitor.sessionTimeToLive
    ) -> AgentStatus {
        let live = sessions.filter { now.timeIntervalSince1970 - $0.timestamp < timeToLive }
        let waiting = live.filter { $0.state == .waiting }.count
        if waiting > 0 { return .waiting(count: waiting) }
        let working = live.filter { $0.state == .working }.count
        if working > 0 { return .working(count: working) }
        return .quiet
    }
}
