import SwiftUI

/// The Preferences window: a live portrait of the Pet, where it lives, and
/// which Companion it is.
struct ControlView: View {
    /// Also the size the window is built at, so the two can't drift apart.
    static let contentSize = CGSize(width: 460, height: 660)

    let state: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PetHeroCard(state: state)
                HookSetupCard()
                CompanionCarousel(state: state)
                RoamingCard(state: state)
                TricksCard(state: state)
                SizeCard(state: state)
            }
            .padding(20)
        }
        .frame(width: Self.contentSize.width, height: Self.contentSize.height)
        .background(.background)
    }
}

// MARK: - Hero

/// The animated Pet in the hero card. Its own view so that only it reads the
/// engine's frame: read from the card, the whole card (and the Accessibility
/// check in it) redrew eight times a second.
private struct HeroPortrait: View {
    let state: AppState

    var body: some View {
        PetPortrait(
            companion: state.companion,
            behavior: state.engine.behavior,
            frameIndex: state.engine.frameIndex,
            facingRight: state.engine.facingRight,
            side: 132
        )
    }
}


/// The Pet on show: what it's doing right now, and where it's doing it.
private struct PetHeroCard: View {
    @Bindable var state: AppState
    /// Bumped when the app comes back to the front, so the Accessibility
    /// notice is checked again after a trip to System Settings.
    @State private var activations = 0

    var body: some View {
        VStack(spacing: 14) {
            StatusPill(status: state.agents.status)
            HeroPortrait(state: state)
            Text("\(state.companion.displayName) wanders while your agents work, stops when one needs you, and sleeps when everything is quiet.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            habitatPicker
            accessibilityNotice
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .cardChrome()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            activations += 1
        }
    }

    private var habitatPicker: some View {
        Picker("Habitat", selection: $state.habitat) {
            Label("Dock", systemImage: "dock.rectangle").tag(Habitat.dock)
            Label("On screen", systemImage: "macwindow.on.rectangle").tag(Habitat.roaming)
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .frame(maxWidth: 260)
    }

    /// Without Accessibility access the Dock's icon positions are invisible to
    /// us, so Bubbles fall back to the middle of the screen instead of
    /// pointing at the Pet. Re-checked when the card redraws, which includes
    /// every time the app comes back to the front.
    @ViewBuilder
    private var accessibilityNotice: some View {
        let _ = activations
        if state.habitat == .dock, !DockIconLocator.hasAccess {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Bubbles can't point at \(state.companion.displayName) without Accessibility access.")
                Button("Open Settings…") { DockIconLocator.openAccessibilitySettings() }
                    .buttonStyle(.link)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

/// The Status, as a colored dot and a sentence.
private struct StatusPill: View {
    let status: AgentStatus

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
            Text(status.summary)
                .font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(.background.secondary))
        .overlay(Capsule().strokeBorder(.separator, lineWidth: 1))
    }

    private var tint: Color {
        switch status {
        case .quiet: .secondary
        case .working: .green
        case .waiting: .orange
        }
    }
}

// MARK: - Size

/// How large the Pet draws on screen. The Pet resizes under the slider rather
/// than on release, so the size is picked by looking at it.
private struct SizeCard: View {
    @Bindable var state: AppState

    var body: some View {
        SectionCard(title: "Size", systemImage: "arrow.up.left.and.arrow.down.right") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("\(state.petScale)%")
                        .font(.callout.weight(.medium).monospacedDigit())
                    Spacer()
                    Button("Reset") { state.petScale = AppState.defaultPetScale }
                        .buttonStyle(.link)
                        .disabled(state.petScale == AppState.defaultPetScale)
                }
                Slider(value: percent, in: range, step: 1)
                Text("Applies while the Pet roams the screen. A Dock tile is sized by macOS, so this leaves it alone.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The slider works in Double; the preference is a whole percent, so the
    /// rounding happens here rather than leaving 73.4% in defaults.
    private var percent: Binding<Double> {
        Binding(
            get: { Double(state.petScale) },
            set: { state.petScale = Int($0.rounded()) }
        )
    }

    private var range: ClosedRange<Double> {
        Double(AppState.petScaleRange.lowerBound)...Double(AppState.petScaleRange.upperBound)
    }
}

// MARK: - Companion

/// Picking a Companion swaps the Pet in whichever Habitat it's in.
private struct CompanionCarousel: View {
    let state: AppState

    var body: some View {
        SectionCard(title: "Companion", systemImage: "pawprint.fill") {
            HStack(spacing: 12) {
                ForEach(Companion.allCases, id: \.self) { companion in
                    CompanionOption(
                        companion: companion,
                        isSelected: state.companion == companion
                    ) {
                        state.companion = companion
                    }
                }
            }
        }
    }
}

private struct CompanionOption: View {
    let companion: Companion
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 8) {
                PetPortrait(
                    companion: companion,
                    behavior: .sit,
                    frameIndex: 0,
                    facingRight: true,
                    side: 76
                )
                Text(companion.displayName)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

// MARK: - Roaming

/// Who goes out when the Pet roams the screen: the chosen Companion alone, or
/// every dog checked here, each walking its own path.
private struct RoamingCard: View {
    @Bindable var state: AppState

    var body: some View {
        SectionCard(title: "Roaming", systemImage: "figure.walk") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Roaming", selection: $state.roamMode) {
                    Text("Roam single dog").tag(RoamMode.single)
                    Text("Roam all checked dogs").tag(RoamMode.checked)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                HStack(spacing: 16) {
                    ForEach(Companion.allCases, id: \.self) { companion in
                        Toggle(companion.displayName, isOn: isChecked(companion))
                            .toggleStyle(.checkbox)
                    }
                }
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var caption: String {
        switch state.roamMode {
        case .single:
            "Only \(state.companion.displayName) roams. The checked dogs go out together when you switch to all checked dogs."
        case .checked:
            "Every checked dog roams the screen at once. With none checked, \(state.companion.displayName) roams alone."
        }
    }

    private func isChecked(_ companion: Companion) -> Binding<Bool> {
        Binding(
            get: { state.roamingDogs.contains(companion) },
            set: { checked in
                if checked {
                    state.roamingDogs.insert(companion)
                } else {
                    state.roamingDogs.remove(companion)
                }
            }
        )
    }
}

// MARK: - Tricks

/// The optional fun, each with its own switch.
private struct TricksCard: View {
    @Bindable var state: AppState

    var body: some View {
        SectionCard(title: "Tricks", systemImage: "sparkles") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Trick.allCases, id: \.self) { trick in
                    Toggle(isOn: isOn(trick)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(trick.title)
                            Text(trick.caption)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            }
        }
    }

    private func isOn(_ trick: Trick) -> Binding<Bool> {
        Binding(
            get: { state.tricks.contains(trick) },
            set: { on in
                if on {
                    state.tricks.insert(trick)
                } else {
                    state.tricks.remove(trick)
                }
            }
        )
    }
}
