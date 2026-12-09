import Foundation
import MathCore

/// Mentalmather's SQLite database: the C# schema, row formats, and transactions, so a database or an export
/// moves between the PC and the phone unchanged. Implements the training, progress, and settings stores.
///
/// Concurrency: the one connection is confined to a private serial queue, and every public method runs its whole
/// unit of work there with `queue.sync`. Methods never call each other through the queue, so they never deadlock.
final class MathSQLiteStore: ProgressStore, SettingsStore, @unchecked Sendable {
    static let fileName = "mentalmather.db"
    static let schemaVersion = 1
    static let settingsKey = "app.settings"

    let url: URL
    private let queue = DispatchQueue(label: "com.example.shlumapp.math.sqlite")
    private let connection: MathSQLiteConnection

    /// Opens (or creates) the database file at `url` and applies the schema.
    init(url: URL, now: Date = Date()) throws {
        self.url = url
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        connection = try MathSQLiteConnection(path: url.path)
        try queue.sync { try Self.migrate(connection, now: now) }
    }

    /// The app's database: `mentalmather.db` in the Math tool's storage folder.
    static func openDefault() throws -> MathSQLiteStore {
        try MathSQLiteStore(url: ShlumPaths.directory(for: .math).appendingPathComponent(fileName))
    }

    // MARK: Schema

    static let schemaV1 = """
        CREATE TABLE settings(
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL);

        CREATE TABLE level_progress(
            level INTEGER PRIMARY KEY CHECK(level BETWEEN 1 AND 20),
            unlocked_at_utc TEXT NOT NULL,
            mastered_at_utc TEXT NULL);

        CREATE TABLE sessions(
            id TEXT PRIMARY KEY,
            mode TEXT NOT NULL CHECK(mode IN ('daily','endless')),
            local_date TEXT NOT NULL,
            status TEXT NOT NULL CHECK(status IN ('active','completed','expired','ended')),
            started_at_utc TEXT NOT NULL,
            ended_at_utc TEXT NULL,
            config_json TEXT NULL,
            current_index INTEGER NOT NULL DEFAULT 0,
            active_ms INTEGER NOT NULL DEFAULT 0);

        CREATE UNIQUE INDEX ux_sessions_daily_date ON sessions(local_date) WHERE mode='daily';

        CREATE TABLE session_items(
            session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
            position INTEGER NOT NULL,
            slot TEXT NOT NULL,
            problem_json TEXT NOT NULL,
            PRIMARY KEY(session_id, position));

        CREATE TABLE attempts(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
            position INTEGER NOT NULL,
            mode TEXT NOT NULL,
            slot TEXT NOT NULL,
            kind TEXT NOT NULL,
            operands TEXT NOT NULL,
            problem_key TEXT NOT NULL,
            level INTEGER NULL,
            drill TEXT NULL,
            shortcuts INTEGER NOT NULL DEFAULT 0,
            expected INTEGER NOT NULL,
            given INTEGER NOT NULL,
            given_text TEXT NOT NULL,
            is_correct INTEGER NOT NULL,
            response_ms INTEGER NOT NULL,
            error_kind TEXT NULL,
            answered_at_utc TEXT NOT NULL,
            local_date TEXT NOT NULL,
            UNIQUE(session_id, position));

        CREATE INDEX ix_attempts_answered ON attempts(answered_at_utc);
        CREATE INDEX ix_attempts_level ON attempts(level, answered_at_utc);
        CREATE INDEX ix_attempts_key ON attempts(problem_key, answered_at_utc);
        CREATE INDEX ix_attempts_date ON attempts(local_date);
        """

    private static func migrate(_ db: MathSQLiteConnection, now: Date) throws {
        try db.execute("PRAGMA journal_mode=WAL;")
        let version = try db.scalar("PRAGMA user_version;").flatMap(\.intValue) ?? 0
        guard version < schemaVersion else { return }
        try db.transaction {
            try db.execute(schemaV1)
            try seedLevelOne(db, now: now)
            try db.execute("PRAGMA user_version=\(schemaVersion);")
        }
    }

    private static func seedLevelOne(_ db: MathSQLiteConnection, now: Date) throws {
        try db.run(
            "INSERT OR IGNORE INTO level_progress(level, unlocked_at_utc, mastered_at_utc) VALUES (1, $at, NULL)",
            ["$at": .text(DbText.utc(now))]
        )
    }

    /// The schema version stored in the file (`PRAGMA user_version`).
    func userVersion() throws -> Int {
        try queue.sync { try connection.scalar("PRAGMA user_version;").flatMap(\.intValue) ?? 0 }
    }

    /// The journal mode the connection runs in, such as "wal".
    func journalMode() throws -> String {
        try queue.sync {
            guard case .text(let mode)? = try connection.scalar("PRAGMA journal_mode;") else { return "" }
            return mode.lowercased()
        }
    }

    // MARK: Backups

    /// Copies the database to `backups/mentalmather-yyyyMMdd-HHmmss.db` next to it and returns the copy's URL.
    @discardableResult
    func createBackup(now: Date = Date()) throws -> URL {
        let folder = url.deletingLastPathComponent().appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: now)
        var target = folder.appendingPathComponent("mentalmather-\(stamp).db")
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("mentalmather-\(stamp)-\(n).db")
            n += 1
        }
        try queue.sync { try connection.run("VACUUM INTO $path", ["$path": .text(target.path)]) }
        return target
    }

    // MARK: SettingsStore

    func load() throws -> AppSettings {
        let json: String? = try queue.sync {
            guard case .text(let value)? = try connection.scalar(
                "SELECT value FROM settings WHERE key = $key", ["$key": .text(Self.settingsKey)]
            ) else { return nil }
            return value
        }
        guard let json else { return AppSettings() }
        // Unreadable JSON loads the defaults, as on the PC.
        return AppSettings.parse(json: json) ?? AppSettings()
    }

    func save(_ settings: AppSettings) throws {
        try queue.sync {
            try connection.run(
                "INSERT INTO settings(key, value) VALUES ($key, $value) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                ["$key": .text(Self.settingsKey), "$value": .text(settings.json())]
            )
        }
    }

    // MARK: TrainingStore

    private static let sessionColumns =
        "id, mode, local_date, status, started_at_utc, ended_at_utc, config_json, current_index, active_ms"

    private static let attemptColumns =
        "session_id, position, mode, slot, kind, operands, problem_key, level, drill, shortcuts, expected, given, "
        + "given_text, is_correct, response_ms, error_kind, answered_at_utc, local_date"

    func getDailySession(_ localDate: DateOnly) throws -> SessionRecord? {
        try querySessions("WHERE mode = 'daily' AND local_date = $date", ["$date": .text(DbText.date(localDate))]).first
    }

    func getSession(_ id: UUID) throws -> SessionRecord? {
        try querySessions("WHERE id = $id", ["$id": .text(DbText.id(id))]).first
    }

    func getActiveSessions() throws -> [SessionRecord] {
        try querySessions("WHERE status = 'active' ORDER BY started_at_utc")
    }

    func createSession(_ session: SessionRecord, items: [SessionItemRecord]) throws {
        try queue.sync {
            try connection.transaction {
                try Self.insertSession(connection, session)
                for item in items {
                    try Self.insertItem(connection, item)
                }
            }
        }
    }

    func appendItem(_ item: SessionItemRecord) throws {
        try queue.sync { try Self.insertItem(connection, item) }
    }

    func updateSession(_ id: UUID, currentIndex: Int, activeMs: Int, status: SessionStatus, endedAtUtc: Date?) throws {
        try queue.sync {
            try Self.updateSession(connection, id, currentIndex: currentIndex, activeMs: activeMs, status: status, endedAtUtc: endedAtUtc)
        }
    }

    func updateSessionConfig(_ id: UUID, configJson: String) throws {
        try queue.sync {
            try connection.run(
                "UPDATE sessions SET config_json = $config WHERE id = $id",
                ["$config": .text(configJson), "$id": .text(DbText.id(id))]
            )
        }
    }

    /// The attempt and the session's index, active time, and status go in one transaction, so a daily set is
    /// marked completed together with its last answer or not at all.
    func recordAttempt(_ attempt: AttemptRecord, nextIndex: Int, activeMs: Int, status: SessionStatus) throws {
        try queue.sync {
            try connection.transaction {
                try Self.insertAttempt(connection, attempt)
                try Self.updateSession(
                    connection,
                    attempt.sessionId,
                    currentIndex: nextIndex,
                    activeMs: activeMs,
                    status: status,
                    endedAtUtc: status == .completed ? attempt.answeredAtUtc : nil
                )
            }
        }
    }

    func getItems(_ sessionId: UUID) throws -> [SessionItemRecord] {
        try queue.sync {
            try connection.query(
                "SELECT session_id, position, slot, problem_json FROM session_items WHERE session_id = $id ORDER BY position",
                ["$id": .text(DbText.id(sessionId))],
                map: Self.mapItem
            )
        }
    }

    func getAttempts(_ sessionId: UUID) throws -> [AttemptRecord] {
        try queryAttempts("WHERE session_id = $id ORDER BY position", ["$id": .text(DbText.id(sessionId))])
    }

    func getRecentAttempts(_ max: Int) throws -> [AttemptRecord] {
        try queryAttempts("ORDER BY answered_at_utc DESC, id DESC LIMIT $max", ["$max": .int(max)])
    }

    func getAttemptsSince(_ from: DateOnly?) throws -> [AttemptRecord] {
        if let from {
            return try queryAttempts("WHERE local_date >= $from ORDER BY answered_at_utc, id", ["$from": .text(DbText.date(from))])
        }
        return try queryAttempts("ORDER BY answered_at_utc, id")
    }

    func getMissedProblems(_ since: DateOnly) throws -> [MissedProblem] {
        let latest = try queryAttempts(
            """
            WHERE local_date >= $since AND id IN (
                SELECT (SELECT a2.id FROM attempts a2
                        WHERE a2.problem_key = k.problem_key AND a2.local_date >= $since
                        ORDER BY a2.answered_at_utc DESC, a2.id DESC LIMIT 1)
                FROM (SELECT DISTINCT problem_key FROM attempts WHERE local_date >= $since) k)
            ORDER BY answered_at_utc DESC, id DESC
            """,
            ["$since": .text(DbText.date(since))]
        )
        return latest
            .filter { !$0.isCorrect }
            .map { MissedProblem(problem: $0.problem, lastWrongUtc: $0.answeredAtUtc) }
    }

    func getDailyDays() throws -> [DailyDayRecord] {
        try queue.sync {
            try connection.query(
                """
                SELECT s.id, s.local_date, s.status,
                       (SELECT COUNT(*) FROM attempts a WHERE a.session_id = s.id),
                       (SELECT COUNT(*) FROM attempts a WHERE a.session_id = s.id AND a.is_correct = 1),
                       (SELECT COUNT(*) FROM session_items i WHERE i.session_id = s.id)
                FROM sessions s
                WHERE s.mode = 'daily'
                ORDER BY s.local_date
                """
            ) { row in
                DailyDayRecord(
                    date: try DbText.parseDate(row.text(1)),
                    sessionId: try Self.parseID(row.text(0)),
                    status: try DbText.parseEnum(row.text(2), as: SessionStatus.self),
                    answered: row.int(3),
                    correct: row.int(4),
                    total: row.int(5)
                )
            }
        }
    }

    func getLevelAttempts(_ level: Int, beforeUtc: Date?, max: Int) throws -> [LevelSample] {
        try queue.sync {
            try connection.query(
                """
                SELECT is_correct, response_ms FROM attempts
                WHERE level = $level AND kind = 'multiply' AND ($before IS NULL OR answered_at_utc < $before)
                ORDER BY answered_at_utc DESC, id DESC
                LIMIT $max
                """,
                [
                    "$level": .int(level),
                    "$before": .optionalText(beforeUtc.map(DbText.utc)),
                    "$max": .int(max),
                ]
            ) { row in
                LevelSample(isCorrect: row.bool(0), responseMs: row.int(1))
            }
        }
    }

    func getLevelProgress() throws -> [LevelProgressRecord] {
        try queue.sync {
            try connection.query(
                "SELECT level, unlocked_at_utc, mastered_at_utc FROM level_progress ORDER BY level",
                map: Self.mapLevelProgress
            )
        }
    }

    func upsertLevelProgress(_ record: LevelProgressRecord) throws {
        try queue.sync { try Self.upsertLevelProgress(connection, record) }
    }

    // MARK: ProgressStore

    func progressSnapshot() throws -> ProgressSnapshot {
        try queue.sync {
            try connection.transaction {
                ProgressSnapshot(
                    levelProgress: try connection.query(
                        "SELECT level, unlocked_at_utc, mastered_at_utc FROM level_progress ORDER BY level",
                        map: Self.mapLevelProgress
                    ),
                    sessions: try connection.query(
                        "SELECT \(Self.sessionColumns) FROM sessions ORDER BY started_at_utc",
                        map: Self.mapSession
                    ),
                    items: try connection.query(
                        "SELECT session_id, position, slot, problem_json FROM session_items ORDER BY session_id, position",
                        map: Self.mapItem
                    ),
                    attempts: try connection.query(
                        "SELECT \(Self.attemptColumns) FROM attempts ORDER BY id",
                        map: Self.mapAttempt
                    )
                )
            }
        }
    }

    /// Deletes all progress and inserts the snapshot's rows, in one transaction. Settings stay.
    func replaceProgress(with snapshot: ProgressSnapshot) throws {
        try queue.sync {
            try connection.transaction {
                try connection.execute(
                    "DELETE FROM attempts; DELETE FROM session_items; DELETE FROM sessions; DELETE FROM level_progress;"
                )
                for record in snapshot.levelProgress {
                    try Self.upsertLevelProgress(connection, record)
                }
                for session in snapshot.sessions {
                    try Self.insertSession(connection, session)
                }
                for item in snapshot.items {
                    try Self.insertItem(connection, item)
                }
                for attempt in snapshot.attempts {
                    try Self.insertAttempt(connection, attempt)
                }
            }
        }
    }

    // MARK: Rows

    private func querySessions(_ tail: String, _ parameters: [String: MathSQLValue] = [:]) throws -> [SessionRecord] {
        try queue.sync {
            try connection.query("SELECT \(Self.sessionColumns) FROM sessions \(tail)", parameters, map: Self.mapSession)
        }
    }

    private func queryAttempts(_ tail: String, _ parameters: [String: MathSQLValue] = [:]) throws -> [AttemptRecord] {
        try queue.sync {
            try connection.query("SELECT \(Self.attemptColumns) FROM attempts \(tail)", parameters, map: Self.mapAttempt)
        }
    }

    private static func insertSession(_ db: MathSQLiteConnection, _ s: SessionRecord) throws {
        try db.run(
            "INSERT INTO sessions(\(sessionColumns)) VALUES ($id, $mode, $date, $status, $started, $ended, $config, $index, $active)",
            [
                "$id": .text(DbText.id(s.id)),
                "$mode": .text(DbText.enumText(s.mode)),
                "$date": .text(DbText.date(s.localDate)),
                "$status": .text(DbText.enumText(s.status)),
                "$started": .text(DbText.utc(s.startedAtUtc)),
                "$ended": .optionalText(s.endedAtUtc.map(DbText.utc)),
                "$config": .optionalText(s.configJson),
                "$index": .int(s.currentIndex),
                "$active": .int(s.activeMs),
            ]
        )
    }

    private static func insertItem(_ db: MathSQLiteConnection, _ item: SessionItemRecord) throws {
        try db.run(
            "INSERT INTO session_items(session_id, position, slot, problem_json) VALUES ($id, $position, $slot, $problem)",
            [
                "$id": .text(DbText.id(item.sessionId)),
                "$position": .int(item.position),
                "$slot": .text(DbText.enumText(item.slot)),
                "$problem": .text(DbText.problemJSON(item.problem)),
            ]
        )
    }

    private static func insertAttempt(_ db: MathSQLiteConnection, _ a: AttemptRecord) throws {
        let p = a.problem
        try db.run(
            """
            INSERT INTO attempts(\(attemptColumns)) VALUES (
                $session, $position, $mode, $slot, $kind, $operands, $key, $level, $drill, $shortcuts, $expected, $given,
                $givenText, $correct, $ms, $error, $at, $date)
            """,
            [
                "$session": .text(DbText.id(a.sessionId)),
                "$position": .int(a.position),
                "$mode": .text(DbText.enumText(a.mode)),
                "$slot": .text(DbText.enumText(a.slot)),
                "$kind": .text(DbText.enumText(p.kind)),
                "$operands": .text(DbText.operands(p.operands)),
                "$key": .text(p.key),
                "$level": .optionalInt(p.level),
                "$drill": .optionalText(p.drill.map { DbText.enumText($0) }),
                "$shortcuts": .int(p.shortcuts.rawValue),
                "$expected": .int(a.expected),
                "$given": .int(a.given),
                "$givenText": .text(a.givenText),
                "$correct": .int(a.isCorrect ? 1 : 0),
                "$ms": .int(a.responseMs),
                "$error": .optionalText(a.errorKind.map { DbText.enumText($0) }),
                "$at": .text(DbText.utc(a.answeredAtUtc)),
                "$date": .text(DbText.date(a.localDate)),
            ]
        )
    }

    private static func updateSession(
        _ db: MathSQLiteConnection,
        _ id: UUID,
        currentIndex: Int,
        activeMs: Int,
        status: SessionStatus,
        endedAtUtc: Date?
    ) throws {
        try db.run(
            """
            UPDATE sessions
            SET current_index = $index, active_ms = $active, status = $status, ended_at_utc = COALESCE($ended, ended_at_utc)
            WHERE id = $id
            """,
            [
                "$id": .text(DbText.id(id)),
                "$index": .int(currentIndex),
                "$active": .int(activeMs),
                "$status": .text(DbText.enumText(status)),
                "$ended": .optionalText(endedAtUtc.map(DbText.utc)),
            ]
        )
    }

    private static func upsertLevelProgress(_ db: MathSQLiteConnection, _ record: LevelProgressRecord) throws {
        try db.run(
            """
            INSERT INTO level_progress(level, unlocked_at_utc, mastered_at_utc) VALUES ($level, $unlocked, $mastered)
            ON CONFLICT(level) DO UPDATE SET unlocked_at_utc = excluded.unlocked_at_utc, mastered_at_utc = excluded.mastered_at_utc
            """,
            [
                "$level": .int(record.level),
                "$unlocked": .text(DbText.utc(record.unlockedAtUtc)),
                "$mastered": .optionalText(record.masteredAtUtc.map(DbText.utc)),
            ]
        )
    }

    private static func parseID(_ text: String) throws -> UUID {
        guard let id = DbText.parseId(text) else {
            throw MathSQLiteError(code: 0, message: "'\(text)' is not a session id.")
        }
        return id
    }

    private static func mapSession(_ r: MathSQLiteRow) throws -> SessionRecord {
        SessionRecord(
            id: try parseID(r.text(0)),
            mode: try DbText.parseEnum(r.text(1), as: SessionMode.self),
            localDate: try DbText.parseDate(r.text(2)),
            status: try DbText.parseEnum(r.text(3), as: SessionStatus.self),
            startedAtUtc: try DbText.parseUTC(r.text(4)),
            endedAtUtc: try r.optionalText(5).map(DbText.parseUTC),
            configJson: try r.optionalText(6),
            currentIndex: r.int(7),
            activeMs: r.int(8)
        )
    }

    private static func mapItem(_ r: MathSQLiteRow) throws -> SessionItemRecord {
        SessionItemRecord(
            sessionId: try parseID(r.text(0)),
            position: r.int(1),
            slot: try DbText.parseEnum(r.text(2), as: SessionSlot.self),
            problem: try DbText.parseProblemJSON(r.text(3))
        )
    }

    private static func mapAttempt(_ r: MathSQLiteRow) throws -> AttemptRecord {
        let problem = try DbText.toProblem(
            kind: r.text(4),
            operands: DbText.parseOperands(r.text(5)),
            level: r.optionalInt(7),
            drill: r.optionalText(8),
            shortcuts: r.int(9)
        )
        return AttemptRecord(
            sessionId: try parseID(r.text(0)),
            position: r.int(1),
            mode: try DbText.parseEnum(r.text(2), as: SessionMode.self),
            slot: try DbText.parseEnum(r.text(3), as: SessionSlot.self),
            problem: problem,
            expected: r.int(10),
            given: r.int(11),
            givenText: try r.text(12),
            isCorrect: r.bool(13),
            responseMs: r.int(14),
            errorKind: try r.optionalText(15).map { try DbText.parseEnum($0, as: ErrorKind.self) },
            answeredAtUtc: try DbText.parseUTC(r.text(16)),
            localDate: try DbText.parseDate(r.text(17))
        )
    }

    private static func mapLevelProgress(_ r: MathSQLiteRow) throws -> LevelProgressRecord {
        LevelProgressRecord(
            level: r.int(0),
            unlockedAtUtc: try DbText.parseUTC(r.text(1)),
            masteredAtUtc: try r.optionalText(2).map(DbText.parseUTC)
        )
    }
}

private extension MathSQLValue {
    var intValue: Int? {
        if case .integer(let value) = self { return Int(value) }
        return nil
    }
}
