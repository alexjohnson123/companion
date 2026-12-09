import Foundation
import Testing
@testable import Companion

/// Records what the installer asked the machine to do, and answers however the
/// test needs, so none of this runs a real CLI.
private actor RecordingRunner: CommandRunning {
    struct Call: Equatable {
        let executable: String
        let arguments: [String]
    }

    private(set) var calls: [Call] = []
    private let respond: @Sendable (String, [String]) -> CommandOutcome

    init(respond: @escaping @Sendable (String, [String]) -> CommandOutcome = { _, _ in
        CommandOutcome(status: 0, output: "")
    }) {
        self.respond = respond
    }

    func run(_ executable: String, arguments: [String]) async -> CommandOutcome {
        calls.append(Call(executable: executable, arguments: arguments))
        return respond(executable, arguments)
    }

    /// The plugin subcommands only, which is what the assertions care about.
    var pluginCalls: [[String]] {
        calls.map(\.arguments).filter { $0.first == "plugin" }
    }
}

/// Answers "found" for every agent, so the shell lookup never decides a test.
private let findsEverything: @Sendable (String, [String]) -> CommandOutcome = { _, arguments in
    if let probe = arguments.last, probe.hasPrefix("command -v ") {
        return CommandOutcome(status: 0, output: "/usr/local/bin/\(probe.dropFirst("command -v ".count))\n")
    }
    return CommandOutcome(status: 0, output: "")
}

/// The paths `findsEverything` hands back, as the machine would have them.
private let bothAgentsPresent: Set<String> = ["/usr/local/bin/claude", "/usr/local/bin/codex"]

@Suite struct AgentHookInstallerTests {
    /// A pluginRoot holding a stand-in hook script, and an empty support
    /// directory to install it into.
    private func sandbox() throws -> (pluginRoot: URL, support: URL) {
        let base = URL(filePath: NSTemporaryDirectory())
            .appendingPathComponent("rogue-hookinstaller-\(UUID().uuidString)", isDirectory: true)
        let pluginRoot = base.appendingPathComponent("AgentPlugin", isDirectory: true)
        let support = base.appendingPathComponent("support", isDirectory: true)
        try FileManager.default.createDirectory(at: pluginRoot, withIntermediateDirectories: true)
        try #require(
            "#!/bin/bash\necho hook\n".data(using: .utf8)
        ).write(to: pluginRoot.appendingPathComponent("rogue-event.sh"))
        return (pluginRoot, support)
    }

    /// `executables` is the set of paths this imaginary Mac actually has, so a
    /// lookup only succeeds when the test says the tool is really there.
    private func installer(
        _ paths: (pluginRoot: URL, support: URL),
        runner: RecordingRunner,
        executables: Set<String> = bothAgentsPresent
    ) -> AgentHookInstaller {
        AgentHookInstaller(
            pluginRoot: paths.pluginRoot,
            supportDirectory: paths.support,
            runner: runner,
            isExecutable: { executables.contains($0) }
        )
    }

    @Test func installsTheHookScriptWhereBothPluginsExpectIt() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        let report = await installer(paths, runner: RecordingRunner(respond: findsEverything)).install()

        #expect(report.scriptInstalled)
        let installed = paths.support.appendingPathComponent("rogue-event.sh")
        #expect(FileManager.default.fileExists(atPath: installed.path))
        // The spool has to exist before the first hook fires, not after.
        #expect(FileManager.default.fileExists(atPath: paths.support.appendingPathComponent("sessions").path))

        let permissions = try #require(
            try FileManager.default.attributesOfItem(atPath: installed.path)[.posixPermissions] as? NSNumber
        )
        #expect(permissions.int16Value == 0o755, "the hooks execute this script directly")
    }

    @Test func connectsBothAgentsWithTheSubcommandEachCLIUses() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        let runner = RecordingRunner(respond: findsEverything)
        let report = await installer(paths, runner: runner).install()

        #expect(report.connected == [.claude, .codex])
        let calls = await runner.pluginCalls
        #expect(calls.contains(["plugin", "marketplace", "add", paths.pluginRoot.path]))
        #expect(calls.contains(["plugin", "install", "companion@companion"]))
        #expect(calls.contains(["plugin", "add", "companion-codex@companion"]))
    }

    @Test func codexHasItsOldSnapshotRemovedFirst() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        let runner = RecordingRunner(respond: findsEverything)
        _ = await installer(paths, runner: runner).install()

        let calls = await runner.pluginCalls
        let remove = try #require(calls.firstIndex(of: ["plugin", "remove", "companion-codex@companion"]))
        let add = try #require(calls.firstIndex(of: ["plugin", "add", "companion-codex@companion"]))
        #expect(remove < add, "codex snapshots a plugin, so a stale copy must go before the new one lands")
        // Claude Code refreshes in place, so it must not be uninstalled first.
        #expect(!calls.contains(["plugin", "remove", "companion@companion"]))
    }

    @Test func anAgentThatIsNotInstalledIsReportedRatherThanFailed() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        let runner = RecordingRunner { _, arguments in
            // Only codex is on this machine; its plugin commands still work.
            guard let probe = arguments.last, probe.hasPrefix("command -v ") else {
                return CommandOutcome(status: 0, output: "")
            }
            guard probe == "command -v codex" else { return CommandOutcome(status: 1, output: "") }
            return CommandOutcome(status: 0, output: "/opt/homebrew/bin/codex\n")
        }
        let report = await installer(paths, runner: runner, executables: ["/opt/homebrew/bin/codex"]).install()

        #expect(report.outcomes[.claude] == .notInstalled)
        #expect(report.outcomes[.codex] == .connected)
        #expect(report.summary == "Reporting to Companion: Codex.")
    }

    @Test func aFailedInstallSaysWhatTheCLIComplainedAbout() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        let runner = RecordingRunner { _, arguments in
            if arguments.first == "plugin", arguments.dropFirst().first == "install" {
                return CommandOutcome(status: 1, output: "marketplace not found\nrun update\n")
            }
            return findsEverything("", arguments)
        }
        let report = await installer(paths, runner: runner).install()

        #expect(report.outcomes[.claude] == .failed("marketplace not found"))
        #expect(report.connected == [.codex])
        #expect(report.summary.contains("Claude Code: marketplace not found"))
        #expect(report.summary.contains("Reporting to Companion: Codex"))
    }

    @Test func aMissingBundledScriptStopsBeforeTouchingAnyAgent() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        try FileManager.default.removeItem(at: paths.pluginRoot.appendingPathComponent("rogue-event.sh"))
        let runner = RecordingRunner(respond: findsEverything)
        let report = await installer(paths, runner: runner).install()

        #expect(!report.scriptInstalled)
        #expect(report.outcomes.isEmpty)
        // Wiring an agent to a script that isn't there would look like success
        // and report nothing forever.
        #expect(await runner.pluginCalls.isEmpty)
        #expect(report.summary.hasPrefix("Could not install the hook script"))
    }

    @Test func noAgentsAtAllSaysSoRatherThanLookingSuccessful() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        let runner = RecordingRunner { _, _ in CommandOutcome(status: 1, output: "") }
        let report = await installer(paths, runner: runner, executables: []).install()

        #expect(report.connected.isEmpty)
        #expect(report.summary == "No agents found. Install Claude Code or Codex, then set up again.")
    }

    /// The bug this guards: `zsh -lc` is a login shell but not an interactive
    /// one, so it never reads ~/.zshrc — where both agents' installers and
    /// every Node version manager put them on PATH. A GUI app has no PATH of
    /// its own, so without `-i` the lookup finds nothing on a normal Mac.
    @Test func asksAnInteractiveLoginShellSoStartupFilesAreRead() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        let runner = RecordingRunner(respond: findsEverything)
        _ = await installer(paths, runner: runner).install()

        let lookups = await runner.calls.filter { $0.arguments.last?.hasPrefix("command -v ") == true }
        #expect(lookups.count == Agent.allCases.count)
        for lookup in lookups {
            #expect(lookup.arguments.first == "-ilc", "a non-interactive shell never reads ~/.zshrc")
        }
    }

    @Test func aChattyStartupFileDoesNotHideTheAnswer() throws {
        let real = "/opt/homebrew/bin/claude"
        let installer = AgentHookInstaller(
            pluginRoot: URL(filePath: "/tmp"),
            supportDirectory: URL(filePath: "/tmp"),
            runner: RecordingRunner(),
            isExecutable: { $0 == real }
        )
        // A banner, then a path that isn't a program, then the real answer.
        #expect(installer.executablePath(in: "Welcome back!\n/not/installed/claude\n\(real)\n") == real)
        // `command -v` answers for a shell function with something that is no
        // kind of path at all.
        #expect(installer.executablePath(in: "claude () {\n\tnode cli.js\n}") == nil)
        #expect(installer.executablePath(in: "") == nil)
    }

    @Test func fallsBackToWhereTheInstallerPutsItWhenTheShellSaysNothing() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let runner = RecordingRunner { _, arguments in
            // A shell that answers nothing — fish, or a locked-down login.
            arguments.last?.hasPrefix("command -v ") == true
                ? CommandOutcome(status: 1, output: "")
                : CommandOutcome(status: 0, output: "")
        }
        let report = await installer(
            paths,
            runner: runner,
            executables: ["\(home)/.local/bin/claude"]
        ).install()

        #expect(report.outcomes[.claude] == .connected)
        #expect(report.outcomes[.codex] == .notInstalled)
    }

    /// Upgrading moves the marketplace source, because the source is a path
    /// inside the app bundle. Codex rejects a name it already knows from
    /// somewhere else, which stranded it on "not connected" until the stale
    /// entry went.
    @Test func aMarketplaceHeldFromAnOlderSourceIsReplaced() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        let runner = RecordingRunner { _, arguments in
            guard arguments.dropFirst().first == "marketplace", arguments.dropFirst(2).first == "add" else {
                return findsEverything("", arguments)
            }
            return CommandOutcome(
                status: 1,
                output: "Error: marketplace 'companion' is already added from a different source"
            )
        }
        let report = await installer(paths, runner: runner).install()

        let calls = await runner.pluginCalls
        for agent in Agent.allCases {
            #expect(calls.contains(["plugin", "marketplace", "remove", "companion"]))
            #expect(report.outcomes[agent] == .connected, "\(agent) should recover, not stay unconnected")
        }
        // Adding twice per agent: the rejected attempt, then the replacement.
        let adds = calls.filter { $0 == ["plugin", "marketplace", "add", paths.pluginRoot.path] }
        #expect(adds.count == Agent.allCases.count * 2)
    }

    @Test func aMarketplaceThatAddsCleanlyIsLeftAlone() async throws {
        let paths = try sandbox()
        defer { try? FileManager.default.removeItem(at: paths.support) }
        let runner = RecordingRunner(respond: findsEverything)
        _ = await installer(paths, runner: runner).install()

        let calls = await runner.pluginCalls
        #expect(!calls.contains(["plugin", "marketplace", "remove", "companion"]))
    }

    @Test func firstLineTrimsAndIgnoresBlankOutput() {
        #expect(AgentHookInstaller.firstLine(of: "  /usr/bin/claude  \nmore\n") == "/usr/bin/claude")
        #expect(AgentHookInstaller.firstLine(of: "") == nil)
        #expect(AgentHookInstaller.firstLine(of: "\n\n") == nil)
    }
}
