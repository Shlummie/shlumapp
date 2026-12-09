import Foundation
import Testing
@testable import MathCore

@Suite struct StatisticsCalculatorTests {
    static let today = DateOnly(year: 2026, month: 3, day: 18)
    var today: DateOnly { Self.today }

    @Test func streakCountsToYesterdayWhenTodayIsOpen() {
        let streaks = StreakCalculator.compute([today.addingDays(-1), today.addingDays(-2), today.addingDays(-3)], today: today)
        #expect(streaks == Streaks(current: 3, longest: 3))
    }

    @Test func streakIncludesToday() {
        #expect(StreakCalculator.compute([today, today.addingDays(-1)], today: today) == Streaks(current: 2, longest: 2))
    }

    @Test func gapBreaksTheStreak() {
        #expect(StreakCalculator.compute([today, today.addingDays(-2)], today: today) == Streaks(current: 1, longest: 1))
        #expect(StreakCalculator.compute([today.addingDays(-2)], today: today) == Streaks(current: 0, longest: 1))
    }

    @Test func longestStreakIsTheMaximumRun() {
        let dates = (10..<15).map { today.addingDays(-$0) } + [today, today.addingDays(-1)]
        #expect(StreakCalculator.compute(dates, today: today) == Streaks(current: 2, longest: 5))
    }

    @Test func emptyDataGivesEmptySeriesAndNils() {
        let input = DashboardInput(attempts: [], dailyDays: [], progressionLevel: 1, masteredLevels: [], today: today)
        for range in DashboardRange.allCases {
            let d = StatisticsCalculator.dashboard(input, range: range)
            #expect(d.answered == 0)
            #expect(d.accuracy == nil)
            #expect(d.medianCorrectMs == nil)
            #expect(d.accuracySeries.isEmpty)
            #expect(d.speedSeries.isEmpty)
            #expect(d.strengths.isEmpty)
            #expect(d.weaknesses.isEmpty)
            #expect(d.mistakes.isEmpty)
            #expect(d.accuracyDeltaPoints == nil)
            #expect(d.speedRatio == nil)
            #expect(d.levels.count == 20)
            #expect(d.levels[0].state == .current)
            #expect(d.calendar.allSatisfy { $0.state == .none })
            #expect(d.weekly.allSatisfy { $0.count == 0 })
            #expect(d.bests.busiestDay == nil)
        }

        let home = StatisticsCalculator.home(
            progressionLevel: 1, completedLevels: 0, mastery: 0,
            daily: DailyStatus(state: .notStarted, sessionId: nil, answered: 0, correct: 0, total: 20),
            dailyDays: [], recentAttempts: [], today: today)
        #expect(home.weekAccuracy == nil)
        #expect(home.weekSpeedChange == nil)
        #expect(home.weekDailyAccuracy.count == 7)
        #expect(home.weekDailyAccuracy.allSatisfy { $0 == nil })
    }

    @Test func rollingAccuracyPoolsTheLastSevenDays() {
        let attempts = many(today.addingDays(-2), 4, correct: 4, level: 9) + many(today, 4, correct: 0, level: 9)
        let d = StatisticsCalculator.dashboard(
            DashboardInput(attempts: attempts, dailyDays: [], progressionLevel: 9, masteredLevels: [], today: today), range: .last30)
        #expect(d.accuracySeries.count == 30)
        let last = d.accuracySeries[d.accuracySeries.count - 1]
        #expect(last.date == today)
        #expect(last.value == 0)
        #expect(last.rolling == 0.5)
        #expect(d.accuracySeries[d.accuracySeries.count - 2].value == nil)
        #expect(d.accuracySeries[d.accuracySeries.count - 2].rolling == 1.0)
        #expect(d.speedSeries.count == 1)
        #expect(d.speedSeries.first?.stage == 2)
    }

    @Test func improvementNeedsTwentyAttemptsInBothWindows() throws {
        let previous = many(today.addingDays(-20), 20, correct: 10, level: 9, ms: 10_000)
        let thin = many(today.addingDays(-1), 19, correct: 19, level: 9, ms: 5_000)
        let d1 = StatisticsCalculator.dashboard(
            DashboardInput(attempts: previous + thin, dailyDays: [], progressionLevel: 9, masteredLevels: [], today: today), range: .all)
        #expect(d1.accuracyDeltaPoints == nil)

        let enough = many(today.addingDays(-1), 20, correct: 20, level: 9, ms: 5_000)
        let d2 = StatisticsCalculator.dashboard(
            DashboardInput(attempts: previous + enough, dailyDays: [], progressionLevel: 9, masteredLevels: [], today: today), range: .all)
        #expect(abs(try #require(d2.accuracyDeltaPoints) - 50) < 1e-6)
        #expect(abs(try #require(d2.speedRatio) - 0.5) < 1e-6)
    }

    @Test func speedRatioNeedsFiveCorrectPerLevelInBothWindows() {
        let last = many(today, 4, correct: 4, level: 9, ms: 5_000)
        let prev = many(today.addingDays(-20), 10, correct: 10, level: 9, ms: 10_000)
        #expect(StatisticsCalculator.speedRatio(last: last, prev: prev, minCorrect: 5) == nil)
    }

    @Test func calendarAndBestsReflectDailySets() {
        let days = [
            DailyDayRecord(date: today.addingDays(-1), sessionId: UUID(), status: .completed, answered: 20, correct: 20, total: 20),
            DailyDayRecord(date: today, sessionId: UUID(), status: .active, answered: 5, correct: 4, total: 20),
        ]
        let d = StatisticsCalculator.dashboard(
            DashboardInput(attempts: [], dailyDays: days, progressionLevel: 1, masteredLevels: [], today: today), range: .last30)
        #expect(d.calendar[d.calendar.count - 2].state == .completed)
        #expect(d.calendar[d.calendar.count - 2].accuracy == 1.0)
        #expect(d.calendar[d.calendar.count - 1].state == .started)
        #expect(d.bests.perfectDailySets == 1)
        #expect(d.bests.longestStreak == 1)
        #expect(d.currentStreak == 1)
        #expect(d.calendar[0].date.dayOfWeek == 1, "The calendar starts on a Monday.")
        #expect(d.calendar.count == 7 * 25 + StatisticsCalculator.weekStart(today).dayNumber.distance(to: today.dayNumber) + 1)
    }

    @Test func mistakeSharesAddUp() {
        var attempts = many(today, 4, correct: 0, level: 9)
        attempts[0].errorKind = .carry
        let d = StatisticsCalculator.dashboard(
            DashboardInput(attempts: attempts, dailyDays: [], progressionLevel: 9, masteredLevels: [], today: today), range: .last30)
        #expect(abs(d.mistakes.map(\.share).reduce(0, +) - 1.0) < 1e-6)
        #expect(d.mistakes.first?.kind == .placeValue)
    }

    @Test func busiestDayAndBestRunAndWeekStart() {
        var endless = many(today.addingDays(-3), 6, correct: 6, level: 9)
        endless[3].isCorrect = false
        let d = StatisticsCalculator.dashboard(
            DashboardInput(attempts: endless + many(today, 2, correct: 2, level: 9), dailyDays: [], progressionLevel: 9, masteredLevels: [], today: today),
            range: .all)
        #expect(d.bests.busiestDay == today.addingDays(-3))
        #expect(d.bests.busiestDayCount == 6)
        #expect(d.bests.bestEndlessRun == 3)
        #expect(StatisticsCalculator.weekStart(today) == DateOnly(year: 2026, month: 3, day: 16))
    }

    private func many(_ date: DateOnly, _ n: Int, correct: Int, level: Int, ms: Int = 8_000) -> [AttemptRecord] {
        let session = UUID()
        let at = utc(date.year, date.month, date.day, 12, 0, 0)
        return (0..<n).map { i in
            let problem = Problem.multiply(47 + i, 36, level: level)
            let ok = i < correct
            return AttemptRecord(
                sessionId: session, position: i, mode: .endless, slot: .endless, problem: problem, expected: problem.answer,
                given: ok ? problem.answer : problem.answer * 10, givenText: "x", isCorrect: ok, responseMs: ms,
                errorKind: ok ? nil : .placeValue, answeredAtUtc: at.addingTimeInterval(Double(i)), localDate: date)
        }
    }
}
