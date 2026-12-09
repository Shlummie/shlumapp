import Foundation

public struct InMemoryStoreError: Error, Hashable, Sendable, CustomStringConvertible {
    public let description: String

    public init(_ description: String) {
        self.description = description
    }
}

public final class InMemorySettingsStore: SettingsStore {
    public var current: AppSettings

    public init(_ current: AppSettings = AppSettings()) {
        self.current = current
    }

    public func load() throws -> AppSettings { current }

    public func save(_ settings: AppSettings) throws { current = settings }
}

/// A list-backed store with the same contract as the SQLite store. For tests and UI-test mode.
public final class InMemoryTrainingStore: ProgressStore {
    private var sessions: [SessionRecord] = []
    private var items: [SessionItemRecord] = []
    private var progress: [Int: LevelProgressRecord] = [:]

    /// Attempts in insertion (id) order.
    public private(set) var attempts: [AttemptRecord] = []

    /// A new store with level 1 unlocked at `seededAt`, like a freshly migrated database.
    public init(seededAt: Date) {
        progress[1] = LevelProgressRecord(level: 1, unlockedAtUtc: seededAt, masteredAtUtc: nil)
    }

    public func getDailySession(_ localDate: DateOnly) throws -> SessionRecord? {
        sessions.first { $0.mode == .daily && $0.localDate == localDate }
    }

    public func getSession(_ id: UUID) throws -> SessionRecord? {
        sessions.first { $0.id == id }
    }

    public func getActiveSessions() throws -> [SessionRecord] {
        sessions.filter { $0.status == .active }.stableSorted { $0.startedAtUtc < $1.startedAtUtc }
    }

    public func createSession(_ session: SessionRecord, items newItems: [SessionItemRecord]) throws {
        if session.mode == .daily, try getDailySession(session.localDate) != nil {
            throw InMemoryStoreError("A daily set already exists for this date.")
        }

        if sessions.contains(where: { $0.id == session.id }) {
            throw InMemoryStoreError("Duplicate session id.")
        }

        sessions.append(session)
        items.append(contentsOf: newItems)
    }

    public func appendItem(_ item: SessionItemRecord) throws {
        if items.contains(where: { $0.sessionId == item.sessionId && $0.position == item.position }) {
            throw InMemoryStoreError("Duplicate item.")
        }

        items.append(item)
    }

    public func updateSession(_ id: UUID, currentIndex: Int, activeMs: Int, status: SessionStatus, endedAtUtc: Date?) throws {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else {
            return
        }

        sessions[index].currentIndex = currentIndex
        sessions[index].activeMs = activeMs
        sessions[index].status = status
        if let endedAtUtc {
            sessions[index].endedAtUtc = endedAtUtc
        }
    }

    public func updateSessionConfig(_ id: UUID, configJson: String) throws {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else {
            return
        }

        sessions[index].configJson = configJson
    }

    public func recordAttempt(_ attempt: AttemptRecord, nextIndex: Int, activeMs: Int, status: SessionStatus) throws {
        if attempts.contains(where: { $0.sessionId == attempt.sessionId && $0.position == attempt.position }) {
            throw InMemoryStoreError("Duplicate attempt.")
        }

        attempts.append(attempt)
        try updateSession(
            attempt.sessionId, currentIndex: nextIndex, activeMs: activeMs, status: status,
            endedAtUtc: status == .completed ? attempt.answeredAtUtc : nil)
    }

    public func getItems(_ sessionId: UUID) throws -> [SessionItemRecord] {
        items.filter { $0.sessionId == sessionId }.stableSorted { $0.position < $1.position }
    }

    public func getAttempts(_ sessionId: UUID) throws -> [AttemptRecord] {
        attempts.filter { $0.sessionId == sessionId }.stableSorted { $0.position < $1.position }
    }

    public func getRecentAttempts(_ max: Int) throws -> [AttemptRecord] {
        Array(newestFirst(attempts.indices).prefix(Swift.max(0, max)).map { attempts[$0] })
    }

    public func getAttemptsSince(_ from: DateOnly?) throws -> [AttemptRecord] {
        let indices = attempts.indices.filter { from == nil || attempts[$0].localDate >= from! }
        return newestFirst(indices).reversed().map { attempts[$0] }
    }

    public func getMissedProblems(_ since: DateOnly) throws -> [MissedProblem] {
        var latestByKey: [String: Int] = [:]
        for index in attempts.indices where attempts[index].localDate >= since {
            let key = attempts[index].problem.key
            if let current = latestByKey[key], isNewer(current, than: index) {
                continue
            }

            latestByKey[key] = index
        }

        return newestFirst(Array(latestByKey.values))
            .filter { !attempts[$0].isCorrect }
            .map { MissedProblem(problem: attempts[$0].problem, lastWrongUtc: attempts[$0].answeredAtUtc) }
    }

    public func getDailyDays() throws -> [DailyDayRecord] {
        sessions.filter { $0.mode == .daily }
            .stableSorted { $0.localDate < $1.localDate }
            .map { session in
                let sessionAttempts = attempts.filter { $0.sessionId == session.id }
                return DailyDayRecord(
                    date: session.localDate, sessionId: session.id, status: session.status, answered: sessionAttempts.count,
                    correct: sessionAttempts.filter(\.isCorrect).count, total: items.filter { $0.sessionId == session.id }.count)
            }
    }

    public func getLevelAttempts(_ level: Int, beforeUtc: Date?, max: Int) throws -> [LevelSample] {
        let indices = attempts.indices.filter { index in
            let attempt = attempts[index]
            return attempt.problem.kind == .multiply && attempt.problem.level == level
                && (beforeUtc == nil || attempt.answeredAtUtc < beforeUtc!)
        }

        return newestFirst(indices).prefix(Swift.max(0, max)).map {
            LevelSample(isCorrect: attempts[$0].isCorrect, responseMs: attempts[$0].responseMs)
        }
    }

    public func getLevelProgress() throws -> [LevelProgressRecord] {
        progress.keys.sorted().map { progress[$0]! }
    }

    public func upsertLevelProgress(_ record: LevelProgressRecord) throws {
        progress[record.level] = record
    }

    public func progressSnapshot() throws -> ProgressSnapshot {
        ProgressSnapshot(
            levelProgress: try getLevelProgress(),
            sessions: sessions,
            items: items,
            attempts: attempts)
    }

    public func replaceProgress(with snapshot: ProgressSnapshot) throws {
        var levels: [Int: LevelProgressRecord] = [:]
        for record in snapshot.levelProgress {
            guard (1...LevelCatalog.levelCount).contains(record.level), levels[record.level] == nil else {
                throw InMemoryStoreError("Bad level progress.")
            }

            levels[record.level] = record
        }

        progress = levels
        sessions = snapshot.sessions
        items = snapshot.items
        attempts = snapshot.attempts
    }

    /// Indices ordered by answer time, then insertion, both descending.
    private func newestFirst(_ indices: some Sequence<Int>) -> [Int] {
        indices.sorted { isNewer($0, than: $1) }
    }

    private func isNewer(_ a: Int, than b: Int) -> Bool {
        let ta = attempts[a].answeredAtUtc
        let tb = attempts[b].answeredAtUtc
        return ta != tb ? ta > tb : a > b
    }
}
