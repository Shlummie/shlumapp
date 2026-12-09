import Foundation
import MathCore
import Testing
@testable import ShlumApp

/// The SQLite stores against a fresh database in a temporary folder.
@MainActor
struct MathSQLiteStoreTests {
    private let folder: URL
    private let url: URL
    private let t0 = Date(timeIntervalSince1970: 1_793_000_000)
    private let day = DateOnly(year: 2026, month: 10, day: 27)

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("math-store-tests-\(UUID().uuidString)", isDirectory: true)
        url = folder.appendingPathComponent(MathSQLiteStore.fileName)
    }

    // MARK: Schema

    @Test func newDatabaseHasTheSchemaWALAndLevelOne() throws {
        let store = try MathSQLiteStore(url: url, now: t0)
        #expect(try store.userVersion() == MathSQLiteStore.schemaVersion)
        #expect(try store.journalMode() == "wal")
        let progress = try store.getLevelProgress()
        #expect(progress.count == 1)
        #expect(progress.first?.level == 1)
        #expect(progress.first?.masteredAtUtc == nil)
        #expect(try store.getActiveSessions().isEmpty)
        #expect(try store.getDailyDays().isEmpty)
    }

    @Test func reopeningKeepsDataAndDoesNotReseed() throws {
        do {
            let store = try MathSQLiteStore(url: url, now: t0)
            try store.upsertLevelProgress(LevelProgressRecord(level: 1, unlockedAtUtc: t0, masteredAtUtc: t0.addingTimeInterval(60)))
        }
        let reopened = try MathSQLiteStore(url: url, now: t0.addingTimeInterval(3_600))
        let progress = try reopened.getLevelProgress()
        #expect(progress.count == 1)
        #expect(progress.first?.unlockedAtUtc == t0)
        #expect(progress.first?.masteredAtUtc == t0.addingTimeInterval(60))
    }

    // MARK: Round trips

    @Test func sessionsItemsAndAttemptsRoundTrip() throws {
        let store = try MathSQLiteStore(url: url, now: t0)
        let session = dailySession(id: UUID(), date: day)
        let items = [
            SessionItemRecord(sessionId: session.id, position: 0, slot: .warmup, problem: .multiply(47, 6, level: 1)),
            SessionItemRecord(
                sessionId: session.id,
                position: 1,
                slot: .core,
                problem: Problem(kind: .sumOfProducts, operands: [38, 7, 46, 3], level: nil, drill: .workingMemory, shortcuts: .none)
            ),
        ]
        try store.createSession(session, items: items)

        #expect(try store.getSession(session.id) == session)
        #expect(try store.getDailySession(day) == session)
        #expect(try store.getItems(session.id) == items)
        #expect(try store.getActiveSessions() == [session])

        let right = attempt(session.id, position: 0, problem: items[0].problem, given: 282, at: t0.addingTimeInterval(5))
        // 38 × 7 + 46 × 3 is 404, so 414 is wrong.
        let wrong = attempt(session.id, position: 1, problem: items[1].problem, given: 414, at: t0.addingTimeInterval(20))
        try store.recordAttempt(right, nextIndex: 1, activeMs: 4_000, status: .active)
        try store.recordAttempt(wrong, nextIndex: 2, activeMs: 19_000, status: .active)

        #expect(try store.getAttempts(session.id) == [right, wrong])
        #expect(try store.getRecentAttempts(1) == [wrong])
        #expect(try store.getAttemptsSince(nil) == [right, wrong])
        #expect(try store.getAttemptsSince(day.addingDays(1)).isEmpty)
        #expect(try store.getMissedProblems(day).map(\.problem) == [items[1].problem])
        #expect(try store.getLevelAttempts(1, beforeUtc: nil, max: 30) == [LevelSample(isCorrect: true, responseMs: right.responseMs)])
        #expect(try store.getLevelAttempts(1, beforeUtc: t0, max: 30).isEmpty)

        let days = try store.getDailyDays()
        #expect(days == [DailyDayRecord(date: day, sessionId: session.id, status: .active, answered: 2, correct: 1, total: 2)])

        let updated = try #require(try store.getSession(session.id))
        #expect(updated.currentIndex == 2)
        #expect(updated.activeMs == 19_000)
        #expect(updated.endedAtUtc == nil)
    }

    @Test func endlessSessionsAppendItemsAndKeepTheirConfig() throws {
        let store = try MathSQLiteStore(url: url, now: t0)
        let config = EndlessConfig(adaptive: false, startLevel: 7, drill: .shortcut, shortcutFilter: .nearRound)
        let session = SessionRecord(
            id: UUID(), mode: .endless, localDate: day, status: .active, startedAtUtc: t0, endedAtUtc: nil,
            configJson: SessionConfigJson.endless(config), currentIndex: 0, activeMs: 0
        )
        try store.createSession(session, items: [])
        let item = SessionItemRecord(sessionId: session.id, position: 0, slot: .endless, problem: .multiply(49, 36, level: 7, drill: .shortcut))
        try store.appendItem(item)
        #expect(try store.getItems(session.id) == [item])

        let changed = EndlessConfig.adaptiveAt(9)
        try store.updateSessionConfig(session.id, configJson: SessionConfigJson.endless(changed))
        let stored = try #require(try store.getSession(session.id))
        #expect(SessionConfigJson.readEndless(stored.configJson) == changed)
        #expect(try store.getDailySession(day) == nil)

        let ended = t0.addingTimeInterval(90)
        try store.updateSession(session.id, currentIndex: 1, activeMs: 9_000, status: .ended, endedAtUtc: ended)
        // A later update without an end time keeps the first one.
        try store.updateSession(session.id, currentIndex: 1, activeMs: 9_500, status: .ended, endedAtUtc: nil)
        let final = try #require(try store.getSession(session.id))
        #expect(final.status == .ended)
        #expect(final.endedAtUtc == ended)
        #expect(final.activeMs == 9_500)
        #expect(try store.getActiveSessions().isEmpty)
    }

    // MARK: Daily rules

    @Test func lastAnswerCompletesTheDailySetInTheSameTransaction() throws {
        let store = try MathSQLiteStore(url: url, now: t0)
        let session = dailySession(id: UUID(), date: day)
        let problem = Problem.multiply(12, 4, level: 1)
        try store.createSession(session, items: [SessionItemRecord(sessionId: session.id, position: 0, slot: .core, problem: problem)])

        let last = attempt(session.id, position: 0, problem: problem, given: 48, at: t0.addingTimeInterval(3))
        try store.recordAttempt(last, nextIndex: 1, activeMs: 3_000, status: .completed)
        let completed = try #require(try store.getSession(session.id))
        #expect(completed.status == .completed)
        #expect(completed.endedAtUtc == last.answeredAtUtc)
        #expect(completed.currentIndex == 1)

        // A second answer at the same position fails, and the session update in its transaction rolls back too.
        let duplicate = attempt(session.id, position: 0, problem: problem, given: 49, at: t0.addingTimeInterval(9))
        #expect(throws: (any Error).self) {
            try store.recordAttempt(duplicate, nextIndex: 7, activeMs: 99_000, status: .active)
        }
        let after = try #require(try store.getSession(session.id))
        #expect(after == completed)
        #expect(try store.getAttempts(session.id) == [last])
    }

    @Test func aFailedAnswerNeverMarksTheSetCompleted() throws {
        let store = try MathSQLiteStore(url: url, now: t0)
        let session = dailySession(id: UUID(), date: day)
        let problem = Problem.multiply(12, 4, level: 1)
        try store.createSession(session, items: [SessionItemRecord(sessionId: session.id, position: 0, slot: .core, problem: problem)])
        try store.recordAttempt(attempt(session.id, position: 0, problem: problem, given: 48, at: t0), nextIndex: 1, activeMs: 1_000, status: .active)

        let clash = attempt(session.id, position: 0, problem: problem, given: 48, at: t0.addingTimeInterval(1))
        #expect(throws: (any Error).self) {
            try store.recordAttempt(clash, nextIndex: 1, activeMs: 2_000, status: .completed)
        }
        let stored = try #require(try store.getSession(session.id))
        #expect(stored.status == .active)
        #expect(stored.endedAtUtc == nil)
    }

    @Test func onlyOneDailySessionPerLocalDate() throws {
        let store = try MathSQLiteStore(url: url, now: t0)
        let first = dailySession(id: UUID(), date: day)
        try store.createSession(first, items: [])

        let second = dailySession(id: UUID(), date: day)
        let item = SessionItemRecord(sessionId: second.id, position: 0, slot: .core, problem: .multiply(3, 4, level: 1))
        #expect(throws: (any Error).self) {
            try store.createSession(second, items: [item])
        }
        // The failed create left nothing behind.
        #expect(try store.getSession(second.id) == nil)
        #expect(try store.getItems(second.id).isEmpty)
        #expect(try store.getDailySession(day) == first)

        // Another date, and endless sessions on the same date, are fine.
        try store.createSession(dailySession(id: UUID(), date: day.addingDays(1)), items: [])
        try store.createSession(
            SessionRecord(
                id: UUID(), mode: .endless, localDate: day, status: .active, startedAtUtc: t0, endedAtUtc: nil,
                configJson: SessionConfigJson.endless(.adaptiveAt(1)), currentIndex: 0, activeMs: 0
            ),
            items: []
        )
        #expect(try store.getDailyDays().map(\.date) == [day, day.addingDays(1)])
    }

    // MARK: Settings

    @Test func settingsRoundTripAndBadJSONLoadsDefaults() throws {
        let store = try MathSQLiteStore(url: url, now: t0)
        #expect(try store.load() == AppSettings())

        var settings = AppSettings()
        settings.dailyQuestionCount = 30
        settings.reminderEnabled = true
        settings.reminderTime = TimeOnly(hour: 7, minute: 30)
        settings.lastEndlessConfig = .fixed(4)
        try store.save(settings)
        #expect(try MathSQLiteStore(url: url, now: t0).load() == settings)

        let raw = try MathSQLiteConnection(path: url.path)
        try raw.run("UPDATE settings SET value = 'not json' WHERE key = $key", ["$key": .text(MathSQLiteStore.settingsKey)])
        #expect(try store.load() == AppSettings())
    }

    // MARK: Training service, export, and import

    @Test func aDailySetPlayedToTheEndPersistsAcrossLaunches() throws {
        let clock = MathTestClock(now: t0)
        do {
            let store = try MathSQLiteStore(url: url, now: t0)
            let training = try TrainingService(store: store, settings: store, clock: clock, rng: SeededRandomSource(seed: 1))
            let session = try training.startOrResumeDaily()
            #expect(session.total == AppSettings().dailyQuestionCount)
            try play(session, training: training, clock: clock, stopAfter: 5)

            // Leaving mid-set and coming back resumes at the same question.
            let resumed = try training.startOrResumeDaily()
            #expect(resumed.id == session.id)
            #expect(resumed.currentIndex == 5)
            try play(resumed, training: training, clock: clock, stopAfter: nil)
            #expect(resumed.phase == .completed)
        }

        let reopened = try MathSQLiteStore(url: url, now: clock.utcNow)
        let training = try TrainingService(store: reopened, settings: reopened, clock: clock, rng: SeededRandomSource(seed: 2))
        let status = try training.getDailyStatus()
        #expect(status.state == .completed)
        #expect(status.answered == AppSettings().dailyQuestionCount)
        #expect(try training.getStreaks().current == 1)
        #expect(try reopened.getDailyDays().first?.status == .completed)
    }

    @Test func exportThenImportIntoAnotherDatabaseKeepsEverything() throws {
        let clock = MathTestClock(now: t0)
        let source = try MathSQLiteStore(url: url, now: t0)
        let training = try TrainingService(store: source, settings: source, clock: clock, rng: SeededRandomSource(seed: 3))
        try play(try training.startOrResumeDaily(), training: training, clock: clock, stopAfter: nil)
        var settings = try source.load()
        settings.dailyQuestionCount = 10
        try source.save(settings)

        let data = try ProgressPorter.export(store: source, settings: source, now: clock.utcNow, appVersion: "1.0.0")

        let targetURL = folder.appendingPathComponent("other/\(MathSQLiteStore.fileName)")
        let target = try MathSQLiteStore(url: targetURL, now: t0)
        let backup = try target.createBackup(now: t0)
        #expect(FileManager.default.fileExists(atPath: backup.path))

        let result = try ProgressPorter.import(data, store: target, settings: target, now: clock.utcNow)
        #expect(result.isValid)
        #expect(result.attempts == AppSettings().dailyQuestionCount)
        #expect(try target.progressSnapshot() == source.progressSnapshot())
        #expect(try target.load().dailyQuestionCount == 10)

        let invalid = try ProgressPorter.import(Data("{}".utf8), store: target, settings: target, now: clock.utcNow)
        #expect(!invalid.isValid)
        #expect(try target.progressSnapshot() == source.progressSnapshot())
    }

    @Test func resetDeletesProgressButKeepsSettings() throws {
        let clock = MathTestClock(now: t0)
        let store = try MathSQLiteStore(url: url, now: t0)
        let training = try TrainingService(store: store, settings: store, clock: clock, rng: SeededRandomSource(seed: 4))
        try play(try training.startOrResumeDaily(), training: training, clock: clock, stopAfter: 3)
        var settings = try store.load()
        settings.soundEnabled = true
        try store.save(settings)

        try ProgressPorter.resetProgress(store: store, now: clock.utcNow)
        #expect(try store.getAttemptsSince(nil).isEmpty)
        #expect(try store.getDailyDays().isEmpty)
        #expect(try store.getLevelProgress().map(\.level) == [1])
        #expect(try store.load().soundEnabled)
    }

    // MARK: Helpers

    private func dailySession(id: UUID, date: DateOnly) -> SessionRecord {
        SessionRecord(
            id: id, mode: .daily, localDate: date, status: .active, startedAtUtc: t0, endedAtUtc: nil,
            configJson: SessionConfigJson.daily(1), currentIndex: 0, activeMs: 0
        )
    }

    private func attempt(_ sessionId: UUID, position: Int, problem: Problem, given: Int, at: Date) -> AttemptRecord {
        let correct = given == problem.answer
        return AttemptRecord(
            sessionId: sessionId,
            position: position,
            mode: .daily,
            slot: .core,
            problem: problem,
            expected: problem.answer,
            given: given,
            givenText: String(given),
            isCorrect: correct,
            responseMs: 4_000,
            errorKind: correct ? nil : MistakeClassifier.classify(problem, given: given),
            answeredAtUtc: at,
            localDate: day
        )
    }

    /// Answers every question correctly except every fourth, moving the clock forward.
    private func play(_ session: PracticeSession, training: TrainingService, clock: MathTestClock, stopAfter: Int?) throws {
        var answered = 0
        while session.phase != .completed, let item = session.current {
            if let stopAfter, answered >= stopAfter {
                try training.saveActiveTime(session)
                return
            }
            clock.advance(seconds: 4)
            let given = session.currentIndex % 4 == 3 ? item.problem.answer + 10 : item.problem.answer
            let outcome = try training.submit(session, raw: String(given), responseMs: 3_500, culture: .invariant)
            guard case .recorded = outcome else {
                Issue.record("Unexpected outcome \(outcome)")
                return
            }
            answered += 1
            clock.advance(seconds: 1)
            try training.advance(session)
        }
    }
}

/// A clock the tests move by hand. Times are whole seconds, so they survive the text format exactly.
final class MathTestClock: MathCore.Clock {
    private(set) var utcNow: Date

    init(now: Date) {
        utcNow = now
    }

    var today: DateOnly { DateOnly.local(utcNow) }

    func advance(seconds: TimeInterval) {
        utcNow = utcNow.addingTimeInterval(seconds)
    }
}
