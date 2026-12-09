import Charts
import MathCore
import SwiftUI

/// Accuracy, speed, levels, the practice calendar, personal bests, strengths and weaknesses, and slips.
struct MathProgressView: View {
    let model: MathModel

    @State private var range: DashboardRange = .last30
    @State private var dashboard: DashboardSnapshot?
    @State private var selectedLevel: MathSelectedLevel?
    @State private var pendingPractice: Int?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Range", selection: $range) {
                        Text("30 days").tag(DashboardRange.last30)
                        Text("90 days").tag(DashboardRange.last90)
                        Text("All time").tag(DashboardRange.all)
                    }
                    .pickerStyle(.segmented)

                    if let dashboard {
                        MathProgressContent(model: model, d: dashboard) { selectedLevel = MathSelectedLevel(stat: $0) }
                    } else {
                        BlendLoadingView()
                            .frame(minHeight: 300)
                    }
                }
                .padding(Blend.pad)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .refreshable { load() }
            .mathScreen("Progress")
        }
        .onAppear { load() }
        .onChange(of: range) { _, _ in load() }
        .onChange(of: model.revision) { _, _ in load() }
        .sheet(item: $selectedLevel, onDismiss: { startPendingPractice() }) { selection in
            MathLevelDetailSheet(stat: selection.stat) {
                pendingPractice = selection.stat.level
                selectedLevel = nil
            }
        }
    }

    /// Focus mode opens once the level sheet is gone, so two presentations never overlap.
    private func startPendingPractice() {
        guard let level = pendingPractice else { return }
        pendingPractice = nil
        model.startEndless(.fixed(level))
    }

    private func load() {
        do {
            dashboard = try model.training.getDashboard(range)
        } catch {
            model.report(error)
        }
    }
}

/// The level whose detail sheet is open.
private struct MathSelectedLevel: Identifiable {
    let stat: LevelStat
    var id: Int { stat.level }
}

private struct MathProgressContent: View {
    let model: MathModel
    let d: DashboardSnapshot
    let selectLevel: @MainActor (LevelStat) -> Void

    @Environment(\.moduleAccent) private var accent

    static let emptyText = "Practice a few sessions to see this."

    private var hasData: Bool { d.answered > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            tiles
            levelsCard
            calendarCard
            accuracyCard
            speedCard
            insightsCard(
                title: "Strengths",
                rows: d.strengths.map { ($0.label, "\(MathFormat.percent($0.accuracy)) · \(MathFormat.count($0.n, "answer", "answers"))", $0.accuracy) },
                empty: hasData ? "Nothing at 90% or higher in this range yet." : Self.emptyText,
                tint: Blend.gain
            )
            insightsCard(
                title: "Needs work",
                rows: d.weaknesses.map { item -> (String, String, Double) in
                    let about = item.kind == .factPair ? "about " : ""
                    return (item.label, "\(MathFormat.percent(item.accuracy)) · \(about)\(MathFormat.count(item.n, "answer", "answers"))", item.accuracy)
                },
                empty: hasData ? "Nothing below 90% in this range." : Self.emptyText,
                tint: Blend.warning
            )
            insightsCard(
                title: "Common slips",
                rows: d.mistakes.map { ($0.label, "\(MathFormat.percent($0.share)) · \(MathFormat.count($0.count, "slip", "slips"))", $0.share) },
                empty: hasData ? "No mistakes in this range." : Self.emptyText,
                tint: nil
            )
            improvementCard
            bestsCard
        }
    }

    // MARK: Tiles

    private var tiles: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 16) {
            GridRow {
                MathStat(title: "Answered", value: MathFormat.n(d.answered))
                MathStat(title: "Accuracy", value: MathFormat.percent(d.accuracy))
            }
            GridRow {
                MathStat(title: "Median time", value: MathFormat.seconds(d.medianCorrectMs))
                MathStat(title: "Streak", value: d.currentStreak == 0 ? "0" : MathFormat.days(d.currentStreak))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .blendCard()
    }

    // MARK: Levels

    private var levelsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            BlendSectionHeading(title: "Levels", detail: "Select a level to see its numbers or to practice it.")
            MathLevelGrid(levels: d.levels) { level in
                if let stat = d.levels.first(where: { $0.level == level }) {
                    selectLevel(stat)
                }
            }
        }
        .blendCard()
    }

    // MARK: Calendar

    private var calendarCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            BlendSectionHeading(title: "Daily practice")
            MathCalendarHeatmap(days: d.calendar)
            HStack(spacing: 14) {
                legend(Blend.raised, "None")
                legend(accent.opacity(0.35), "Started")
                legend(accent, "Completed")
            }
            .font(.caption)
            .foregroundStyle(Blend.muted)
        }
        .blendCard()
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
            Text(label)
        }
    }

    // MARK: Accuracy

    private var accuracyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            BlendSectionHeading(title: "Accuracy", detail: "Each day, with the 7-day rolling average.")
            if d.accuracySeries.contains(where: { $0.value != nil }) {
                Chart {
                    ForEach(d.accuracySeries, id: \.date) { point in
                        if let value = point.value {
                            PointMark(x: .value("Day", point.date.mathDate, unit: .day), y: .value("Accuracy", value))
                                .foregroundStyle(Blend.muted)
                                .symbolSize(18)
                        }
                    }
                    ForEach(d.accuracySeries, id: \.date) { point in
                        if let rolling = point.rolling {
                            LineMark(x: .value("Day", point.date.mathDate, unit: .day), y: .value("Rolling average", rolling))
                                .foregroundStyle(accent)
                                .lineStyle(StrokeStyle(lineWidth: 2.5))
                                .interpolationMethod(.monotone)
                        }
                    }
                }
                .chartYScale(domain: 0...1)
                .chartYAxis {
                    AxisMarks(values: [0, 0.5, 1]) { value in
                        AxisGridLine().foregroundStyle(Blend.line)
                        AxisValueLabel {
                            if let v = value.as(Double.self) { Text(MathFormat.percent(v)) }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .frame(height: 180)
                .accessibilityLabel("Accuracy chart")
                .accessibilityValue(accuracySummary)
            } else {
                emptyText(Self.emptyText)
            }
        }
        .blendCard()
    }

    private var accuracySummary: String {
        let last = d.accuracySeries.last { $0.rolling != nil }
        return "Latest 7-day average \(MathFormat.percent(last?.rolling))"
    }

    // MARK: Speed

    private struct SpeedPoint: Identifiable {
        let id: String
        let stage: String
        let date: Date
        let seconds: Double
    }

    private var speedPoints: [SpeedPoint] {
        d.speedSeries.flatMap { series in
            series.points.compactMap { point in
                point.rolling.map {
                    SpeedPoint(
                        id: "\(series.stage)-\(point.date.iso)",
                        stage: "Stage \(series.stage) \(LevelCatalog.stageNames[series.stage - 1])",
                        date: point.date.mathDate,
                        seconds: $0 / 1_000
                    )
                }
            }
        }
    }

    private var stageNames: [String] {
        (1...LevelCatalog.stageCount).map { "Stage \($0) \(LevelCatalog.stageNames[$0 - 1])" }
    }

    private var speedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            BlendSectionHeading(title: "Median solve time", detail: "Correct answers, 7-day rolling median, one line per stage.")
            let points = speedPoints
            if points.isEmpty {
                emptyText(Self.emptyText)
            } else {
                Chart(points) { point in
                    LineMark(x: .value("Day", point.date, unit: .day), y: .value("Seconds", point.seconds))
                        .foregroundStyle(by: .value("Stage", point.stage))
                        .interpolationMethod(.monotone)
                }
                .chartForegroundStyleScale(domain: stageNames, range: [accent, Blend.AccentDeep.math, Blend.text, Blend.muted])
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine().foregroundStyle(Blend.line)
                        AxisValueLabel {
                            if let v = value.as(Double.self) { Text("\(v.formatted(.number.precision(.fractionLength(0)))) s") }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .chartLegend(position: .bottom, alignment: .leading)
                .frame(height: 200)
                .accessibilityLabel("Median solve time chart, one line per stage")
            }
        }
        .blendCard()
    }

    // MARK: Insights

    private func insightsCard(title: String, rows: [(String, String, Double)], empty: String, tint: Color?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            BlendSectionHeading(title: title)
            if rows.isEmpty {
                emptyText(empty)
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    MathBarRow(label: row.0, value: row.1, fraction: row.2, tint: tint)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .blendCard()
    }

    // MARK: Improvement

    private var improvementCard: some View {
        let deltaText: String
        if let delta = d.accuracyDeltaPoints {
            deltaText = "\(delta >= 0 ? "+" : "−")\(abs(delta).formatted(.number.precision(.fractionLength(1)))) pts"
        } else {
            deltaText = MathFormat.none
        }
        let speedText = MathFormat.trend(d.speedRatio.map { $0 - 1 })
        return VStack(alignment: .leading, spacing: 14) {
            BlendSectionHeading(title: "Improvement")
            HStack(alignment: .top, spacing: 16) {
                MathStat(title: "Accuracy, last 14 days", value: deltaText, caption: "Compared with the 14 days before")
                MathStat(title: "Speed, last 14 days", value: speedText, caption: "Median correct time per level")
            }
            Text("Questions per week")
                .font(.footnote)
                .foregroundStyle(Blend.muted)
            if d.weekly.contains(where: { $0.count > 0 }) {
                Chart(d.weekly, id: \.weekStart) { week in
                    BarMark(x: .value("Week", week.weekStart.mathDate, unit: .weekOfYear), y: .value("Questions", week.count))
                        .foregroundStyle(accent)
                        .cornerRadius(3)
                }
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(Blend.line)
                        AxisValueLabel()
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .frame(height: 140)
                .accessibilityLabel("Questions per week")
                .accessibilityValue(d.weekly.map { "Week of \(MathFormat.shortDate($0.weekStart)): \($0.count)" }.joined(separator: ", "))
            } else {
                emptyText(Self.emptyText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .blendCard()
    }

    // MARK: Bests

    private var bestsCard: some View {
        let b = d.bests
        var rows: [(String, String)] = [
            ("Longest streak", b.longestStreak == 0 ? MathFormat.none : MathFormat.days(b.longestStreak)),
            ("Best endless run", b.bestEndlessRun == 0 ? MathFormat.none : "\(b.bestEndlessRun) correct in a row"),
            ("Perfect daily sets", "\(b.perfectDailySets)"),
            ("Most answers in one day", b.busiestDay.map {
                "\(MathFormat.n(b.busiestDayCount)) on \($0.mathDate.formatted(date: .numeric, time: .omitted))"
            } ?? MathFormat.none),
        ]
        rows += b.fastestByStage.map {
            ("Fastest correct · Stage \($0.stage) \(LevelCatalog.stageNames[$0.stage - 1])", MathFormat.seconds($0.fastestCorrectMs))
        }
        return VStack(alignment: .leading, spacing: 12) {
            BlendSectionHeading(title: "Personal bests")
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                BlendInfoRow(label: row.0, value: row.1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .blendCard()
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Blend.muted)
    }
}

/// The practice calendar: one column per week (Monday on top), newest week on the right.
private struct MathCalendarHeatmap: View {
    let days: [CalendarDay]
    @Environment(\.moduleAccent) private var accent

    private let cell: CGFloat = 14
    private let gap: CGFloat = 3

    var body: some View {
        let weeks = stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: gap) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    VStack(spacing: gap) {
                        ForEach(week, id: \.date) { day in
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(color(day))
                                .frame(width: cell, height: cell)
                        }
                    }
                }
            }
        }
        .defaultScrollAnchor(.trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Practice calendar")
        .accessibilityValue(summary)
    }

    private func color(_ day: CalendarDay) -> Color {
        switch day.state {
        case .none: Blend.raised
        case .started: accent.opacity(0.35)
        case .completed: accent.opacity(0.55 + 0.45 * (day.accuracy ?? 1))
        }
    }

    private var summary: String {
        let completed = days.filter { $0.state == .completed }.count
        let started = days.filter { $0.state == .started }.count
        return "\(completed) daily sets completed and \(started) started in the last \(days.count) days"
    }
}

/// A level's numbers in this range, and a way to practice it.
private struct MathLevelDetailSheet: View {
    let stat: LevelStat
    let practice: @MainActor () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let definition = LevelCatalog.get(stat.level)
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(definition.description)
                    .font(.subheadline)
                    .foregroundStyle(Blend.muted)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    BlendInfoRow(label: "Answered in this range", value: MathFormat.n(stat.n))
                    BlendInfoRow(label: "Accuracy", value: MathFormat.percent(stat.accuracy))
                    BlendInfoRow(
                        label: "Median time",
                        value: "\(MathFormat.seconds(stat.medianMs)) (target \(MathFormat.seconds(definition.targetMedianMs)))"
                    )
                    BlendInfoRow(label: "Mastery", value: MathFormat.percent(stat.mastery))
                }
                .blendCard()
                Spacer(minLength: 0)
                Button("Practice Level \(stat.level)") { practice() }
                    .buttonStyle(.blendPrimary)
            }
            .padding(Blend.pad)
            .blendScreen()
            .navigationTitle("Level \(stat.level) — \(definition.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
