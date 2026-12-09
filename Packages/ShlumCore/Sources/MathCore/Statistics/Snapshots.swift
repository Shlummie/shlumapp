import Foundation

public struct HomeSnapshot: Hashable, Sendable {
    public var progressionLevel: Int
    public var level: LevelDefinition
    public var mastery: Double
    public var completedLevels: Int
    public var daily: DailyStatus
    public var currentStreak: Int
    public var longestStreak: Int
    public var weekAccuracy: Double?
    public var weekAnswered: Int
    /// Median correct time this week relative to the week before, minus 1. Negative is faster.
    public var weekSpeedChange: Double?
    /// Accuracy for each of the last 7 days, oldest first.
    public var weekDailyAccuracy: [Double?]
}

public enum DashboardRange: String, MathCoreEnum {
    case last30
    case last90
    case all
}

public struct DailyPoint: Hashable, Sendable {
    public var date: DateOnly
    public var value: Double?
    public var rolling: Double?
}

public struct StageSeries: Hashable, Sendable {
    public var stage: Int
    public var points: [DailyPoint]
}

public enum LevelState: String, MathCoreEnum {
    case completed
    case current
    case open
}

public struct LevelStat: Hashable, Sendable {
    public var level: Int
    public var n: Int
    public var accuracy: Double?
    public var medianMs: Double?
    public var mastery: Double
    public var state: LevelState
}

public enum CalendarState: String, MathCoreEnum {
    case none
    case started
    case completed
}

public struct CalendarDay: Hashable, Sendable {
    public var date: DateOnly
    public var state: CalendarState
    public var accuracy: Double?
    public var correct: Int
    public var answered: Int
}

public struct StageBest: Hashable, Sendable {
    public var stage: Int
    public var fastestCorrectMs: Int?
}

public struct PersonalBests: Hashable, Sendable {
    public var longestStreak: Int
    public var bestEndlessRun: Int
    public var perfectDailySets: Int
    public var fastestByStage: [StageBest]
    public var busiestDay: DateOnly?
    public var busiestDayCount: Int
}

public enum InsightKind: String, MathCoreEnum {
    case level
    case skillArea
    /// A single-digit fact pair. Its n is weighted: a problem with several facts shares one answer among them.
    case factPair
}

public struct InsightItem: Hashable, Sendable {
    public var kind: InsightKind
    public var label: String
    public var accuracy: Double
    public var n: Int
}

public struct MistakeShare: Hashable, Sendable {
    public var kind: ErrorKind
    public var label: String
    public var count: Int
    public var share: Double
}

public struct WeekVolume: Hashable, Sendable {
    public var weekStart: DateOnly
    public var count: Int
}

public struct DashboardSnapshot: Hashable, Sendable {
    public var range: DashboardRange
    public var progressionLevel: Int
    public var answered: Int
    public var correct: Int
    public var accuracy: Double?
    public var medianCorrectMs: Double?
    public var currentStreak: Int
    public var accuracySeries: [DailyPoint]
    public var speedSeries: [StageSeries]
    public var levels: [LevelStat]
    public var calendar: [CalendarDay]
    public var bests: PersonalBests
    public var strengths: [InsightItem]
    public var weaknesses: [InsightItem]
    public var mistakes: [MistakeShare]
    /// Accuracy of the last 14 days minus the 14 days before, in percentage points.
    public var accuracyDeltaPoints: Double?
    /// Median correct time ratio, last 14 days vs the 14 before. Below 1 is faster.
    public var speedRatio: Double?
    public var weekly: [WeekVolume]
}

public struct Streaks: Hashable, Sendable {
    public var current: Int
    public var longest: Int

    public init(current: Int, longest: Int) {
        self.current = current
        self.longest = longest
    }
}

public enum StreakCalculator {
    /// Current: consecutive completed days ending today, or ending yesterday if today is not completed yet.
    /// Longest: the longest run of consecutive completed days.
    public static func compute(_ completedDates: [DateOnly], today: DateOnly) -> Streaks {
        let dates = Set(completedDates.filter { $0 <= today }).sorted()
        if dates.isEmpty {
            return Streaks(current: 0, longest: 0)
        }

        var longest = 1
        var run = 1
        for i in 1..<dates.count {
            run = dates[i].dayNumber - dates[i - 1].dayNumber == 1 ? run + 1 : 1
            longest = max(longest, run)
        }

        let set = Set(dates)
        var cursor = set.contains(today) ? today : today.addingDays(-1)
        var current = 0
        while set.contains(cursor) {
            current += 1
            cursor = cursor.addingDays(-1)
        }

        return Streaks(current: current, longest: longest)
    }

    /// Streaks over the completed sets among `days`.
    public static func fromDailyDays(_ days: [DailyDayRecord], today: DateOnly) -> Streaks {
        compute(days.filter { $0.status == .completed }.map(\.date), today: today)
    }
}
