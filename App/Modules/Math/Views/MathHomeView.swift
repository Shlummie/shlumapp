import Charts
import MathCore
import SwiftUI

/// Today's daily set, the current level, the streak, and a quick way into endless practice.
struct MathHomeView: View {
    let model: MathModel
    @Environment(\.moduleAccent) private var accent

    var body: some View {
        NavigationStack {
            ScrollView {
                if let home = model.home {
                    content(home)
                        .padding(Blend.pad)
                        .frame(maxWidth: 640)
                        .frame(maxWidth: .infinity)
                } else {
                    BlendLoadingView()
                        .frame(minHeight: 300)
                }
            }
            .refreshable { model.refresh() }
            .mathScreen("Math")
        }
        .onAppear { model.refresh() }
    }

    private func content(_ home: HomeSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            greeting(home)
            levelCard(home)
            dailyCard(home)
            endlessCard(home)
            stats(home)
        }
    }

    private func greeting(_ home: HomeSnapshot) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(MathFormat.greeting(Date()))
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Blend.text)
                Text(Date().formatted(date: .complete, time: .omitted))
                    .font(.subheadline)
                    .foregroundStyle(Blend.muted)
            }
            Spacer(minLength: 8)
            if home.currentStreak > 0 {
                Label("\(home.currentStreak)-day streak", systemImage: "flame.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Blend.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Blend.raised, in: Capsule())
            }
        }
    }

    private func levelCard(_ home: HomeSnapshot) -> some View {
        let level = home.level
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Stage \(level.stage) · \(level.stageName)")
                    .font(.subheadline)
                    .foregroundStyle(Blend.muted)
                Spacer()
                Text("\(MathFormat.percent(home.mastery)) mastered")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Blend.muted)
            }
            Text("Level \(level.number) — \(level.name)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Blend.text)
                .accessibilityAddTraits(.isHeader)
            Text(level.description)
                .font(.subheadline)
                .foregroundStyle(Blend.muted)
                .fixedSize(horizontal: false, vertical: true)
            MathLevelSegments(progressionLevel: home.progressionLevel, mastery: home.mastery)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .blendCard()
    }

    private func dailyCard(_ home: HomeSnapshot) -> some View {
        let daily = home.daily
        let status: String
        let action: String
        switch daily.state {
        case .inProgress:
            status = "Resume · \(daily.answered) of \(daily.total)"
            action = "Resume daily set"
        case .completed:
            status = "Done today · \(daily.correct)/\(daily.total)"
            action = "See today's results"
        case .notStarted:
            status = "\(daily.total) questions · untimed"
            action = "Start daily set"
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Daily practice")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Blend.text)
                    Text(status)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Blend.muted)
                }
                Spacer()
                Image(systemName: daily.state == .completed ? "checkmark.seal.fill" : "calendar")
                    .font(.title2)
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
            }
            if daily.state == .inProgress, daily.total > 0 {
                ProgressView(value: Double(daily.answered), total: Double(daily.total))
                    .tint(accent)
                    .accessibilityLabel("\(daily.answered) of \(daily.total) answered")
            }
            Button(action) { model.startDaily() }
                .buttonStyle(.blendPrimary)
                .accessibilityIdentifier("math.home.daily")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .blendCard()
    }

    private func endlessCard(_ home: HomeSnapshot) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Endless")
                    .font(.headline)
                    .foregroundStyle(Blend.text)
                Text("Adaptive · Level \(home.progressionLevel)")
                    .font(.subheadline)
                    .foregroundStyle(Blend.muted)
            }
            Spacer()
            Button("Start") { model.startAdaptive() }
                .buttonStyle(.blendQuiet)
                .accessibilityLabel("Start endless, adaptive at level \(home.progressionLevel)")
                .accessibilityIdentifier("math.home.endless")
        }
        .blendCard()
    }

    private func stats(_ home: HomeSnapshot) -> some View {
        let daily = home.daily
        let today: (String, String)
        switch daily.state {
        case .inProgress: today = ("\(daily.answered)/\(daily.total)", "Daily set in progress")
        case .completed: today = ("\(daily.correct)/\(daily.total)", "Daily set done")
        case .notStarted: today = ("Not started", "\(daily.total) questions waiting")
        }
        let streakValue = home.longestStreak == 0 ? MathFormat.none : MathFormat.days(home.currentStreak)
        let streakCaption = home.longestStreak == 0 ? "Finish a daily set to start one" : "Best \(home.longestStreak)"
        let weekCaption = home.weekAnswered == 0
            ? "No answers yet"
            : "\(MathFormat.n(home.weekAnswered)) answered · \(MathFormat.trend(home.weekSpeedChange))"

        return VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                MathStat(title: "Today", value: today.0, caption: today.1)
                MathStat(title: "Streak", value: streakValue, caption: streakCaption)
            }
            .blendCard()
            VStack(alignment: .leading, spacing: 10) {
                MathStat(title: "Last 7 days", value: MathFormat.percent(home.weekAccuracy), caption: weekCaption)
                weekChart(home.weekDailyAccuracy)
            }
            .blendCard()
        }
    }

    /// Accuracy of each of the last seven days, oldest first; days without answers are gaps.
    private func weekChart(_ values: [Double?]) -> some View {
        let days = values.indices.map { String($0) }
        let points: [(day: String, accuracy: Double)] = values.enumerated().compactMap { index, value in
            value.map { (day: String(index), accuracy: $0) }
        }
        return Chart {
            ForEach(points, id: \.day) { point in
                BarMark(x: .value("Day", point.day), y: .value("Accuracy", point.accuracy))
                    .foregroundStyle(accent)
                    .cornerRadius(3)
            }
        }
        .chartXScale(domain: days)
        .chartYScale(domain: 0...1)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 48)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Accuracy over the last seven days")
        .accessibilityValue(values.map { MathFormat.percent($0) }.joined(separator: ", "))
    }
}
