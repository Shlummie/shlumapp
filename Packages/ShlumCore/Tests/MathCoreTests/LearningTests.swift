import Foundation
import Testing
@testable import MathCore

private let now = utc(2026, 3, 2, 9, 0, 0)

@Suite struct DailySetBuilderTests {
    @Test(arguments: [(10, 2, 4, 2, 2), (20, 3, 10, 3, 4), (30, 5, 14, 5, 6), (40, 6, 20, 6, 8)])
    func countsFollowTheRatios(n: Int, warmup: Int, core: Int, challenge: Int, review: Int) {
        let counts = DailySetBuilder.counts(n)
        #expect(counts.warmup == warmup && counts.core == core && counts.challenge == challenge && counts.review == review)
        let layout = DailySetBuilder.layout(n)
        #expect(layout.filter { $0 == .warmup }.count == warmup)
        #expect(layout.filter { $0 == .core }.count == core)
        #expect(layout.filter { $0 == .challenge }.count == challenge)
        #expect(layout.filter { $0 == .review }.count == review)
    }

    @Test func twentyQuestionTemplate() {
        let layout = DailySetBuilder.layout(20)
        func positions(_ slot: SessionSlot) -> [Int] { layout.indices.filter { layout[$0] == slot } }
        #expect(positions(.warmup) == [0, 1, 2])
        #expect(positions(.review) == [5, 9, 13, 17])
        #expect(positions(.challenge) == [7, 11, 15])
    }

    @Test func levelOneWarmupsStayAtLevelOne() {
        let set = DailySetBuilder.build(progressionLevel: 1, n: 20, model: empty(), missed: [], SeededRandomSource(seed: 1))
        #expect(set.filter { $0.slot == .warmup }.allSatisfy { $0.problem.level == 1 })
        #expect(set.filter { $0.slot == .challenge }.allSatisfy { $0.problem.level == 2 })
        #expect(set.filter { $0.slot == .core }.allSatisfy { $0.problem.level == 1 })
    }

    @Test func warmupsAlternateBelowTheProgressionLevel() {
        let set = DailySetBuilder.build(progressionLevel: 8, n: 20, model: empty(), missed: [], SeededRandomSource(seed: 2))
        #expect(set.filter { $0.slot == .warmup }.map(\.problem.level) == [6, 7, 6])
    }

    @Test func levelTwentyChallengeStaysAtTwenty() {
        let set = DailySetBuilder.build(progressionLevel: 20, n: 20, model: empty(), missed: [], SeededRandomSource(seed: 3))
        #expect(set.filter { $0.slot == .challenge }.allSatisfy { $0.problem.level == 20 })
    }

    @Test func missedProblemsAppearInReviewSwapped() {
        let missed = [
            MissedProblem(problem: .multiply(47, 36, level: 9), lastWrongUtc: now.addingTimeInterval(-3_600)),
            MissedProblem(problem: .multiply(68, 79, level: 10), lastWrongUtc: now.addingTimeInterval(-7_200)),
            MissedProblem(problem: .multiply(23, 31, level: 8), lastWrongUtc: now.addingTimeInterval(-10_800)),
        ]
        let set = DailySetBuilder.build(progressionLevel: 9, n: 20, model: empty(), missed: missed, SeededRandomSource(seed: 4))
        let reviews = set.filter { $0.slot == .review }.map(\.problem)
        #expect(reviews[0] == .multiply(36, 47, level: 9))
        #expect(reviews[1] == .multiply(79, 68, level: 10))
        #expect(!reviews.dropFirst(2).contains { $0.key == missed[2].problem.key })
    }

    @Test func weakFactsAndWeakAreasFeedReview() {
        var attempts: [AttemptRecord] = []
        for i in 0..<12 {
            let carry = Problem(kind: .add, operands: [1410, 282 + i], level: nil, drill: .carryAddition, shortcuts: .none)
            attempts.append(attempt(carry, i, correct: false))
        }

        let model = LearnerModel.build(attempts.reversed(), nowUtc: now)
        #expect(model.weakestArea == .carrying)
        let set = DailySetBuilder.build(progressionLevel: 9, n: 20, model: model, missed: [], SeededRandomSource(seed: 5))
        #expect(set.filter { $0.slot == .review }.allSatisfy { $0.problem.drill == .carryAddition })
    }

    @Test(arguments: [1, 10, 20])
    func noKeyRepeatsWithinASet(p: Int) {
        for seed in 0..<20 {
            let set = DailySetBuilder.build(progressionLevel: p, n: 40, model: empty(), missed: [], SeededRandomSource(seed: seed))
            #expect(set.count == 40)
            #expect(Set(set.map(\.problem.key)).count == set.count)
        }
    }

    @Test func sameSeedSameSet() {
        let a = DailySetBuilder.build(progressionLevel: 12, n: 20, model: empty(), missed: [], SeededRandomSource(seed: 42))
        let b = DailySetBuilder.build(progressionLevel: 12, n: 20, model: empty(), missed: [], SeededRandomSource(seed: 42))
        #expect(a.map(\.slot) == b.map(\.slot))
        #expect(a.map(\.problem) == b.map(\.problem))
    }

    private func empty() -> LearnerModel { LearnerModel.build([], nowUtc: now) }
}

func attempt(_ problem: Problem, _ position: Int, correct: Bool) -> AttemptRecord {
    AttemptRecord(
        sessionId: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)), position: position, mode: .endless, slot: .endless,
        problem: problem, expected: problem.answer, given: correct ? problem.answer : problem.answer + 100, givenText: "x",
        isCorrect: correct, responseMs: 5_000, errorKind: correct ? nil : .carry,
        answeredAtUtc: now.addingTimeInterval(Double(position) * 60), localDate: DateOnly(year: 2026, month: 3, day: 2))
}

@Suite struct ProgressionRulesTests {
    private func fresh(_ p: Int = 1) -> ProgressionState {
        ProgressionState((1...p).map {
            LevelProgressRecord(level: $0, unlockedAtUtc: now.addingTimeInterval(-86_400), masteredAtUtc: $0 < p ? now.addingTimeInterval(-86_400) : nil)
        })
    }

    private func window(_ n: Int, _ correct: Int, _ ms: Int) -> [LevelSample] {
        (0..<n).map { LevelSample(isCorrect: $0 < correct, responseMs: ms) }
    }

    @Test func tenAttemptsAtNinetyPercentWithinTargetPromote() {
        let state = fresh()
        let w = window(10, 9, 3_000)
        #expect(ProgressionRules.mastery(level: 1, window: w) == 1.0)
        let changed = state.apply(level: 1, window: w, nowUtc: now)
        #expect(state.level == 2)
        #expect(state.isMastered(1))
        #expect(changed.contains { $0.level == 2 && $0.masteredAtUtc == nil })
    }

    @Test func nineAttemptsDoNotPromote() {
        let state = fresh()
        let w = window(9, 9, 1_000)
        #expect(state.apply(level: 1, window: w, nowUtc: now).isEmpty)
        #expect(state.level == 1)
        #expect(abs(ProgressionRules.mastery(level: 1, window: w) - 9 / 10.0) < 1e-6)
    }

    @Test func perfectButSlowDoesNotPromote() {
        let state = fresh()
        let w = window(15, 15, 5_000)
        #expect(state.apply(level: 1, window: w, nowUtc: now).isEmpty)
        #expect(state.level == 1)
        #expect(abs(ProgressionRules.mastery(level: 1, window: w) - 4_000 / 5_000.0) < 1e-6)
    }

    @Test func belowNinetyPercentDoesNotPromote() {
        #expect(fresh().apply(level: 1, window: window(15, 13, 1_000), nowUtc: now).isEmpty)
        #expect(!fresh().apply(level: 1, window: window(15, 14, 1_000), nowUtc: now).isEmpty)
    }

    @Test func masteringAHigherLevelSkipsAhead() {
        let state = fresh(3)
        state.apply(level: 6, window: window(10, 10, 1_000), nowUtc: now)
        #expect(state.level == 7)
        #expect((1...6).allSatisfy { state.isMastered($0) })
        #expect(!state.isMastered(7))
    }

    @Test func lowerLevelsDoNotChangeProgression() {
        let state = fresh(5)
        #expect(state.apply(level: 2, window: window(10, 10, 1_000), nowUtc: now).isEmpty)
        #expect(state.level == 5)
    }

    @Test func levelTwentyCaps() {
        let state = fresh(20)
        let changed = state.apply(level: 20, window: window(10, 10, 1_000), nowUtc: now)
        #expect(state.level == 20)
        #expect(state.isMastered(20))
        #expect(changed.count == 1)
        #expect(state.apply(level: 20, window: window(10, 10, 1_000), nowUtc: now).isEmpty)
    }

    @Test func noAnswersMeansNoMastery() {
        #expect(ProgressionRules.mastery(level: 5, window: []) == 0)
        #expect(ProgressionRules.mastery(level: 5, window: window(10, 0, 1_000)) == 0)
    }

    @Test func medianAveragesTheMiddlePair() {
        #expect(ProgressionRules.median([]) == nil)
        #expect(ProgressionRules.median([5, 1, 3]) == 3)
        #expect(ProgressionRules.median([4, 1, 3, 2]) == 2.5)
    }
}

@Suite struct AdaptiveDifficultyTests {
    private func run(_ adaptive: AdaptiveDifficulty, _ correct: Int, _ ms: Int, ceiling: Int = LevelCatalog.levelCount) -> Int {
        let level = adaptive.workingLevel
        for i in 0..<6 {
            adaptive.record(level: level, isCorrect: i < correct, responseMs: ms, ceiling: ceiling)
        }

        return adaptive.workingLevel
    }

    @Test func fiveOfSixFastGoesUp() { #expect(run(AdaptiveDifficulty(startLevel: 5), 5, 1_000) == 6) }

    @Test func sixOfSixSlowStays() { #expect(run(AdaptiveDifficulty(startLevel: 5), 6, LevelCatalog.get(5).targetMedianMs + 1) == 5) }

    @Test func threeOfSixGoesDown() { #expect(run(AdaptiveDifficulty(startLevel: 5), 3, 1_000) == 4) }

    @Test func fourOfSixStays() { #expect(run(AdaptiveDifficulty(startLevel: 5), 4, 1_000) == 5) }

    @Test func staysWithinBounds() {
        #expect(run(AdaptiveDifficulty(startLevel: 1), 0, 1_000) == 1)
        #expect(run(AdaptiveDifficulty(startLevel: 20), 6, 1_000) == 20)
        #expect(AdaptiveDifficulty(startLevel: -4).workingLevel == 1)
        #expect(AdaptiveDifficulty(startLevel: 40).workingLevel == 20)
    }

    @Test func goodAnswersClimbOnlyUpToTheCeiling() {
        #expect(run(AdaptiveDifficulty(startLevel: 5), 6, 1_000, ceiling: 5) == 5)
        let below = AdaptiveDifficulty(startLevel: 3)
        #expect(run(below, 6, 1_000, ceiling: 5) == 4)
        #expect(run(below, 6, 1_000, ceiling: 5) == 5)
        #expect(run(below, 6, 1_000, ceiling: 5) == 5)
        #expect(run(below, 3, 1_000, ceiling: 5) == 4)
    }

    @Test func advanceMovesUpOnlyAndStartsAFreshWindow() {
        let adaptive = AdaptiveDifficulty(startLevel: 5)
        for _ in 0..<5 {
            adaptive.record(level: 5, isCorrect: true, responseMs: 1_000, ceiling: 5)
        }

        adaptive.advance(to: 6)
        #expect(adaptive.workingLevel == 6)
        for _ in 0..<5 {
            #expect(!adaptive.record(level: 6, isCorrect: false, responseMs: 1_000, ceiling: 6))
        }

        adaptive.advance(to: 3)
        #expect(adaptive.workingLevel == 6)
        adaptive.advance(to: 40)
        #expect(adaptive.workingLevel == 20)
    }

    @Test func windowClearsAfterAChange() {
        let adaptive = AdaptiveDifficulty(startLevel: 5)
        _ = run(adaptive, 6, 1_000)
        #expect(adaptive.workingLevel == 6)
        for _ in 0..<5 {
            #expect(!adaptive.record(level: 6, isCorrect: true, responseMs: 1_000, ceiling: 20))
        }

        #expect(adaptive.record(level: 6, isCorrect: true, responseMs: 1_000, ceiling: 20))
        #expect(adaptive.workingLevel == 7)
    }

    @Test func otherLevelsAreIgnored() {
        let adaptive = AdaptiveDifficulty(startLevel: 5)
        for _ in 0..<12 {
            adaptive.record(level: 4, isCorrect: false, responseMs: 1_000, ceiling: 20)
        }

        #expect(adaptive.workingLevel == 5)
    }
}

@Suite struct LearnerModelTests {
    @Test func weakFactsNeedExposureAndLowAccuracy() {
        // 78 × 9 has the facts 8 × 9 and 7 × 9; three wrong answers expose each by 1.5.
        let wrong = (0..<3).map { attempt(.multiply(78, 9, level: 5), $0, correct: false) }
        let model = LearnerModel.build(wrong.reversed(), nowUtc: now)
        #expect(model.weakFacts.isEmpty)
        let more = (3..<6).map { attempt(.multiply(78, 9, level: 5), $0, correct: false) }
        let both = LearnerModel.build((wrong + more).reversed(), nowUtc: now)
        #expect(both.weakFacts[.of(8, 9)] == 0.85)
        #expect(both.weakFacts[.of(7, 9)] == 0.85)
        #expect(both.levelWindow(5).count == 6)
        #expect(both.mistakeCounts[.carry] == 6)
        #expect(both.recentKeys == ["M:9x78"])
    }

    @Test func factsOlderThanNinetyDaysAreIgnored() {
        let old = (0..<6).map { attempt(.multiply(78, 9, level: 5), $0, correct: false) }
        let model = LearnerModel.build(old.reversed(), nowUtc: now.addingTimeInterval(91 * 86_400))
        #expect(model.weakFacts.isEmpty)
        #expect(model.levelWindow(5).count == 6)
    }
}
