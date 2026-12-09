import SwiftUI

/// Blend is shlumapp's one look: a single dark base shared by every tool, and one
/// accent per tool, like app icons in a folder. Module code uses these tokens and the
/// components in BlendComponents.swift. It never adds raw colors of its own.
enum Blend {
    // MARK: Base

    static let ground = Color(hex: 0x0E1013)
    static let surface = Color(hex: 0x161A1E)
    static let raised = Color(hex: 0x1F242A)
    static let line = Color(hex: 0x2B3239)
    static let text = Color(hex: 0xF2F1EC)
    static let muted = Color(hex: 0xA6ACB3)
    /// Decoration and large text only; too faint for body copy.
    static let faint = Color(hex: 0x737B84)

    // MARK: Meaning

    static let gain = Color(hex: 0x3ECF8E)
    static let loss = Color(hex: 0xF07070)
    static let warning = Color(hex: 0xF29B4B)

    // MARK: Tool accents

    enum Accent {
        /// Moss, carried over from VizioControl.
        static let remote = Color(hex: 0xA8C96B)
        static let checklist = Color(hex: 0xE8B04F)
        static let math = Color(hex: 0xA196FF)
        static let bot = Color(hex: 0x7DB9FF)
    }

    /// Darker partner of each accent, for the lower half of folder icons.
    enum AccentDeep {
        static let remote = Color(hex: 0x6F8C3F)
        static let checklist = Color(hex: 0xA9761F)
        static let math = Color(hex: 0x6559C9)
        static let bot = Color(hex: 0x3F7DC4)
    }

    static func accent(for id: ShlumAppID) -> Color {
        switch id {
        case .remote: Accent.remote
        case .checklist: Accent.checklist
        case .math: Accent.math
        case .bot: Accent.bot
        }
    }

    static func accentDeep(for id: ShlumAppID) -> Color {
        switch id {
        case .remote: AccentDeep.remote
        case .checklist: AccentDeep.checklist
        case .math: AccentDeep.math
        case .bot: AccentDeep.bot
        }
    }

    // MARK: Shape and spacing

    static let cardRadius: CGFloat = 16
    static let controlRadius: CGFloat = 12
    static let folderRadius: CGFloat = 34
    static let pad: CGFloat = 16
    static let minTarget: CGFloat = 44
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

// MARK: - Environment

/// Closes the open tool and returns to the folder.
struct CloseModuleAction: Sendable {
    let action: @MainActor @Sendable () -> Void

    @MainActor
    func callAsFunction() {
        action()
    }
}

extension EnvironmentValues {
    /// The accent of the tool on screen. The shell sets it; Blend styles read it.
    @Entry var moduleAccent: Color = Blend.Accent.remote
    /// Set by the shell for the open tool. `ModuleHomeButton` calls it.
    @Entry var closeModule = CloseModuleAction(action: {})
}

// MARK: - Surfaces

struct BlendCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Blend.pad)
            .background(Blend.surface, in: RoundedRectangle(cornerRadius: Blend.cardRadius, style: .continuous))
    }
}

struct BlendFieldModifier: ViewModifier {
    @Environment(\.moduleAccent) private var accent

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .foregroundStyle(Blend.text)
            .tint(accent)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Blend.raised, in: RoundedRectangle(cornerRadius: Blend.controlRadius, style: .continuous))
    }
}

extension View {
    /// The one card surface. Never nest cards.
    func blendCard() -> some View {
        modifier(BlendCardModifier())
    }

    func blendField() -> some View {
        modifier(BlendFieldModifier())
    }

    func minimumControlSize() -> some View {
        frame(minWidth: Blend.minTarget, minHeight: Blend.minTarget)
    }

    /// Dark ground behind a tool's screen, edge to edge.
    func blendScreen() -> some View {
        background(Blend.ground.ignoresSafeArea())
            .foregroundStyle(Blend.text)
    }
}

// MARK: - Buttons

/// Filled with the tool accent. One per screen region, for the main action.
struct BlendPrimaryButtonStyle: ButtonStyle {
    @Environment(\.moduleAccent) private var accent
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Blend.ground)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 14)
            .background(
                accent.opacity(isEnabled ? 1 : 0.4),
                in: RoundedRectangle(cornerRadius: Blend.controlRadius, style: .continuous)
            )
            .brightness(configuration.isPressed ? 0.08 : 0)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
    }
}

/// Raised neutral control: keypads, toggles between equals, secondary actions.
struct BlendControlButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isEnabled ? Blend.text : Blend.faint)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 10)
            .background(
                configuration.isPressed ? Blend.surface : Blend.raised,
                in: RoundedRectangle(cornerRadius: Blend.controlRadius, style: .continuous)
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
    }
}

/// Small accent-colored text button on a raised chip.
struct BlendQuietButtonStyle: ButtonStyle {
    @Environment(\.moduleAccent) private var accent
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isEnabled ? accent : Blend.faint)
            .frame(minHeight: Blend.minTarget)
            .padding(.horizontal, 12)
            .background(
                Blend.raised.opacity(configuration.isPressed ? 0.6 : 1),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
    }
}

/// Destructive or power actions.
struct BlendDangerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(isEnabled ? Blend.loss : Blend.faint)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 12)
            .background(
                Blend.raised.opacity(configuration.isPressed ? 0.6 : 1),
                in: RoundedRectangle(cornerRadius: Blend.controlRadius, style: .continuous)
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
    }
}

extension ButtonStyle where Self == BlendPrimaryButtonStyle {
    static var blendPrimary: BlendPrimaryButtonStyle { BlendPrimaryButtonStyle() }
}

extension ButtonStyle where Self == BlendControlButtonStyle {
    static var blendControl: BlendControlButtonStyle { BlendControlButtonStyle() }
}

extension ButtonStyle where Self == BlendQuietButtonStyle {
    static var blendQuiet: BlendQuietButtonStyle { BlendQuietButtonStyle() }
}

extension ButtonStyle where Self == BlendDangerButtonStyle {
    static var blendDanger: BlendDangerButtonStyle { BlendDangerButtonStyle() }
}
