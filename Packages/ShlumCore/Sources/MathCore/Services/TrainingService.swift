import Foundation

/// The only orchestrator of practice. It records every answer before the session moves on,
/// and it marks a daily set completed in the same transaction as its last answer.
/// Not thread-safe: use it from one actor (the app uses the main actor).
public final class TrainingService {
    public static let missedWindowDays = 14

    private let store: TrainingStore
    private let settings: SettingsStore
    private let clock: Clock
    private let rng: RandomSource
    private var model = LearnerModel()
    private var progression = ProgressionState([])

    public init(store: TrainingStore, settings: SettingsStore, clock: Clock, rng: RandomSource) throws {
        self.store = store
        self.settings = settings
        self.clock = clock
        self.rng = rng
        try reloadFromStore()
    }

    public var progressionLevel: Int { progression.level }

    /// Rebuilds the learner model and progression from the store, for example after an import.
    public func reloadFromStore() throws {
        let attempts = try store.getRecentAttempts(LearnerModel.historySize)
        let progress = try store.getLevelProgress()
        model = LearnerModel.build(attempts, nowUtc: clock.utcNow)
        progression = ProgressionState(progress)
    }

    public func getDailyStatus() throws -> DailyStatus {
        guard let record = try store.getDailySession(clock.today) else {
            return DailyStatus(state: .notStarted, sessionId: nil, answered: 0, correct: 0, total: try settings.load().dailyQuestionCount)
        }

        let attempts = try store.getAttempts(record.id)
        let total = try store.getItems(record.id).count
        let state: DailyState = record.status == .completed ? .completed : .inProgress
        return DailyStatus(state: state, sessionId: record.id, answered: attempts.count, correct: attempts.filter(\.isCorrect).count, total: total)
    }

    public func startOrResumeDaily() throws -> PracticeSession {
        let today = clock.today
        for stale in try store.getActiveSessions() where stale.mode == .daily && stale.localDate < today {
            try close(stale, .expired)
        }

        if let existing = try store.getDailySession(today) {
            return try load(existing)
        }

        let p = progression.level
        let n = try settings.load().dailyQuestionCount
        let missed = try store.getMissedProblems(today.addingDays(1 - Self.missedWindowDays))
        let set = DailySetBuilder.build(progressionLevel: p, n: n, model: model, missed: missed, rng)
        let id = UUID()
        let items = set.enumerated().map { SessionItem(position: $0.offset, slot: $0.element.slot, problem: $0.element.problem) }
        let record = SessionRecord(
            id: id, mode: .daily, localDate: today, status: .active, startedAtUtc: clock.utcNow, endedAtUtc: nil,
            configJson: SessionConfigJson.daily(p), currentIndex: 0, activeMs: 0)
        try store.createSession(record, items: items.map { SessionItemRecord(sessionId: id, position: $0.position, slot: $0.slot, problem: $0.problem) })
        return PracticeSession(id: id, mode: .daily, localDate: today, items: items, startProgressionLevel: p, config: .adaptiveAt(p))
    }

    public func startEndless(_ config: EndlessConfig) throws -> PracticeSession {
        var config = config
        config.startLevel = LevelCatalog.clamp(config.startLevel)
        let id = UUID()
        let session = PracticeSession(
            id: id, mode: .endless, localDate: clock.today, items: [], startProgressionLevel: progression.level, config: config)
        let first = SessionItem(
            position: 0, slot: .endless,
            problem: EndlessPolicy.next(config: config, adaptive: session.adaptive, model: model, history: [], rng))
        let record = SessionRecord(
            id: id, mode: .endless, localDate: clock.today, status: .active, startedAtUtc: clock.utcNow, endedAtUtc: nil,
            configJson: SessionConfigJson.endless(config), currentIndex: 0, activeMs: 0)
        try store.createSession(record, items: [SessionItemRecord(sessionId: id, position: first.position, slot: first.slot, problem: first.problem)])
        session.appendItem(first)
        return session
    }

    public func submit(_ session: PracticeSession, raw: String, responseMs: Int, culture: NumberCulture) throws -> SubmitOutcome {
        guard session.canSubmit, let item = session.current else {
            return .ignored
        }

        let parsed = AnswerParser.parse(raw, culture: culture)
        if !parsed.isValid {
            return .invalid(parsed.error)
        }

        let problem = item.problem
        let now = clock.utcNow
        let ms = AttemptRecord.capResponse(responseMs)
        let isCorrect = parsed.value == problem.answer
        let error: ErrorKind? = isCorrect ? nil : MistakeClassifier.classify(problem, given: parsed.value)
        let completes = session.mode == .daily && session.currentIndex == session.items.count - 1
        let attempt = AttemptRecord(
            sessionId: session.id, position: item.position, mode: session.mode, slot: item.slot, problem: problem,
            expected: problem.answer, given: parsed.value, givenText: raw.trimmingCharacters(in: .whitespacesAndNewlines),
            isCorrect: isCorrect, responseMs: ms, errorKind: error, answeredAtUtc: now, localDate: clock.today)

        try store.recordAttempt(
            attempt, nextIndex: session.currentIndex + 1, activeMs: session.activeMs + ms, status: completes ? .completed : .active)

        model.add(attempt)
        var levelUp: LevelUpInfo?
        if problem.kind == .multiply, let level = problem.level {
            let before = progression.level
            for changed in progression.apply(level: level, window: model.levelWindow(level), nowUtc: now) {
                try store.upsertLevelProgress(changed)
            }

            if progression.level > before {
                levelUp = LevelUpInfo(newLevel: progression.level)
            }

            // Adaptive endless climbs freely up to the progression level (or a higher chosen start) and past it only
            // by mastery: a level-up moves it straight on to the new level.
            session.adaptive?.record(
                level: level, isCorrect: isCorrect, responseMs: ms, ceiling: max(progression.level, session.config.startLevel))
            if levelUp != nil {
                session.adaptive?.advance(to: progression.level)
            }
        }

        let result = AttemptResult(
            isCorrect: isCorrect, expected: problem.answer, given: parsed.value, error: error, responseMs: ms, levelUp: levelUp,
            sessionCompleted: completes)
        session.applyResult(result)
        return .recorded(result)
    }

    /// Moves from feedback to the next question. Endless sessions generate and store the next item first.
    public func advance(_ session: PracticeSession) throws {
        if session.phase != .feedback {
            return
        }

        if session.mode == .endless && !session.isFinished && session.currentIndex + 1 >= session.items.count {
            let history = session.items.map(\.problem)
            let next = EndlessPolicy.next(config: session.config, adaptive: session.adaptive, model: model, history: history, rng)
            let item = SessionItem(position: session.items.count, slot: .endless, problem: next)
            try store.appendItem(SessionItemRecord(sessionId: session.id, position: item.position, slot: item.slot, problem: item.problem))
            session.appendItem(item)
        }

        session.advance()
    }

    /// Applies from the next problem. The working level resets only when the start level or mode changes.
    public func updateEndlessConfig(_ session: PracticeSession, config: EndlessConfig) throws {
        if session.mode != .endless {
            return
        }

        var config = config
        config.startLevel = LevelCatalog.clamp(config.startLevel)
        let keepAdaptive = config.adaptive && session.config.adaptive && session.config.startLevel == config.startLevel
        session.config = config
        if !keepAdaptive {
            session.adaptive = config.adaptive ? AdaptiveDifficulty(startLevel: config.startLevel) : nil
        }

        try store.updateSessionConfig(session.id, configJson: SessionConfigJson.endless(config))
    }

    public func saveActiveTime(_ session: PracticeSession) throws {
        try store.updateSession(session.id, currentIndex: session.answeredIndex, activeMs: session.activeMs, status: session.status, endedAtUtc: nil)
    }

    /// Saves an endless session as ended. A daily set only saves its time: it stays active until its last answer.
    public func endSession(_ session: PracticeSession) throws {
        if session.mode == .endless {
            if session.status == .active {
                let answered = session.answeredIndex
                session.markEnded()
                try store.updateSession(session.id, currentIndex: answered, activeMs: session.activeMs, status: .ended, endedAtUtc: clock.utcNow)
            }
        } else {
            try store.updateSession(session.id, currentIndex: session.answeredIndex, activeMs: session.activeMs, status: session.status, endedAtUtc: nil)
        }
    }

    public func getSummary(_ sessionId: UUID) throws -> SessionSummary {
        guard let record = try store.getSession(sessionId) else {
            throw TrainingServiceError("Session \(sessionId) does not exist.")
        }

        let attempts = try store.getAttempts(sessionId)
        let slots = attempts.orderedGroups(by: \.slot)
            .stableSorted { $0.key < $1.key }
            .map { SlotScore(slot: $0.key, correct: $0.items.filter(\.isCorrect).count, total: $0.items.count) }

        var best = 0
        var run = 0
        for attempt in attempts {
            run = attempt.isCorrect ? run + 1 : 0
            best = max(best, run)
        }

        let mistakes = attempts.filter { !$0.isCorrect }
            .map { MistakeEntry(problem: $0.problem, given: $0.given, expected: $0.expected, error: $0.errorKind ?? .other) }
        let levels = Set(attempts.compactMap(\.problem.level)).sorted()

        var progressLevel: Int?
        var before: Double?
        var after: Double?
        let progress = try store.getLevelProgress()
        if record.mode == .daily {
            // Mastery of the set's level just before the first answer and just after the last one.
            // A level that was completed by then shows 100%.
            let level = SessionConfigJson.readProgressionLevel(record.configJson) ?? progressionLevel
            let firstAt = attempts.map(\.answeredAtUtc).min() ?? record.startedAtUtc
            let lastAt = attempts.map(\.answeredAtUtc).max() ?? record.startedAtUtc
            let masteredAt = progress.first { $0.level == level }?.masteredAtUtc
            if let masteredAt, masteredAt < firstAt {
                before = 1
            } else {
                before = ProgressionRules.mastery(
                    level: level, window: try store.getLevelAttempts(level, beforeUtc: firstAt, max: ProgressionRules.windowSize))
            }

            if let masteredAt, masteredAt <= lastAt {
                after = 1
            } else {
                after = ProgressionRules.mastery(
                    level: level, window: try store.getLevelAttempts(level, beforeUtc: Self.justAfter(lastAt), max: ProgressionRules.windowSize))
            }

            progressLevel = level
        }

        // A level unlocks at the exact time of the answer that earned it. Level 1 is open from the start, and
        // skip-ahead rows (mastered when unlocked) are not level-ups.
        let answeredAt = Set(attempts.map(\.answeredAtUtc))
        let levelUps = progress
            .filter { $0.level > 1 && answeredAt.contains($0.unlockedAtUtc) && $0.masteredAtUtc != $0.unlockedAtUtc }
            .map(\.level)
            .sorted()

        return SessionSummary(
            id: record.id,
            mode: record.mode,
            localDate: record.localDate,
            status: record.status,
            answered: attempts.count,
            correct: attempts.filter(\.isCorrect).count,
            slots: slots,
            bestStreak: best,
            medianCorrectMs: ProgressionRules.median(attempts.filter(\.isCorrect).map(\.responseMs)),
            levelsPracticed: levels,
            mistakes: mistakes,
            progressLevel: progressLevel,
            masteryBefore: before,
            masteryAfter: after,
            levelUps: levelUps,
            endlessConfig: record.mode == .endless ? SessionConfigJson.readEndless(record.configJson) : nil)
    }

    /// At startup: active endless sessions end, and past daily sets that were never finished expire.
    public func closeOrphanedSessions() throws {
        let today = clock.today
        for session in try store.getActiveSessions() {
            if session.mode == .endless {
                try close(session, .ended)
            } else if session.localDate < today {
                try close(session, .expired)
            }
        }
    }

    public func getHomeSnapshot() throws -> HomeSnapshot {
        let p = progression.level
        let completed = progression.masteredCount
        let today = clock.today
        let window = try store.getLevelAttempts(p, beforeUtc: nil, max: ProgressionRules.windowSize)
        return StatisticsCalculator.home(
            progressionLevel: p,
            completedLevels: completed,
            mastery: ProgressionRules.mastery(level: p, window: window),
            daily: try getDailyStatus(),
            dailyDays: try store.getDailyDays(),
            recentAttempts: try store.getAttemptsSince(today.addingDays(-13)),
            today: today)
    }

    public func getDashboard(_ range: DashboardRange) throws -> DashboardSnapshot {
        let mastered = Set(progression.records.filter { $0.masteredAtUtc != nil }.map(\.level))
        let input = DashboardInput(
            attempts: try store.getAttemptsSince(nil), dailyDays: try store.getDailyDays(), progressionLevel: progression.level,
            masteredLevels: mastered, today: clock.today)
        return StatisticsCalculator.dashboard(input, range: range)
    }

    /// Current and longest run of completed daily sets.
    public func getStreaks() throws -> Streaks {
        StreakCalculator.fromDailyDays(try store.getDailyDays(), today: clock.today)
    }

    /// State and last-30 statistics of every level, for level pickers.
    public func getLevelOverview() throws -> [LevelStat] {
        let p = progression.level
        let mastered = Set(progression.records.filter { $0.masteredAtUtc != nil }.map(\.level))
        var levels: [LevelStat] = []
        levels.reserveCapacity(LevelCatalog.levelCount)
        for level in 1...LevelCatalog.levelCount {
            let window = try store.getLevelAttempts(level, beforeUtc: nil, max: ProgressionRules.windowSize)
            let completed = mastered.contains(level) || level < p
            let state: LevelState = completed ? .completed : level == p ? .current : .open
            levels.append(LevelStat(
                level: level,
                n: window.count,
                accuracy: window.isEmpty ? nil : Double(window.filter(\.isCorrect).count) / Double(window.count),
                medianMs: ProgressionRules.medianCorrectMs(window),
                mastery: completed ? 1 : ProgressionRules.mastery(level: level, window: window),
                state: state))
        }

        return levels
    }

    /// The smallest time after `date` that a store comparing either `Date` values or 7-digit UTC text still orders after it
    /// (C# `AddTicks(1)`).
    static func justAfter(_ date: Date) -> Date {
        let t = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: max(t.nextUp, t + 1e-7))
    }

    private func load(_ record: SessionRecord) throws -> PracticeSession {
        let items = try store.getItems(record.id).map { SessionItem(position: $0.position, slot: $0.slot, problem: $0.problem) }
        let attempts = try store.getAttempts(record.id)
        let startLevel = SessionConfigJson.readProgressionLevel(record.configJson) ?? progression.level
        let config = (record.mode == .endless ? SessionConfigJson.readEndless(record.configJson) : nil) ?? .adaptiveAt(startLevel)
        let session = PracticeSession(
            id: record.id, mode: record.mode, localDate: record.localDate, items: items, startProgressionLevel: startLevel, config: config)
        session.restore(attempts, currentIndex: record.currentIndex, activeMs: record.activeMs, status: record.status)
        return session
    }

    private func close(_ session: SessionRecord, _ status: SessionStatus) throws {
        let attempts = try store.getAttempts(session.id)
        let endedAt = attempts.map(\.answeredAtUtc).max() ?? session.startedAtUtc
        try store.updateSession(session.id, currentIndex: session.currentIndex, activeMs: session.activeMs, status: status, endedAtUtc: endedAt)
    }
}
