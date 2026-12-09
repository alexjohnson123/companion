import Foundation

/// An agent the app can connect itself to.
enum Agent: String, CaseIterable, Sendable {
    case claude
    case codex

    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        }
    }

    /// The plugin each agent installs. They differ because the two hook
    /// configs name a different agent, which is what lets a Bubble tell a
    /// Codex session from a Claude one.
    var pluginName: String {
        switch self {
        case .claude: "companion"
        case .codex: "companion-codex"
        }
    }

    /// Claude Code installs a plugin with `plugin install`, Codex with
    /// `plugin add`. Everything else about the two CLIs matches.
    var installSubcommand: String {
        switch self {
        case .claude: "install"
        case .codex: "add"
        }
    }
}

/// What a command said when it ran.
struct CommandOutcome: Equatable, Sendable {
    let status: Int32
    let output: String

    var succeeded: Bool { status == 0 }
}

/// Runs an external command. A seam: the app spawns a process, tests record
/// the calls and answer without touching the machine.
protocol CommandRunning: Sendable {
    func run(_ executable: String, arguments: [String]) async -> CommandOutcome
}

/// Connects the agent integration that ships inside the app bundle to whichever
/// agents are installed, so a Mac with no developer tools — no git, no Xcode,
/// not even the Command Line Tools — can set itself up from the app alone.
struct AgentHookInstaller: Sendable {
    /// The marketplace both CLIs read, bundled at `Contents/Resources/AgentPlugin`.
    static let marketplaceName = "companion"

    /// Where the hook script has to land: the path both plugins' hook configs
    /// name, so it is one script rather than one per agent.
    static let supportDirectory = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent(".companion", isDirectory: true)

    let pluginRoot: URL
    let supportDirectory: URL
    let runner: any CommandRunning
    /// Whether a path names something runnable. A seam so the lookup can be
    /// tested without planting real executables on the machine.
    let isExecutable: @Sendable (String) -> Bool

    init(
        pluginRoot: URL? = Bundle.main.resourceURL?.appendingPathComponent("AgentPlugin", isDirectory: true),
        supportDirectory: URL = AgentHookInstaller.supportDirectory,
        runner: any CommandRunning = ProcessRunner(),
        isExecutable: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) {
        // Outside an app bundle — the test runner — there are no resources to
        // point at, so an empty path stands in and reports itself missing.
        self.pluginRoot = pluginRoot ?? URL(filePath: "")
        self.supportDirectory = supportDirectory
        self.runner = runner
        self.isExecutable = isExecutable
    }

    /// Installs the hook script and connects every agent found on this Mac.
    func install() async -> SetupReport {
        var report = SetupReport()

        do {
            try installHookScript()
            report.scriptInstalled = true
        } catch {
            report.failureReason = "Could not install the hook script: \(error.localizedDescription)"
            return report
        }

        for agent in Agent.allCases {
            report.outcomes[agent] = await connect(agent)
        }
        return report
    }

    /// Writes the bundled hook script into place, executable.
    ///
    /// Written out rather than copied: a copy carries the bundle's extended
    /// attributes with it, and an app that arrived through a browser is
    /// quarantined. A freshly written file has no attributes to inherit.
    private func installHookScript() throws {
        try FileManager.default.createDirectory(
            at: supportDirectory.appendingPathComponent("sessions", isDirectory: true),
            withIntermediateDirectories: true
        )
        let source = pluginRoot.appendingPathComponent("rogue-event.sh")
        let destination = supportDirectory.appendingPathComponent("rogue-event.sh")
        let script = try Data(contentsOf: source)
        try script.write(to: destination, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
    }

    private func connect(_ agent: Agent) async -> SetupReport.Outcome {
        guard let executable = await locate(agent) else { return .notInstalled }

        let add = ["plugin", "marketplace", "add", pluginRoot.path]
        var marketplace = await runner.run(executable, arguments: add)
        if !marketplace.succeeded {
            // Codex refuses a marketplace whose name it already knows from a
            // different source, and an upgrade is exactly that: the source is a
            // path inside the app bundle, and the bundle moved. Dropping the
            // stale entry leaves the installed plugin alone.
            _ = await runner.run(executable, arguments: ["plugin", "marketplace", "remove", Self.marketplaceName])
            marketplace = await runner.run(executable, arguments: add)
        }
        // Re-adding one that was already correct is not a failure, so the
        // install below is what the verdict rests on.
        if !marketplace.succeeded {
            Log.agents.error("marketplace add said: \(marketplace.output, privacy: .public)")
        }

        let selector = "\(agent.pluginName)@\(Self.marketplaceName)"
        // Codex snapshots a plugin when it installs it, so an older snapshot
        // has to go before a newer app's hooks can take its place.
        if agent == .codex {
            _ = await runner.run(executable, arguments: ["plugin", "remove", selector])
        }

        let install = await runner.run(executable, arguments: ["plugin", agent.installSubcommand, selector])
        guard install.succeeded else {
            return .failed(Self.firstLine(of: install.output) ?? "the \(agent.displayName) CLI reported an error")
        }
        // Claude caches a plugin by version, and installing one it already
        // has is a no-op, so a newer app's hooks need an explicit update.
        if agent == .claude {
            _ = await runner.run(executable, arguments: ["plugin", "update", selector])
        }
        return .connected
    }

    /// Finds an agent's CLI. A GUI app inherits almost nothing from launchd —
    /// certainly not the user's PATH — so their own shell is asked where the
    /// tool is, that shell being how they run it in the first place.
    ///
    /// The shell must be *interactive* as well as login. Both agents'
    /// installers, and every Node version manager, extend PATH from
    /// `~/.zshrc`, which a login shell does not read unless it is interactive
    /// too. With `-lc` this finds nothing on an ordinary Mac.
    private func locate(_ agent: Agent) async -> String? {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let found = await runner.run(shell, arguments: ["-ilc", "command -v \(agent.rawValue)"])
        if let path = executablePath(in: found.output) { return path }
        // A shell the lookup can't drive — fish, or a login that refuses to be
        // interactive — still leaves the tool where its installer put it.
        return Self.knownLocations(for: agent).first(where: isExecutable)
    }

    /// The last line of output that names something runnable.
    ///
    /// Not simply the first line: a startup file is free to print a banner,
    /// and `command -v` answers for an alias or shell function with text that
    /// is no kind of path. The answer is the line that points at a program.
    func executablePath(in output: String) -> String? {
        output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { $0.hasPrefix("/") && isExecutable($0) }
    }

    /// Where each agent's own installer puts it, for when the shell won't say.
    static func knownLocations(for agent: Agent) -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/.local/bin/\(agent.rawValue)",
            "\(home)/.\(agent.rawValue)/local/\(agent.rawValue)",
            "/opt/homebrew/bin/\(agent.rawValue)",
            "/usr/local/bin/\(agent.rawValue)",
        ]
    }

    static func firstLine(of output: String) -> String? {
        output
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// What connecting the agents achieved, in the words the window shows.
struct SetupReport: Equatable, Sendable {
    enum Outcome: Equatable, Sendable {
        case connected
        case notInstalled
        case failed(String)
    }

    var scriptInstalled = false
    var outcomes: [Agent: Outcome] = [:]
    /// Set when setup could not even begin — nothing was connected.
    var failureReason: String?

    var connected: [Agent] {
        Agent.allCases.filter { outcomes[$0] == .connected }
    }

    /// One line naming what happened, so a half-finished setup can never read
    /// as a finished one.
    var summary: String {
        if let failureReason { return failureReason }

        let names = connected.map(\.displayName)
        let problems = Agent.allCases.compactMap { agent -> String? in
            guard case .failed(let reason) = outcomes[agent] else { return nil }
            return "\(agent.displayName): \(reason)"
        }

        if names.isEmpty {
            let missing = problems.isEmpty
                ? "No agents found. Install Claude Code or Codex, then set up again."
                : problems.joined(separator: " · ")
            return missing
        }
        let connectedLine = "Reporting to Companion: \(names.joined(separator: " and "))."
        guard !problems.isEmpty else { return connectedLine }
        return "\(connectedLine) \(problems.joined(separator: " · "))"
    }
}

/// Spawns a real process.
struct ProcessRunner: CommandRunning {
    /// Long enough for a plugin install, short enough that a shell which never
    /// returns doesn't leave the setup button spinning for good.
    let timeout: TimeInterval

    init(timeout: TimeInterval = 60) {
        self.timeout = timeout
    }

    func run(_ executable: String, arguments: [String]) async -> CommandOutcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(filePath: executable)
                process.arguments = arguments
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                // The agent lookup runs an interactive shell, which is entitled
                // to read stdin. A GUI app has none worth reading, and an
                // inherited one would stall the whole setup.
                process.standardInput = FileHandle.nullDevice

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: CommandOutcome(status: -1, output: error.localizedDescription))
                    return
                }

                // Drained on its own thread, before waiting: a command that
                // fills the pipe buffer blocks forever if nobody reads it. The
                // read ends only when every holder of the pipe has exited,
                // which a stray child of the shell may never do, so the wait
                // for it is bounded rather than the read itself.
                let output = OutputBox()
                let drained = DispatchSemaphore(value: 0)
                let reader = pipe.fileHandleForReading
                DispatchQueue.global(qos: .userInitiated).async {
                    output.data = reader.readDataToEndOfFile()
                    drained.signal()
                }

                if drained.wait(timeout: .now() + timeout) == .timedOut {
                    // SIGKILL, not SIGTERM: an interactive shell — which is
                    // what the agent lookup runs — ignores SIGTERM.
                    kill(process.processIdentifier, SIGKILL)
                    if drained.wait(timeout: .now() + 2) == .timedOut {
                        continuation.resume(
                            returning: CommandOutcome(status: -1, output: "Timed out after \(Int(timeout)) seconds")
                        )
                        return
                    }
                }
                process.waitUntilExit()
                continuation.resume(
                    returning: CommandOutcome(
                        status: process.terminationStatus,
                        output: String(decoding: output.data, as: UTF8.self)
                    )
                )
            }
        }
    }
}

/// Carries a command's output from the thread that drains its pipe to the one
/// that reports it. The semaphore orders the write before the read; the lock
/// keeps a late write, after a timeout, from racing anything.
private final class OutputBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = Data()
    var data: Data {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
