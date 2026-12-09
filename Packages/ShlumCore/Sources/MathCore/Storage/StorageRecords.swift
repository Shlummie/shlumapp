import Foundation

public struct SessionRecord: Hashable, Sendable {
    public var id: UUID
    public var mode: SessionMode
    public var localDate: DateOnly
    public var status: SessionStatus
    public var startedAtUtc: Date
    public var endedAtUtc: Date?
    public var configJson: String?
    public var currentIndex: Int
    public var activeMs: Int

    public init(
        id: UUID, mode: SessionMode, localDate: DateOnly, status: SessionStatus, startedAtUtc: Date, endedAtUtc: Date?,
        configJson: String?, currentIndex: Int, activeMs: Int
    ) {
        self.id = id
        self.mode = mode
        self.localDate = localDate
        self.status = status
        self.startedAtUtc = startedAtUtc
        self.endedAtUtc = endedAtUtc
        self.configJson = configJson
        self.currentIndex = currentIndex
        self.activeMs = activeMs
    }
}

public struct SessionItemRecord: Hashable, Sendable {
    public var sessionId: UUID
    public var position: Int
    public var slot: SessionSlot
    public var problem: Problem

    public init(sessionId: UUID, position: Int, slot: SessionSlot, problem: Problem) {
        self.sessionId = sessionId
        self.position = position
        self.slot = slot
        self.problem = problem
    }
}

public struct LevelProgressRecord: Hashable, Sendable {
    public var level: Int
    public var unlockedAtUtc: Date
    public var masteredAtUtc: Date?

    public init(level: Int, unlockedAtUtc: Date, masteredAtUtc: Date?) {
        self.level = level
        self.unlockedAtUtc = unlockedAtUtc
        self.masteredAtUtc = masteredAtUtc
    }
}

/// A problem whose latest attempt in the window was wrong.
public struct MissedProblem: Hashable, Sendable {
    public var problem: Problem
    public var lastWrongUtc: Date

    public init(problem: Problem, lastWrongUtc: Date) {
        self.problem = problem
        self.lastWrongUtc = lastWrongUtc
    }
}

/// One daily set summarized for streaks and the calendar.
public struct DailyDayRecord: Hashable, Sendable {
    public var date: DateOnly
    public var sessionId: UUID
    public var status: SessionStatus
    public var answered: Int
    public var correct: Int
    public var total: Int

    public init(date: DateOnly, sessionId: UUID, status: SessionStatus, answered: Int, correct: Int, total: Int) {
        self.date = date
        self.sessionId = sessionId
        self.status = status
        self.answered = answered
        self.correct = correct
        self.total = total
    }
}

/// Persistence of practice (C# `ITrainingStore`). Orders and filters follow the SQLite store of the Windows app;
/// "id" below means insertion order.
public protocol TrainingStore: AnyObject {
    func getDailySession(_ localDate: DateOnly) throws -> SessionRecord?

    func getSession(_ id: UUID) throws -> SessionRecord?

    /// Sessions with status active, ordered by start time.
    func getActiveSessions() throws -> [SessionRecord]

    /// Stores the session and its items in one transaction. A second daily set for the same date must fail.
    func createSession(_ session: SessionRecord, items: [SessionItemRecord]) throws

    func appendItem(_ item: SessionItemRecord) throws

    /// Sets index, active time, and status; `endedAtUtc` nil keeps the stored end time.
    func updateSession(_ id: UUID, currentIndex: Int, activeMs: Int, status: SessionStatus, endedAtUtc: Date?) throws

    /// Replaces the session's `config_json`, for example after an endless difficulty change.
    func updateSessionConfig(_ id: UUID, configJson: String) throws

    /// Stores the attempt and the session's index, active time, and status in one transaction.
    /// The session's end time becomes the answer time when `status` is completed.
    func recordAttempt(_ attempt: AttemptRecord, nextIndex: Int, activeMs: Int, status: SessionStatus) throws

    /// Items of one session in position order.
    func getItems(_ sessionId: UUID) throws -> [SessionItemRecord]

    /// Attempts of one session in position order.
    func getAttempts(_ sessionId: UUID) throws -> [AttemptRecord]

    /// Newest first (answer time, then id, descending).
    func getRecentAttempts(_ max: Int) throws -> [AttemptRecord]

    /// Oldest first (answer time, then id). Nil returns every attempt.
    func getAttemptsSince(_ from: DateOnly?) throws -> [AttemptRecord]

    /// Problems whose latest attempt on or after `since` was wrong, newest first.
    func getMissedProblems(_ since: DateOnly) throws -> [MissedProblem]

    /// Every daily set, oldest first.
    func getDailyDays() throws -> [DailyDayRecord]

    /// Leveled multiplication attempts at one level answered before `beforeUtc` (nil: all), newest first.
    func getLevelAttempts(_ level: Int, beforeUtc: Date?, max: Int) throws -> [LevelSample]

    /// Level progress in level order.
    func getLevelProgress() throws -> [LevelProgressRecord]

    func upsertLevelProgress(_ record: LevelProgressRecord) throws
}

/// Persistence of settings (C# `ISettingsStore`).
public protocol SettingsStore: AnyObject {
    func load() throws -> AppSettings

    func save(_ settings: AppSettings) throws
}

/// Every progress row, for export and import.
public struct ProgressSnapshot: Hashable, Sendable {
    public var levelProgress: [LevelProgressRecord]
    public var sessions: [SessionRecord]
    public var items: [SessionItemRecord]
    public var attempts: [AttemptRecord]

    public init(levelProgress: [LevelProgressRecord], sessions: [SessionRecord], items: [SessionItemRecord], attempts: [AttemptRecord]) {
        self.levelProgress = levelProgress
        self.sessions = sessions
        self.items = items
        self.attempts = attempts
    }
}

/// A training store that can read and replace all progress at once (the C# porter's direct table access).
public protocol ProgressStore: TrainingStore {
    /// Every row. Attempts come in insertion (id) order.
    func progressSnapshot() throws -> ProgressSnapshot

    /// In one transaction: deletes all attempts, items, sessions, and level progress, then inserts the snapshot's rows in order.
    func replaceProgress(with snapshot: ProgressSnapshot) throws
}
