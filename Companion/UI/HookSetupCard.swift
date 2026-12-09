import SwiftUI

/// Owns the one side effect the control window can start: connecting the
/// bundled agent integration to the agents installed on this Mac.
@MainActor
@Observable
final class HookSetupModel {
    private(set) var isWorking = false
    private(set) var report: SetupReport?

    private let installer: AgentHookInstaller

    init(installer: AgentHookInstaller = AgentHookInstaller()) {
        self.installer = installer
    }

    /// True once the hook script is in place — the signal that setup has been
    /// run before, so the card can say so without having run anything.
    var hasRunBefore: Bool {
        FileManager.default.fileExists(
            atPath: installer.supportDirectory.appendingPathComponent("rogue-event.sh").path
        )
    }

    func setUp() async {
        isWorking = true
        report = await installer.install()
        isWorking = false
    }
}

/// Setting the agents up from inside the app, so nobody has to open a terminal
/// or clone anything to make the Pet do its job.
struct HookSetupCard: View {
    @State private var model = HookSetupModel()

    var body: some View {
        SectionCard(title: "Agent hooks", systemImage: "link") {
            VStack(alignment: .leading, spacing: 10) {
                Text(blurb)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                setUpButton
                if let report = model.report {
                    Text(report.summary)
                        .font(.caption)
                        .foregroundStyle(report.connected.isEmpty ? .orange : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var blurb: String {
        model.hasRunBefore
            ? "Companion is connected to your agents. Run this again after updating the app."
            : "Companion has nothing to watch until your agents report to it. This connects them — no terminal needed."
    }

    private var setUpButton: some View {
        Button {
            Task { await model.setUp() }
        } label: {
            if model.isWorking {
                ProgressView().controlSize(.small)
            } else {
                Text(model.hasRunBefore ? "Set up again" : "Set up agent hooks")
            }
        }
        .disabled(model.isWorking)
    }
}
