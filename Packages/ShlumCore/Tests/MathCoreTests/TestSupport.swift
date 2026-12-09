import Foundation
@testable import MathCore

/// A settable clock (C# FakeClock). Starts at 2026-03-02 09:00 UTC.
final class FakeClock: MathCore.Clock {
    var utcNow: Date
    var today: DateOnly

    init(utcNow: Date = utc(2026, 3, 2, 9, 0, 0), today: DateOnly = DateOnly(year: 2026, month: 3, day: 2)) {
        self.utcNow = utcNow
        self.today = today
    }

    func advance(seconds: Double) {
        utcNow = utcNow.addingTimeInterval(seconds)
    }

    func advanceDays(_ days: Int) {
        utcNow = utcNow.addingTimeInterval(Double(days) * 86_400)
        today = today.addingDays(days)
    }
}

/// A UTC instant from calendar parts.
func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
    let date = DateOnly(year: year, month: month, day: day)
    let reference = DateOnly(year: 2001, month: 1, day: 1)
    let seconds = (date.dayNumber - reference.dayNumber) * 86_400 + hour * 3_600 + minute * 60 + second
    return Date(timeIntervalSinceReferenceDate: Double(seconds))
}

let en = NumberCulture.enUS

/// A service over in-memory stores, like the C# tests' TempDatabase.Service.
struct Harness {
    let clock: FakeClock
    let store: InMemoryTrainingStore
    let settings: InMemorySettingsStore
    let service: TrainingService

    init(clock: FakeClock = FakeClock(), store: InMemoryTrainingStore? = nil, settings: InMemorySettingsStore = InMemorySettingsStore(), seed: Int = 1) throws {
        self.clock = clock
        self.store = store ?? InMemoryTrainingStore(seededAt: clock.utcNow)
        self.settings = settings
        service = try TrainingService(store: self.store, settings: settings, clock: clock, rng: SeededRandomSource(seed: seed))
    }

    /// A second service over the same stores, like restarting the app.
    func restarted(seed: Int = 1) throws -> Harness {
        try Harness(clock: clock, store: store, settings: settings, seed: seed)
    }

    /// Answers `count` questions: two right, one wrong, repeating (C# StoreTests.Answer). Returns the number correct.
    @discardableResult
    func answer(_ session: PracticeSession, _ count: Int) throws -> Int {
        var correct = 0
        for i in 0..<count {
            let problem = session.current!.problem
            let right = i % 3 != 2
            let text = right ? en.n0(problem.answer) : String(problem.answer + 10)
            guard case let .recorded(result) = try service.submit(session, raw: text, responseMs: 4_000 + i, culture: en) else {
                throw TestFailure("Submit was not recorded.")
            }

            if result.isCorrect != right {
                throw TestFailure("Unexpected correctness.")
            }

            correct += right ? 1 : 0
            clock.advance(seconds: 5)
            try service.advance(session)
        }

        return correct
    }
}

struct TestFailure: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}
