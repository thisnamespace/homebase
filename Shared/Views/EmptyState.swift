import SwiftUI

/// Used instead of ContentUnavailableView, whose title doesn't fully follow Dynamic Type
/// (Apple's accessibility audit flags it). Every font here is a text style, so it scales.
struct EmptyState: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            // The symbol stands in the arch: one of the few places the brand's shape appears
            // (docs/design/components/EmptyState.md).
            Image(systemName: systemImage)
                .font(.largeTitle)
                .foregroundStyle(.secondary)
                .frame(width: 72, height: 88)
                .background(.fill.tertiary,
                            in: UnevenRoundedRectangle(topLeadingRadius: 36, bottomLeadingRadius: 8,
                                                       bottomTrailingRadius: 8, topTrailingRadius: 36))
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .accessibilityElement(children: .combine)
    }
}

/// Section footer text at full contrast. iOS's default footer grey falls just under the
/// contrast threshold on grouped backgrounds, and Apple's audit flags it.
struct FooterText: View {
    let text: String
    init(_ text: String) { self.text = text }
    // Color.primary, not the hierarchical .primary: in a footer that resolves against the footer grey.
    var body: some View { Text(text).foregroundStyle(Color.primary) }
}

/// A label and value at full contrast, used instead of LabeledContent, whose value is grey.
struct ValueRow: View {
    let label: String
    let value: String
    init(_ label: String, value: String) {
        self.label = label
        self.value = value
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
            Spacer(minLength: 16)
            Text(value).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// For keys, model names and addresses: no capitals or autocorrect on iPhone and iPad.
    func plainInput() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        self.autocorrectionDisabled()
        #endif
    }

    func urlKeyboard() -> some View {
        #if os(iOS)
        self.keyboardType(.URL)
        #else
        self
        #endif
    }
}
