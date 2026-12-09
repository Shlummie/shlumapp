import Foundation
import MathCore

/// Synthetic practice for UI-test launches: a week of daily sets (one day skipped) and an endless run,
/// played through the real training service with the clock moved back, so Home and Progress show real charts.
@MainActor
enum MathSampleData {
    static func seed(training: TrainingService, clock: MathSampleClock) throws {
        var random = SampleRandom(state: 0x5EED_CAFE)
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: Date())

        func evening(daysAgo: Int, hour: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: startOfToday) ?? startOfToday
            return calendar.date(bySettingHour: hour, minute: 5, second: 0, of: day) ?? day
        }

        func play(_ session: PracticeSession, at start: Date, missRate: Double, limit: Int) throws -> Date {
            var now = start
            var answered = 0
            while session.phase != .completed, answered < limit, let item = session.current {
                // Mostly under each level's target time, so the sample learner moves up a few levels.
                let target = item.problem.level.map { LevelCatalog.get($0).targetMedianMs } ?? 6_000
                let ms = target / 2 + random.next(below: target * 3 / 4)
                now = now.addingTimeInterval(Double(ms) / 1_000)
                clock.override = now
                let answer = item.problem.answer
                let wrong = random.nextUnit() < missRate
                let given = wrong ? wrongAnswer(for: answer, random: &random) : answer
                _ = try training.submit(session, raw: String(given), responseMs: ms, culture: .invariant)
                answered += 1
                now = now.addingTimeInterval(1.2)
                clock.override = now
                try training.advance(session)
            }
            return now
        }

        // Daily sets on the last eight days, except four days ago, getting a little more accurate.
        for daysAgo in stride(from: 8, through: 1, by: -1) where daysAgo != 4 {
            let start = evening(daysAgo: daysAgo, hour: 19)
            clock.override = start
            let session = try training.startOrResumeDaily()
            _ = try play(session, at: start, missRate: 0.06 + Double(daysAgo) * 0.012, limit: 200)
        }

        // An endless run two days ago.
        let endlessStart = evening(daysAgo: 2, hour: 21)
        clock.override = endlessStart
        let endless = try training.startEndless(.adaptiveAt(training.progressionLevel))
        _ = try play(endless, at: endlessStart, missRate: 0.1, limit: 24)
        try training.endSession(endless)

        clock.override = nil
    }

    private static func wrongAnswer(for answer: Int, random: inout SampleRandom) -> Int {
        switch random.next(below: 3) {
        case 0: answer + 10
        case 1: answer > 100 ? answer - 100 : answer + 1
        default: answer + 1
        }
    }
}

/// A small deterministic generator (SplitMix64), so every UI-test run shows the same sample data.
private struct SampleRandom {
    var state: UInt64

    mutating func nextRaw() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func next(below bound: Int) -> Int {
        Int(nextRaw() % UInt64(max(bound, 1)))
    }

    mutating func nextUnit() -> Double {
        Double(nextRaw() >> 11) / Double(1 << 53)
    }
}
