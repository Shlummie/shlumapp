import SwiftUI

/// The home screen: one open folder named shlumapp holding the four tools.
struct FolderHomeView: View {
    let registry: ModuleRegistry
    let zoomNamespace: Namespace.ID
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("shlumapp")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(Blend.text)
                        .padding(.leading, 6)
                        .accessibilityAddTraits(.isHeader)

                    LazyVGrid(columns: columns(for: proxy.size.width), alignment: .center, spacing: 26) {
                        ForEach(ShlumAppID.allCases) { id in
                            FolderTile(id: id, module: registry.module(for: id), zoomNamespace: zoomNamespace) {
                                registry.openModule = id
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 28)
                    .background(Blend.surface, in: RoundedRectangle(cornerRadius: Blend.folderRadius, style: .continuous))
                    .shadow(color: .black.opacity(0.45), radius: 30, y: 18)
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 22)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(
            LinearGradient(
                colors: [Color(hex: 0x14181D), Blend.ground, Color(hex: 0x0A0C0E)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
    }

    private func columns(for width: CGFloat) -> [GridItem] {
        let count: Int
        if typeSize.isAccessibilitySize {
            count = 1
        } else if width > 700 {
            count = 4
        } else {
            count = 2
        }
        return Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: count)
    }
}

private struct FolderTile: View {
    let id: ShlumAppID
    let module: any ShlumModule
    let zoomNamespace: Namespace.ID
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(spacing: 10) {
                FolderIcon(id: id)
                    .folderZoomSource(id: id, in: zoomNamespace)
                VStack(spacing: 3) {
                    Text(id.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Blend.text)
                    Text(module.glance ?? " ")
                        .font(.caption)
                        .foregroundStyle(Blend.muted)
                        .lineLimit(1)
                        .monospacedDigit()
                }
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(FolderTileButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(id.title)
        .accessibilityValue(module.glance ?? "")
        .accessibilityHint("Opens \(id.title)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("tile.\(id.rawValue)")
    }
}

/// An app icon: the tool's accent as a squircle with its symbol cut in dark ink.
struct FolderIcon: View {
    let id: ShlumAppID
    var size: CGFloat = 76

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Blend.accent(for: id), Blend.accentDeep(for: id)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                    .blendMode(.overlay)
            }
            .overlay {
                Image(systemName: id.symbol)
                    .font(.system(size: size * 0.40, weight: .semibold))
                    .foregroundStyle(Blend.ground.opacity(0.88))
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.35), radius: 8, y: 5)
            .accessibilityHidden(true)
    }
}

private struct FolderTileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
