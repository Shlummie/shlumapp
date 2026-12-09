import MathCore
import SwiftUI

/// The summary after a daily set or an endless session, with the mistakes and their worked steps.
struct MathResultsView: View {
    let model: MathModel
    let sessionID: UUID
    let keepPracticing: @MainActor (EndlessConfig) -> Void

    @State private var summary: SessionSummary?
    @State private var streak = 0
    @State private var failed = false
    @State private var expanded: Set<Int> = []
    @Environment(\.moduleAccent) private var accent

    var body: some View {
        NavigationStack {
            Group {
                if let summary {
                    content(summary)
                } else if failed {
                    BlendEmptyState(
                        symbol: "exclamationmark.triangle",
                        title: "Results are not available",
                        message: "The session could not be read."
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    BlendLoadingView()
                }
            }
            .blendScreen()
            .navigationTitle("Results")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Blend.ground, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { model.closeLaunch() }
                        .accessibilityIdentifier("math.results.done")
                }
            }
        }
        .task(id: sessionID) { load() }
    }

    private func load() {
        do {
            summary = try model.training.getSummary(sessionID)
            streak = try model.training.getStreaks().current
        } catch {
            failed = true
        }
    }

    // MARK: Content

    private func content(_ s: SessionSummary) -> some View {
        let isDaily = s.mode == .daily
        let accuracy = s.answered == 0 ? nil : Double(s.correct) / Double(s.answered)
        let mistakes = isDaily ? s.mistakes : Array(s.mistakes.suffix(10).reversed())
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title(s))
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Blend.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(MathFormat.longDate(s.localDate))
                        .font(.subheadline)
                        .foregroundStyle(Blend.muted)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("\(s.correct) / \(s.answered)")
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Blend.text)
                    Text("\(MathFormat.percent(accuracy)) accuracy")
                        .font(.headline)
                        .foregroundStyle(accent)
                    if isDaily, !s.slots.isEmpty {
                        Text(s.slots.map { "\(MathFormat.slotName($0.slot)) \($0.correct)/\($0.total)" }.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(Blend.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .blendCard()
                .accessibilityElement(children: .combine)

                if isDaily {
                    masteryCard(s)
                } else {
                    endlessStats(s)
                }

                if let top = s.levelUps.max() {
                    Label("Level \(top) unlocked", systemImage: "arrow.up.circle.fill")
                        .font(.headline)
                        .foregroundStyle(accent)
                }

                if streak > 0 {
                    Label("\(streak)-day streak", systemImage: "flame.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Blend.text)
                }

                if !mistakes.isEmpty {
                    BlendSectionHeading(title: isDaily ? "Mistakes" : "Last mistakes")
                    VStack(spacing: 0) {
                        ForEach(Array(mistakes.enumerated()), id: \.offset) { index, mistake in
                            mistakeRow(mistake, index: index)
                            if index < mistakes.count - 1 {
                                Divider().overlay(Blend.line)
                            }
                        }
                    }
                    .blendCard()
                }

                if !isDaily, let config = s.endlessConfig, config.adaptive {
                    Button("Keep practicing") {
                        var next = config
                        next.startLevel = model.training.progressionLevel
                        keepPracticing(next)
                    }
                    .buttonStyle(.blendPrimary)
                    Button("Done") { model.closeLaunch() }
                        .buttonStyle(.blendControl)
                } else {
                    Button("Done") { model.closeLaunch() }
                        .buttonStyle(.blendPrimary)
                }
            }
            .padding(Blend.pad)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }

    private func title(_ s: SessionSummary) -> String {
        if s.mode == .daily {
            return s.status == .completed ? "Daily practice complete" : "Daily practice"
        }
        return "Endless session"
    }

    private func masteryCard(_ s: SessionSummary) -> some View {
        let level = s.progressLevel ?? 1
        let before = s.masteryBefore ?? 0
        let after = s.masteryAfter ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            Text("Level \(level) — mastery \(MathFormat.percent(before)) → \(MathFormat.percent(after))")
                .font(.headline)
                .foregroundStyle(Blend.text)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Blend.raised)
                    Capsule().fill(accent).frame(width: proxy.size.width * min(max(after, 0), 1))
                    Capsule().fill(accent.opacity(0.45)).frame(width: proxy.size.width * min(max(before, 0), 1))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .blendCard()
        .accessibilityElement(children: .combine)
    }

    private func endlessStats(_ s: SessionSummary) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 16) {
            GridRow {
                MathStat(title: "Solved", value: MathFormat.n(s.answered))
                MathStat(title: "Best streak", value: "\(s.bestStreak)")
            }
            GridRow {
                MathStat(title: "Median time", value: MathFormat.seconds(s.medianCorrectMs))
                MathStat(
                    title: "Levels practiced",
                    value: s.levelsPracticed.isEmpty ? MathFormat.none : s.levelsPracticed.map(String.init).joined(separator: ", ")
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .blendCard()
    }

    private func mistakeRow(_ mistake: MistakeEntry, index: Int) -> some View {
        let problem = MathFormat.problem(mistake.problem, culture: model.culture)
        let spoken = MathFormat.spoken(mistake.problem, culture: model.culture)
        let given = MathFormat.n(mistake.given)
        let expected = MathFormat.n(mistake.expected)
        let label = MistakeClassifier.label(mistake.error)
        let isExpanded = expanded.contains(index)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(problem)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(Blend.text)
                    HStack(spacing: 8) {
                        Text(given)
                            .strikethrough(color: Blend.loss)
                            .foregroundStyle(Blend.muted)
                        Text(expected)
                            .foregroundStyle(Blend.text)
                    }
                    .font(.subheadline.monospacedDigit())
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(Blend.muted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(spoken): you answered \(given), the answer is \(expected). \(label).")
                Spacer(minLength: 8)
                Button(isExpanded ? "Hide steps" : "Show steps") {
                    if isExpanded {
                        expanded.remove(index)
                    } else {
                        expanded.insert(index)
                    }
                }
                .buttonStyle(.blendQuiet)
            }
            if isExpanded {
                MathExplanationView(explanation: ExplanationBuilder.build(mistake.problem, culture: model.culture))
            }
        }
        .padding(.vertical, 10)
    }
}
