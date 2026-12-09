import SwiftUI

/// A titled card. Every section of the window is one of these, so they read as
/// a stack of panels rather than a run-on form.
struct SectionCard<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardChrome()
    }
}

extension View {
    /// The window's one panel treatment. Every card in the control window
    /// wears it, so the look is changed in a single place rather than found
    /// and replaced at each site that happened to hand-roll it.
    func cardChrome(cornerRadius: CGFloat = 16, fill: some ShapeStyle = .quaternary.opacity(0.4)) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(fill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.separator, lineWidth: 1)
        )
    }
}
