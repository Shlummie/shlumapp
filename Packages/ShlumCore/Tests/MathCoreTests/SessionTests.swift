import Foundation
import Testing
@testable import MathCore

@Suite struct PracticeSessionTests {
    @Test func invalidSubmitRecordsNothing() throws {
        let h = try Harness()
        let session = try h.service.startOrResumeDaily()
        #expect(try h.service.submit(session, raw: "12.5", responseMs: 3_000, culture: en) == .invalid(.decimal))
        #expect(h.store.attempts.isEmpty)
        #expect(session.phase == .awaitingAnswer)
        #expect(session.currentIndex == 0)
    }

    @Test func submitDuringFeedbackIsIgnored() throws {
        let h = try Harness()
        let session = try h.service.startOrResumeDaily()
        let answer = String(session.current!.problem.answer)
        #expect(try h.service.submit(session, raw: answer, responseMs: 3_000, culture: en).result != nil)
        #expect(session.phase == .feedback)
        #expect(try h.service.submit(session, raw: answer, responseMs: 3_000, culture: en) == .ignored)
        #expect(h.store.attempts.count == 1)
    }

    @Test func advanceWhileAwaitingAnswerDoesNothing() throws {
        let h = try Harness()
        let session = try h.service.startOrResumeDaily()
        try h.service.advance(session)
        #expect(session.currentIndex == 0)
        #expect(session.phase == .awaitingAnswer)
    }

    @Test func lastDailyAnswerCompletesTheSet() throws {
        let h = try Harness()
        let session = try h.service.startOrResumeDaily()
        let n = session.items.count
        for i in 0..<n {
            let outcome = try #require(try h.service.submit(session, raw: "0", responseMs: 2_000, culture: en).result)
            #expect(outcome.sessionCompleted == (i == n - 1))
            #expect(try h.store.getSession(session.id)?.status == (i == n - 1 ? .completed : .active))
            #expect(session.phase == .feedback)
            try h.service.advance(session)
        }

        #expect(session.phase == .completed)
        #expect(session.isFinished)
        #expect(try h.service.getDailyStatus().state == .completed)
        #expect(try h.service.submit(session, raw: "0", responseMs: 2_000, culture: en) == .ignored)
    }

    @Test func wrongAnswersAreClassified() throws {
        let h = try Harness()
        let session = try h.service.startOrResumeDaily()
        let answer = session.current!.problem.answer
        let outcome = try #require(try h.service.submit(session, raw: String(answer * 10), responseMs: 2_000, culture: en).result)
        #expect(!outcome.isCorrect)
        #expect(outcome.error == .placeValue)
        #expect(outcome.expected == answer)
    }

    @Test func endlessAdvanceStoresTheNextItem() throws {
        let h = try Harness()
        let session = try h.service.startEndless(.fixed(7))
        #expect(session.items.count == 1)
        _ = try h.service.submit(session, raw: String(session.current!.problem.answer), responseMs: 2_000, culture: en)
        try h.service.advance(session)
        #expect(session.items.count == 2)
        #expect(session.currentIndex == 1)
        #expect(try h.store.getItems(session.id).count == 2)
        #expect(session.current?.problem.level == 7)

        try h.service.endSession(session)
        let summary = try h.service.getSummary(session.id)
        #expect(summary.status == .ended)
        #expect(summary.answered == 1)
        #expect(try h.store.getSession(session.id)?.currentIndex == 1)
        #expect(session.isFinished)
    }

    @Test func endlessConfigChangeIsSaved() throws {
        let h = try Harness()
        let session = try h.service.startEndless(.adaptiveAt(3))
        let drill = EndlessConfig(adaptive: true, startLevel: 3, drill: .shortcut, shortcutFilter: .nearRound)
        try h.service.updateEndlessConfig(session, config: drill)
        try h.service.endSession(session)
        #expect(try h.service.getSummary(session.id).endlessConfig == drill)
    }

    @Test func dailyResultsShowOnlyTheirOwnLevelUps() throws {
        let h = try Harness()
        let daily = try h.service.startOrResumeDaily()
        _ = try h.service.submit(daily, raw: "0", responseMs: 2_000, culture: en)
        try h.service.advance(daily)

        // A level-up in endless practice while the daily set is still open.
        h.clock.advance(seconds: 60)
        let endless = try h.service.startEndless(.fixed(1))
        for _ in 0..<20 {
            h.clock.advance(seconds: 2)
            _ = try h.service.submit(endless, raw: String(endless.current!.problem.answer), responseMs: 1_500, culture: en)
            try h.service.advance(endless)
        }

        try h.service.endSession(endless)
        #expect(h.service.progressionLevel == 2)
        #expect(try h.service.getSummary(endless.id).levelUps == [2])

        while daily.phase != .completed {
            h.clock.advance(seconds: 2)
            _ = try h.service.submit(daily, raw: "0", responseMs: 2_000, culture: en)
            try h.service.advance(daily)
        }

        let summary = try h.service.getSummary(daily.id)
        #expect(summary.levelUps.isEmpty)
        #expect(summary.progressLevel == 1)
        #expect(summary.masteryAfter == 1)
    }

    @Test func adaptiveEndlessClimbsPastItsLevelOnlyByMasteringIt() throws {
        let h = try Harness()
        let session = try h.service.startEndless(.adaptiveAt(1))
        var answered = 0
        var levelUp: LevelUpInfo?
        while levelUp == nil && answered < 30 {
            // Fast, correct answers would climb every six answers without the ceiling at the progression level.
            #expect(session.workingLevel == 1)
            let outcome = try #require(try h.service.submit(session, raw: String(session.current!.problem.answer), responseMs: 1_500, culture: en).result)
            answered += 1
            levelUp = outcome.levelUp
            h.clock.advance(seconds: 2)
            try h.service.advance(session)
        }

        #expect(answered == ProgressionRules.requiredAttempts)
        #expect(levelUp == LevelUpInfo(newLevel: 2))
        #expect(h.service.progressionLevel == 2)
        #expect(session.workingLevel == 2)
    }

    @Test func correctAnswerIsRecognizedOnlyWhileWaitingForIt() throws {
        let h = try Harness()
        let session = try h.service.startOrResumeDaily()
        let answer = session.current!.problem.answer
        #expect(session.isCorrectAnswer(en.n0(answer), culture: en))
        #expect(!session.isCorrectAnswer(String(answer + 1), culture: en))
        #expect(!session.isCorrectAnswer("", culture: en))

        // Feedback is showing: the same text must not count again.
        _ = try h.service.submit(session, raw: String(answer), responseMs: 2_000, culture: en)
        #expect(!session.isCorrectAnswer(String(answer), culture: en))
    }

    @Test func responseTimeIsCapped() throws {
        let h = try Harness()
        let session = try h.service.startOrResumeDaily()
        let outcome = try #require(try h.service.submit(session, raw: "1", responseMs: 10_000_000, culture: en).result)
        #expect(outcome.responseMs == 300_000)
    }
}

/// The service-level parts of the C# StoreTests, run against the in-memory store.
@Suite struct ServiceStoreTests {
    @Test func secondDailyForTheSameDateIsRejected() throws {
        let store = InMemoryTrainingStore(seededAt: utc(2026, 3, 2))
        let date = DateOnly(year: 2026, month: 3, day: 2)
        func daily() -> SessionRecord {
            SessionRecord(id: UUID(), mode: .daily, localDate: date, status: .active, startedAtUtc: Date(), endedAtUtc: nil, configJson: nil, currentIndex: 0, activeMs: 0)
        }

        try store.createSession(daily(), items: [])
        #expect(throws: InMemoryStoreError.self) { try store.createSession(daily(), items: []) }
        var endless = daily()
        endless.mode = .endless
        try store.createSession(endless, items: [])
    }

    @Test func dailySetResumesCompletesAndRollsOver() throws {
        let first = try Harness()
        let session = try first.service.startOrResumeDaily()
        #expect(session.items.count == 20)
        try first.answer(session, 7)
        #expect(try first.service.getDailyStatus().state == .inProgress)

        let second = try first.restarted(seed: 99)
        let resumed = try second.service.startOrResumeDaily()
        #expect(resumed.id == session.id)
        #expect(resumed.currentIndex == 7)
        #expect(resumed.phase == .awaitingAnswer)
        #expect(resumed.items == session.items)
        #expect(Array(resumed.results.prefix(7)) == Array(session.results.prefix(7)))
        #expect(resumed.correct == session.correct)

        try second.answer(resumed, 13)
        #expect(resumed.phase == .completed)
        let status = try second.service.getDailyStatus()
        #expect(status.state == .completed)
        #expect(status.answered == 20)
        #expect(status.total == 20)

        let reopened = try second.service.startOrResumeDaily()
        #expect(reopened.id == session.id)
        #expect(reopened.phase == .completed)

        second.clock.advanceDays(1)
        let nextDay = try second.service.startOrResumeDaily()
        #expect(nextDay.id != session.id)
        try second.answer(nextDay, 2)

        second.clock.advanceDays(1)
        let third = try second.restarted().service.startOrResumeDaily()
        #expect(third.id != nextDay.id)
        #expect(try second.store.getSession(nextDay.id)?.status == .expired)
        #expect(try second.store.getSession(session.id)?.status == .completed)

        let summary = try second.service.getSummary(session.id)
        #expect(summary.answered == 20)
        #expect(summary.slots.map(\.total).reduce(0, +) == 20)
        #expect(summary.masteryAfter != nil)
    }

    @Test func orphanedEndlessSessionEndsAtStartup() throws {
        let h = try Harness()
        let session = try h.service.startEndless(.adaptiveAt(3))
        let correct = try h.answer(session, 30)

        let restarted = try h.restarted()
        try restarted.service.closeOrphanedSessions()
        let record = try #require(try h.store.getSession(session.id))
        #expect(record.status == .ended)
        #expect(record.endedAtUtc == (try h.store.getAttempts(session.id).last?.answeredAtUtc))

        let summary = try restarted.service.getSummary(session.id)
        #expect(summary.answered == 30)
        #expect(summary.correct == correct)
        #expect(summary.bestStreak == session.bestStreak)
        #expect(summary.mode == .endless)
        #expect(summary.endlessConfig == .adaptiveAt(3))
    }

    @Test func levelUpPersistsAcrossRestart() throws {
        let h = try Harness()
        var levelUps: [LevelUpInfo] = []
        let session = try h.service.startEndless(.fixed(1))
        for _ in 0..<20 {
            let outcome = try #require(try h.service.submit(session, raw: String(session.current!.problem.answer), responseMs: 1_500, culture: en).result)
            #expect(outcome.isCorrect)
            if let levelUp = outcome.levelUp {
                levelUps.append(levelUp)
            }

            h.clock.advance(seconds: 2)
            try h.service.advance(session)
        }

        #expect(levelUps == [LevelUpInfo(newLevel: 2)])
        let restarted = try h.restarted()
        #expect(restarted.service.progressionLevel == 2)
        let progress = try h.store.getLevelProgress()
        #expect(progress.first { $0.level == 1 }?.masteredAtUtc != nil)
        #expect(progress.first { $0.level == 2 }?.masteredAtUtc == nil)
        try restarted.service.endSession(session)
        #expect(try restarted.service.getSummary(session.id).levelUps == [2])
    }

    @Test func homeDashboardAndOverviewReflectPractice() throws {
        let h = try Harness()
        let daily = try h.service.startOrResumeDaily()
        try h.answer(daily, 20)
        let home = try h.service.getHomeSnapshot()
        #expect(home.daily.state == .completed)
        #expect(home.currentStreak == 1)
        #expect(home.weekAnswered == 20)
        let dashboard = try h.service.getDashboard(.all)
        #expect(dashboard.answered == 20)
        #expect(dashboard.calendar.last?.state == .completed)
        #expect(try h.service.getStreaks() == Streaks(current: 1, longest: 1))
        let overview = try h.service.getLevelOverview()
        #expect(overview.count == 20)
        #expect(overview[0].state == .current)
    }
}
