import Foundation

public struct DashboardInput {
    public var attempts: [AttemptRecord]
    public var dailyDays: [DailyDayRecord]
    public var progressionLevel: Int
    public var masteredLevels: Set<Int>
    public var today: DateOnly

    public init(attempts: [AttemptRecord], dailyDays: [DailyDayRecord], progressionLevel: Int, masteredLevels: Set<Int>, today: DateOnly) {
        self.attempts = attempts
        self.dailyDays = dailyDays
        self.progressionLevel = progressionLevel
        self.masteredLevels = masteredLevels
        self.today = today
    }
}

/// Pure statistics over attempts and daily sets. Empty input gives empty series and nil values.
public enum StatisticsCalculator {
    public static let calendarWeeks = 26
    public static let volumeWeeks = 12
    private static let rollingDays = 7
    private static let improvementDays = 14
    private static let improvementMinAttempts = 20
    private static let improvementMinCorrect = 5
    private static let homeMinCorrect = 3
    private static let strengthMinAreaN = 8
    private static let strengthMinLevelN = 10

    /// Strengths are at or above this accuracy; weaknesses are below it.
    private static let strongAccuracy = 0.90

    public static func home(
        progressionLevel: Int,
        completedLevels: Int,
        mastery: Double,
        daily: DailyStatus,
        dailyDays: [DailyDayRecord],
        recentAttempts: [AttemptRecord],
        today: DateOnly
    ) -> HomeSnapshot {
        let streaks = StreakCalculator.fromDailyDays(dailyDays, today: today)
        let week = recentAttempts.filter { $0.localDate > today.addingDays(-7) && $0.localDate <= today }
        let previous = recentAttempts.filter { $0.localDate > today.addingDays(-14) && $0.localDate <= today.addingDays(-7) }
        let dailyAccuracy = (0..<7).map { i -> Double? in
            let d = today.addingDays(i - 6)
            return accuracy(week.filter { $0.localDate == d })
        }
        let ratio = speedRatio(last: week, prev: previous, minCorrect: homeMinCorrect)

        return HomeSnapshot(
            progressionLevel: progressionLevel,
            level: LevelCatalog.get(progressionLevel),
            mastery: mastery,
            completedLevels: completedLevels,
            daily: daily,
            currentStreak: streaks.current,
            longestStreak: streaks.longest,
            weekAccuracy: accuracy(week),
            weekAnswered: week.count,
            weekSpeedChange: ratio.map { $0 - 1 },
            weekDailyAccuracy: dailyAccuracy)
    }

    public static func dashboard(_ input: DashboardInput, range: DashboardRange) -> DashboardSnapshot {
        let today = input.today
        let all = input.attempts
        let start: DateOnly
        switch range {
        case .last30: start = today.addingDays(-29)
        case .last90: start = today.addingDays(-89)
        case .all: start = all.map(\.localDate).min() ?? today
        }

        let inRange = all.filter { $0.localDate >= start && $0.localDate <= today }
        let streaks = StreakCalculator.fromDailyDays(input.dailyDays, today: today)
        let days: [DateOnly] = inRange.isEmpty
            ? []
            : (0..<max(0, today.dayNumber - start.dayNumber + 1)).map { start.addingDays($0) }

        // Daily values come from days inside the range; the 7-day rolling windows may reach back before it.
        let byDay = Dictionary(grouping: all, by: \.localDate)

        let last = all.filter { $0.localDate > today.addingDays(-improvementDays) }
        let prev = all.filter { $0.localDate > today.addingDays(-2 * improvementDays) && $0.localDate <= today.addingDays(-improvementDays) }
        let accuracyDelta: Double? = last.count >= improvementMinAttempts && prev.count >= improvementMinAttempts
            ? (accuracy(last)! - accuracy(prev)!) * 100
            : nil

        return DashboardSnapshot(
            range: range,
            progressionLevel: input.progressionLevel,
            answered: inRange.count,
            correct: inRange.filter(\.isCorrect).count,
            accuracy: accuracy(inRange),
            medianCorrectMs: ProgressionRules.median(inRange.filter(\.isCorrect).map(\.responseMs)),
            currentStreak: streaks.current,
            accuracySeries: accuracySeries(days, byDay),
            speedSeries: speedSeries(days, byDay),
            levels: levelStats(input, inRange),
            calendar: calendar(input.dailyDays, today),
            bests: bests(input, streaks.longest),
            strengths: strengths(inRange),
            weaknesses: weaknesses(inRange),
            mistakes: mistakes(inRange),
            accuracyDeltaPoints: accuracyDelta,
            speedRatio: speedRatio(last: last, prev: prev, minCorrect: improvementMinCorrect),
            weekly: weekly(all, today))
    }

    /// Count-weighted geometric mean of medianLast / medianPrev over levels with enough correct answers in both windows.
    public static func speedRatio(last: [AttemptRecord], prev: [AttemptRecord], minCorrect: Int) -> Double? {
        let lastByLevel = correctTimesByLevel(last)
        let prevByLevel = Dictionary(uniqueKeysWithValues: correctTimesByLevel(prev).map { ($0.key, $0.items) })
        var weightedLog = 0.0
        var weights = 0.0
        for (level, lastTimes) in lastByLevel {
            guard lastTimes.count >= minCorrect, let prevTimes = prevByLevel[level], prevTimes.count >= minCorrect else {
                continue
            }

            let ratio = ProgressionRules.median(lastTimes)! / max(1, ProgressionRules.median(prevTimes)!)
            let weight = Double(lastTimes.count + prevTimes.count)
            weightedLog += weight * log(max(ratio, 1e-6))
            weights += weight
        }

        return weights == 0 ? nil : exp(weightedLog / weights)
    }

    /// The Monday of the week of `date`.
    public static func weekStart(_ date: DateOnly) -> DateOnly { date.addingDays(-((date.dayOfWeek + 6) % 7)) }

    private static func accuracy(_ attempts: [AttemptRecord]) -> Double? {
        attempts.isEmpty ? nil : Double(attempts.filter(\.isCorrect).count) / Double(attempts.count)
    }

    private static func isLeveled(_ a: AttemptRecord) -> Bool {
        guard a.problem.kind == .multiply, let level = a.problem.level else {
            return false
        }

        return (1...LevelCatalog.levelCount).contains(level)
    }

    /// Correct response times per level, keys in order of first appearance (LINQ `GroupBy`).
    private static func correctTimesByLevel(_ attempts: [AttemptRecord]) -> [(key: Int, items: [Int])] {
        attempts.filter { $0.isCorrect && isLeveled($0) }
            .orderedGroups { $0.problem.level! }
            .map { ($0.key, $0.items.map(\.responseMs)) }
    }

    private static func accuracySeries(_ days: [DateOnly], _ byDay: [DateOnly: [AttemptRecord]]) -> [DailyPoint] {
        days.map { d in
            DailyPoint(
                date: d,
                value: accuracy(byDay[d] ?? []),
                rolling: accuracy((0..<rollingDays).flatMap { byDay[d.addingDays(-$0)] ?? [] }))
        }
    }

    private static func speedSeries(_ days: [DateOnly], _ byDay: [DateOnly: [AttemptRecord]]) -> [StageSeries] {
        var series: [StageSeries] = []
        for stage in 1...LevelCatalog.stageCount {
            func times(_ d: DateOnly) -> [Int] {
                (byDay[d] ?? [])
                    .filter { $0.isCorrect && isLeveled($0) && LevelCatalog.stageOf($0.problem.level!) == stage }
                    .map(\.responseMs)
            }

            let points = days.map { d in
                DailyPoint(
                    date: d,
                    value: ProgressionRules.median(times(d)),
                    rolling: ProgressionRules.median((0..<rollingDays).flatMap { times(d.addingDays(-$0)) }))
            }

            if points.contains(where: { $0.value != nil }) {
                series.append(StageSeries(stage: stage, points: points))
            }
        }

        return series
    }

    private static func levelStats(_ input: DashboardInput, _ inRange: [AttemptRecord]) -> [LevelStat] {
        let rangeByLevel = Dictionary(grouping: inRange.filter(isLeveled), by: { $0.problem.level! })
        let allByLevel = Dictionary(grouping: input.attempts.filter(isLeveled), by: { $0.problem.level! })
        var stats: [LevelStat] = []
        stats.reserveCapacity(LevelCatalog.levelCount)
        for level in 1...LevelCatalog.levelCount {
            let attempts = rangeByLevel[level] ?? []
            let window = (allByLevel[level] ?? [])
                .takeLast(ProgressionRules.windowSize)
                .map { LevelSample(isCorrect: $0.isCorrect, responseMs: $0.responseMs) }
            let state: LevelState = input.masteredLevels.contains(level) || level < input.progressionLevel
                ? .completed
                : level == input.progressionLevel ? .current : .open
            stats.append(LevelStat(
                level: level,
                n: attempts.count,
                accuracy: accuracy(attempts),
                medianMs: ProgressionRules.median(attempts.filter(\.isCorrect).map(\.responseMs)),
                mastery: state == .completed ? 1 : ProgressionRules.mastery(level: level, window: window),
                state: state))
        }

        return stats
    }

    private static func calendar(_ dailyDays: [DailyDayRecord], _ today: DateOnly) -> [CalendarDay] {
        let start = weekStart(today).addingDays(-7 * (calendarWeeks - 1))
        var byDate: [DateOnly: DailyDayRecord] = [:]
        for day in dailyDays {
            byDate[day.date] = day
        }

        var calendar: [CalendarDay] = []
        var d = start
        while d <= today {
            if let day = byDate[d] {
                let state: CalendarState = day.status == .completed ? .completed : .started
                let accuracy: Double? = day.answered == 0 ? nil : Double(day.correct) / Double(day.answered)
                calendar.append(CalendarDay(date: d, state: state, accuracy: accuracy, correct: day.correct, answered: day.answered))
            } else {
                calendar.append(CalendarDay(date: d, state: .none, accuracy: nil, correct: 0, answered: 0))
            }

            d = d.addingDays(1)
        }

        return calendar
    }

    private static func bests(_ input: DashboardInput, _ longestStreak: Int) -> PersonalBests {
        var bestRun = 0
        for session in input.attempts.filter({ $0.mode == .endless }).orderedGroups(by: \.sessionId) {
            var run = 0
            for attempt in session.items.stableSorted(by: { $0.position < $1.position }) {
                run = attempt.isCorrect ? run + 1 : 0
                bestRun = max(bestRun, run)
            }
        }

        let perfect = input.dailyDays.filter { $0.status == .completed && $0.total > 0 && $0.correct == $0.total }.count
        let fastest = (1...LevelCatalog.stageCount).map { stage in
            StageBest(
                stage: stage,
                fastestCorrectMs: input.attempts
                    .filter { $0.isCorrect && isLeveled($0) && LevelCatalog.stageOf($0.problem.level!) == stage }
                    .map(\.responseMs)
                    .min())
        }

        let dayCounts: [(date: DateOnly, count: Int)] = Dictionary(grouping: input.attempts, by: \.localDate)
            .map { (date: $0.key, count: $0.value.count) }
        let busiest = dayCounts.max { (a: (date: DateOnly, count: Int), b: (date: DateOnly, count: Int)) -> Bool in
            a.count != b.count ? a.count < b.count : a.date < b.date
        }

        return PersonalBests(
            longestStreak: longestStreak,
            bestEndlessRun: bestRun,
            perfectDailySets: perfect,
            fastestByStage: fastest,
            busiestDay: busiest?.date,
            busiestDayCount: busiest?.count ?? 0)
    }

    private static func areaStats(_ attempts: [AttemptRecord]) -> [SkillStat] {
        var n = Array(repeating: 0, count: SkillArea.allCases.count)
        var correct = n
        for attempt in attempts {
            for area in SkillAreas.of(attempt.problem) {
                n[area.ordinal] += 1
                if attempt.isCorrect {
                    correct[area.ordinal] += 1
                }
            }
        }

        return SkillArea.allCases.map { area in
            let count = n[area.ordinal]
            return SkillStat(area: area, n: count, accuracy: count == 0 ? 0 : Double(correct[area.ordinal]) / Double(count))
        }
    }

    private static func strengths(_ inRange: [AttemptRecord]) -> [InsightItem] {
        let areas = areaStats(inRange)
            .filter { $0.n >= strengthMinAreaN }
            .map { InsightItem(kind: .skillArea, label: SkillAreas.label($0.area), accuracy: $0.accuracy, n: $0.n) }
        let levels = inRange.filter(isLeveled)
            .orderedGroups { $0.problem.level! }
            .filter { $0.items.count >= strengthMinLevelN }
            .map { group in
                InsightItem(
                    kind: .level, label: "Level \(group.key) — \(LevelCatalog.get(group.key).name)",
                    accuracy: accuracy(group.items)!, n: group.items.count)
            }

        return Array(
            (areas + levels)
                .filter { $0.accuracy >= strongAccuracy }
                .stableSorted { $0.accuracy != $1.accuracy ? $0.accuracy > $1.accuracy : $0.n > $1.n }
                .prefix(3))
    }

    private static func weaknesses(_ inRange: [AttemptRecord]) -> [InsightItem] {
        var exposure = Array(repeating: 0.0, count: FactPair.count)
        var weighted = Array(repeating: 0.0, count: FactPair.count)
        for attempt in inRange where attempt.problem.kind == .multiply {
            let pairs = FactPair.in(attempt.problem)
            if pairs.isEmpty {
                continue
            }

            let w = 1.0 / Double(pairs.count)
            for pair in pairs {
                exposure[pair.index] += w
                if attempt.isCorrect {
                    weighted[pair.index] += w
                }
            }
        }

        let facts = FactPair.all()
            .filter { exposure[$0.index] >= LearnerModel.weakFactMinExposure }
            .map { p in
                InsightItem(
                    kind: .factPair, label: "\(p.low) × \(p.high) facts", accuracy: weighted[p.index] / exposure[p.index],
                    n: Int(exposure[p.index].rounded(.toNearestOrEven)))
            }
        let areas = areaStats(inRange)
            .filter { $0.n >= strengthMinAreaN }
            .map { InsightItem(kind: .skillArea, label: SkillAreas.label($0.area), accuracy: $0.accuracy, n: $0.n) }

        return Array(
            (facts + areas)
                .filter { $0.accuracy < strongAccuracy }
                .stableSorted { $0.accuracy != $1.accuracy ? $0.accuracy < $1.accuracy : $0.n > $1.n }
                .prefix(3))
    }

    private static func mistakes(_ inRange: [AttemptRecord]) -> [MistakeShare] {
        let wrong = inRange.filter { !$0.isCorrect }
        if wrong.isEmpty {
            return []
        }

        return wrong
            .orderedGroups { $0.errorKind ?? .other }
            .map { MistakeShare(kind: $0.key, label: MistakeClassifier.label($0.key), count: $0.items.count, share: Double($0.items.count) / Double(wrong.count)) }
            .stableSorted { $0.count != $1.count ? $0.count > $1.count : $0.kind < $1.kind }
    }

    private static func weekly(_ all: [AttemptRecord], _ today: DateOnly) -> [WeekVolume] {
        let thisWeek = weekStart(today)
        var counts: [DateOnly: Int] = [:]
        for attempt in all {
            counts[weekStart(attempt.localDate), default: 0] += 1
        }

        return (0..<volumeWeeks).map { i in
            let week = thisWeek.addingDays(-7 * (volumeWeeks - 1 - i))
            return WeekVolume(weekStart: week, count: counts[week] ?? 0)
        }
    }
}
