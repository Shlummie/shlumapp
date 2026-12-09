import MathCore
import SwiftUI

/// Endless practice: adaptive, at a chosen level, one of the five focused drills, or a technique.
struct MathPracticeView: View {
    let model: MathModel

    @State private var chosen: EndlessConfig = .fixed(1)
    @State private var levels: [LevelStat] = []
    @Environment(\.moduleAccent) private var accent

    var body: some View {
        NavigationStack {
            List {
                adaptiveSection
                levelSection
                drillsSection
                techniquesSection
                optionsSection
            }
            .scrollContentBackground(.hidden)
            .mathScreen("Practice")
        }
        .onAppear { load() }
        .onChange(of: model.revision) { _, _ in load() }
    }

    private var adaptiveSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text("Adaptive practice")
                    .font(.headline)
                    .foregroundStyle(Blend.text)
                Text("Starts at Level \(model.training.progressionLevel). Master it and you move straight on to the next level. A rough patch eases off for a while.")
                    .font(.subheadline)
                    .foregroundStyle(Blend.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Start adaptive") { model.startAdaptive() }
                    .buttonStyle(.blendPrimary)
                    .accessibilityIdentifier("math.practice.adaptive")
            }
            .padding(.vertical, 6)
        } header: {
            Text("Endless")
        }
        .listRowBackground(Blend.surface)
    }

    private var levelSection: some View {
        Section {
            Toggle("Lock difficulty", isOn: Binding(
                get: { !chosen.adaptive },
                set: { locked in update { $0.adaptive = !locked } }
            ))
            MathLevelGrid(levels: levels, selected: chosen.startLevel) { level in
                update { $0.startLevel = level }
            }
            .padding(.vertical, 6)
            VStack(alignment: .leading, spacing: 10) {
                let level = LevelCatalog.get(chosen.startLevel)
                Text("\(level.name): \(level.description)")
                    .font(.footnote)
                    .foregroundStyle(Blend.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Start at Level \(chosen.startLevel)") { model.startEndless(chosen) }
                    .buttonStyle(.blendControl)
            }
            .padding(.vertical, 6)
        } header: {
            Text("Choose a level")
        } footer: {
            Text("Any level is open. Lock the difficulty to stay on it.")
        }
        .listRowBackground(Blend.surface)
    }

    private var drillsSection: some View {
        Section {
            ForEach(MathFormat.drills, id: \.self) { drill in
                Button {
                    model.startEndless(EndlessConfig(
                        adaptive: true,
                        startLevel: model.training.progressionLevel,
                        drill: drill,
                        shortcutFilter: .none
                    ))
                } label: {
                    drillRow(drill)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(SkillAreas.drillLabel(drill)). \(MathFormat.drillDescription(drill))")
            }
        } header: {
            Text("Focused drills")
        }
        .listRowBackground(Blend.surface)
    }

    private func drillRow(_ drill: DrillKind) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: MathFormat.drillSymbol(drill))
                .font(.title3)
                .foregroundStyle(accent)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(SkillAreas.drillLabel(drill))
                    .font(.headline)
                    .foregroundStyle(Blend.text)
                Text(MathFormat.drillDescription(drill))
                    .font(.subheadline)
                    .foregroundStyle(Blend.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Blend.faint)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private var techniquesSection: some View {
        Section {
            ForEach(TechniqueCatalog.all, id: \.id) { technique in
                Button {
                    model.startEndless(EndlessConfig(
                        adaptive: true,
                        startLevel: model.training.progressionLevel,
                        drill: technique.practice.drill,
                        shortcutFilter: technique.practice.filter
                    ))
                } label: {
                    techniqueRow(technique)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Practice \(technique.title)")
            }
        } header: {
            Text("Practice a technique")
        } footer: {
            Text("The Techniques tab explains each one with a worked example.")
        }
        .listRowBackground(Blend.surface)
    }

    private func techniqueRow(_ technique: Technique) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(technique.title)
                    .foregroundStyle(Blend.text)
                Text(technique.practice.drill.map(SkillAreas.drillLabel) ?? "Adaptive")
                    .font(.footnote)
                    .foregroundStyle(Blend.muted)
            }
            Spacer(minLength: 8)
            Image(systemName: "play.fill")
                .font(.footnote)
                .foregroundStyle(accent)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Blend.minTarget)
        .contentShape(Rectangle())
    }

    private var optionsSection: some View {
        Section {
            Toggle("Show response time after each answer", isOn: Binding(
                get: { model.settings.showResponseTime },
                set: { show in model.updateSettings { $0.showResponseTime = show } }
            ))
        } header: {
            Text("Options")
        } footer: {
            Text("Endless mode shows how long each correct answer took.")
        }
        .listRowBackground(Blend.surface)
    }

    private func load() {
        let progression = model.training.progressionLevel
        let last = model.settings.lastEndlessConfig
        chosen = EndlessConfig(
            adaptive: last?.adaptive ?? true,
            startLevel: last?.startLevel ?? progression,
            drill: nil,
            shortcutFilter: .none
        )
        do {
            levels = try model.training.getLevelOverview()
        } catch {
            model.report(error)
        }
    }

    /// Remembers the chosen level and mode for next time, as the PC app does.
    private func update(_ change: (inout EndlessConfig) -> Void) {
        var next = chosen
        change(&next)
        next.drill = nil
        next.shortcutFilter = .none
        chosen = next
        model.updateSettings { $0.lastEndlessConfig = next }
    }
}
