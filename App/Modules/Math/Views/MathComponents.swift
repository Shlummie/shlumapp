import MathCore
import SwiftUI

/// A worked solution: the technique title, then the steps indented by depth; the last step is the answer.
struct MathExplanationView: View {
    let explanation: Explanation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(explanation.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Blend.text)
            ForEach(Array(explanation.steps.enumerated()), id: \.offset) { index, step in
                Text(step.text)
                    .font(.body.monospacedDigit())
                    .fontWeight(index == explanation.steps.count - 1 ? .semibold : .regular)
                    .foregroundStyle(step.indent > 0 ? Blend.muted : Blend.text)
                    .padding(.leading, CGFloat(step.indent) * 20)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Blend.raised, in: RoundedRectangle(cornerRadius: Blend.controlRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(explanation.title). \(explanation.steps.map(\.text).joined(separator: ". "))")
    }
}

/// Twenty level segments in four stage groups, the current level partly filled by its mastery.
struct MathLevelSegments: View {
    let progressionLevel: Int
    let mastery: Double
    @Environment(\.moduleAccent) private var accent

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(1...LevelCatalog.stageCount, id: \.self) { stage in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 3) {
                        ForEach(1...LevelCatalog.levelsPerStage, id: \.self) { stageLevel in
                            segment(LevelCatalog.number(stage: stage, stageLevel: stageLevel))
                        }
                    }
                    Text(LevelCatalog.stageNames[stage - 1])
                        .font(.caption2)
                        .foregroundStyle(Blend.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(progressionLevel) of \(LevelCatalog.levelCount), \(MathFormat.percent(mastery)) mastered")
    }

    private func segment(_ number: Int) -> some View {
        let fill: Double = number < progressionLevel ? 1 : number == progressionLevel ? min(max(mastery, 0), 1) : 0
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Blend.raised)
                Capsule().fill(accent).frame(width: proxy.size.width * fill)
            }
        }
        .frame(height: 8)
    }
}

/// A big number with a small caption, for the stat rows on Home, Progress, and Results.
struct MathStat: View {
    let title: String
    let value: String
    var caption: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(Blend.muted)
            Text(value)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Blend.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(Blend.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A label, a value, and a thin bar for its fraction: strengths, weaknesses, and slips.
struct MathBarRow: View {
    let label: String
    let value: String
    let fraction: Double
    var tint: Color?
    @Environment(\.moduleAccent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(Blend.text)
                Spacer(minLength: 8)
                Text(value)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Blend.muted)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Blend.raised)
                    Capsule().fill(tint ?? accent).frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value)")
    }
}

/// The on-screen number pad: digits, delete, and the Check/Next key.
struct MathNumberPad: View {
    let enterTitle: String
    let enterLabel: String
    let digitsEnabled: Bool
    let onDigit: @MainActor (String) -> Void
    let onDelete: @MainActor () -> Void
    let onEnter: @MainActor () -> Void

    private let rows = [["7", "8", "9"], ["4", "5", "6"], ["1", "2", "3"]]

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { digit in
                        digitKey(digit)
                    }
                }
            }
            GridRow {
                Button { onDelete() } label: {
                    Image(systemName: "delete.left")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.blendControl)
                .disabled(!digitsEnabled)
                .accessibilityLabel("Delete")
                digitKey("0")
                Button { onEnter() } label: {
                    Text(enterTitle)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.blendPrimary)
                .accessibilityLabel(enterLabel)
                .accessibilityIdentifier("math.pad.enter")
            }
        }
    }

    private func digitKey(_ digit: String) -> some View {
        Button {
            onDigit(digit)
        } label: {
            Text(digit)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.blendControl)
        .disabled(!digitsEnabled)
        .accessibilityIdentifier("math.pad.\(digit)")
    }
}

/// Chooses an endless configuration: lock the difficulty or let it adapt, the level, and optionally a drill.
struct MathDifficultyPicker: View {
    @Binding var config: EndlessConfig
    let levels: [LevelStat]
    var showDrills = true

    var body: some View {
        Section {
            Toggle("Lock difficulty", isOn: Binding(
                get: { !config.adaptive },
                set: { config.adaptive = !$0 }
            ))
        } footer: {
            Text(config.adaptive
                ? "Off: the level adapts to your last six answers and moves up when you master your level."
                : "On: every question stays at the chosen level.")
        }
        .listRowBackground(Blend.surface)

        Section {
            MathLevelGrid(levels: levels, selected: config.startLevel) { level in
                config.startLevel = level
            }
            .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
        } header: {
            Text("Level")
        } footer: {
            let level = LevelCatalog.get(config.startLevel)
            Text("Level \(level.number), \(level.name): \(level.description)")
        }
        .listRowBackground(Blend.surface)

        if showDrills {
            Section {
                Picker("Focused drill", selection: Binding(
                    get: { config.drill },
                    set: { drill in
                        config.drill = drill
                        if drill != .shortcut { config.shortcutFilter = .none }
                    }
                )) {
                    Text("Off").tag(DrillKind?.none)
                    ForEach(MathFormat.drills, id: \.self) { drill in
                        Text(SkillAreas.drillLabel(drill)).tag(DrillKind?.some(drill))
                    }
                }
                if config.drill == .shortcut {
                    Picker("Shortcut type", selection: Binding(
                        get: { MathFormat.shortcutFilters.firstIndex { $0.filter == config.shortcutFilter } ?? 0 },
                        set: { config.shortcutFilter = MathFormat.shortcutFilters[$0].filter }
                    )) {
                        ForEach(MathFormat.shortcutFilters.indices, id: \.self) { index in
                            Text(MathFormat.shortcutFilters[index].name).tag(index)
                        }
                    }
                }
            } footer: {
                Text("A drill replaces the level choice; the level still sets its stage.")
            }
            .listRowBackground(Blend.surface)
        }
    }
}

/// The twenty levels in stage rows. Completed levels are filled, the current one is outlined.
struct MathLevelGrid: View {
    let levels: [LevelStat]
    var selected: Int?
    let onSelect: @MainActor (Int) -> Void
    @Environment(\.moduleAccent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(1...LevelCatalog.stageCount, id: \.self) { stage in
                VStack(alignment: .leading, spacing: 6) {
                    Text("Stage \(stage) · \(LevelCatalog.stageNames[stage - 1]) · \(LevelCatalog.stageShapes[stage - 1])")
                        .font(.caption)
                        .foregroundStyle(Blend.muted)
                    HStack(spacing: 6) {
                        ForEach(1...LevelCatalog.levelsPerStage, id: \.self) { stageLevel in
                            cell(LevelCatalog.number(stage: stage, stageLevel: stageLevel))
                        }
                    }
                }
            }
        }
    }

    private func stat(_ level: Int) -> LevelStat? {
        levels.first { $0.level == level }
    }

    private func cell(_ level: Int) -> some View {
        let stat = stat(level)
        let state = stat?.state ?? .open
        let isSelected = selected == level
        return Button {
            onSelect(level)
        } label: {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(state == .completed ? accent : Blend.raised)
                if state == .current, let mastery = stat?.mastery {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(accent.opacity(0.35))
                            .frame(height: proxy.size.height * min(max(mastery, 0), 1))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                Text("\(level)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(state == .completed ? Blend.ground : Blend.text)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minHeight: Blend.minTarget)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected || state == .current ? accent : Color.clear, lineWidth: isSelected ? 3 : 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel(level, state: state, mastery: stat?.mastery))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func accessibilityLabel(_ level: Int, state: LevelState, mastery: Double?) -> String {
        let name = LevelCatalog.get(level).name
        let stateText: String
        switch state {
        case .completed: stateText = "completed"
        case .current: stateText = "current, \(MathFormat.percent(mastery)) mastered"
        case .open: stateText = "open"
        }
        return "Level \(level), \(name), \(stateText)"
    }
}
