import SwiftUI

enum RemoteAsyncButtonKind {
    case primary
    case control
    case quiet
    case danger
}

/// Runs an async TV action, shows a spinner while it runs, and ignores taps until it finishes.
struct RemoteAsyncButton: View {
    let title: String
    let systemImage: String
    var kind: RemoteAsyncButtonKind = .control
    var disabled = false
    var symbolOnly = false
    var accessibilityHint = ""
    let action: @MainActor () async throws -> Void

    @State private var isRunning = false

    var body: some View {
        Group {
            switch kind {
            case .primary:
                button.buttonStyle(.blendPrimary)
            case .control:
                button.buttonStyle(.blendControl)
            case .quiet:
                button.buttonStyle(.blendQuiet)
            case .danger:
                button.buttonStyle(.blendDanger)
            }
        }
        .disabled(disabled || isRunning)
        .accessibilityLabel(title)
        .accessibilityHint(accessibilityHint)
    }

    private var button: some View {
        Button(role: kind == .danger ? .destructive : nil) {
            guard !isRunning else { return }
            isRunning = true
            if #available(iOS 26, *) {
                Task.immediate { @MainActor in await runAction() }
            } else {
                Task { @MainActor in await runAction() }
            }
        } label: {
            HStack(spacing: 8) {
                if isRunning {
                    ProgressView()
                        .tint(kind == .primary ? Blend.ground : Blend.Accent.remote)
                } else {
                    Image(systemName: systemImage)
                        .accessibilityHidden(true)
                }
                if !symbolOnly {
                    Text(title)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                }
            }
        }
    }

    @MainActor
    private func runAction() async {
        defer { isRunning = false }
        do { try await action() } catch { }
    }
}
