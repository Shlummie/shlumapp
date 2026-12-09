import SwiftUI

/// Returns to the folder. Every tool puts this in the leading slot of its top-level toolbar:
/// `.toolbar { ToolbarItem(placement: .topBarLeading) { ModuleHomeButton() } }`
struct ModuleHomeButton: View {
    @Environment(\.closeModule) private var closeModule

    var body: some View {
        Button {
            closeModule()
        } label: {
            Image(systemName: "square.grid.2x2.fill")
                .font(.body.weight(.semibold))
                .minimumControlSize()
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Back to shlumapp")
        .accessibilityIdentifier("module.home")
    }
}

struct BlendSectionHeading: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Blend.text)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Blend.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BlendInfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Blend.muted)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Blend.text)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Transient message pinned to the top or bottom safe area.
struct BlendBanner: View {
    enum Kind {
        case error
        case success
        case notice

        var color: Color {
            switch self {
            case .error: Blend.loss
            case .success: Blend.gain
            case .notice: Blend.warning
            }
        }

        var symbol: String {
            switch self {
            case .error: "exclamationmark.triangle.fill"
            case .success: "checkmark.circle.fill"
            case .notice: "info.circle.fill"
            }
        }
    }

    let kind: Kind
    let message: String
    let dismiss: @MainActor () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: kind.symbol)
                .foregroundStyle(kind.color)
                .accessibilityHidden(true)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Blend.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Blend.muted)
                    .minimumControlSize()
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 14)
        .padding(.vertical, 2)
        .background(Blend.raised, in: RoundedRectangle(cornerRadius: Blend.controlRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Blend.controlRadius, style: .continuous)
                .strokeBorder(kind.color.opacity(0.45), lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
    }
}

/// What a screen shows when it has nothing yet. Says what is missing and what to do.
struct BlendEmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(.largeTitle).weight(.semibold))
                .foregroundStyle(Blend.muted)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Blend.text)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Blend.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            actions()
                .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: 420)
    }
}

extension BlendEmptyState where Actions == EmptyView {
    init(symbol: String, title: String, message: String) {
        self.init(symbol: symbol, title: title, message: message, actions: { EmptyView() })
    }
}

struct BlendLoadingView: View {
    var label = "Loading"

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Blend.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
