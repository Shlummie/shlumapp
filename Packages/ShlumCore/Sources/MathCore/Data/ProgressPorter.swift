import Foundation

public struct ImportResult: Hashable, Sendable {
    public static let invalidMessage = "This file isn't a valid Mentalmather export."

    public var isValid: Bool
    public var error: String?
    public var sessions: Int
    public var attempts: Int

    public init(isValid: Bool, error: String?, sessions: Int, attempts: Int) {
        self.isValid = isValid
        self.error = error
        self.sessions = sessions
        self.attempts = attempts
    }

    public static func invalid(_ message: String) -> ImportResult { ImportResult(isValid: false, error: message, sessions: 0, attempts: 0) }

    public static func ok(sessions: Int, attempts: Int) -> ImportResult { ImportResult(isValid: true, error: nil, sessions: sessions, attempts: attempts) }
}

/// Exports and imports all progress as one JSON file, in the Windows app's format, so either app can read the other's file.
/// Import replaces everything. Back up the database file before `import` and `resetProgress` (the C# porter's `CreateBackup`).
public enum ProgressPorter {
    public static let format = "mentalmather-progress"
    public static let version = 1

    /// The export file: indented UTF-8 JSON. The settings are written without the window placement.
    public static func export(store: ProgressStore, settings: SettingsStore, now: Date, appVersion: String) throws -> Data {
        var exported = try settings.load()
        exported.window = nil
        let snapshot = try store.progressSnapshot()

        let levelRows = snapshot.levelProgress.stableSorted { $0.level < $1.level }.map { row -> JSONValue in
            .object([
                ("level", .int(row.level)),
                ("unlockedAtUtc", .string(DbText.utc(row.unlockedAtUtc))),
                ("masteredAtUtc", .optional(row.masteredAtUtc.map(DbText.utc))),
            ])
        }

        let sessionRows = snapshot.sessions
            .map { (session: $0, started: DbText.utc($0.startedAtUtc)) }
            .stableSorted { $0.started < $1.started }
            .map { entry -> JSONValue in
                let s = entry.session
                return .object([
                    ("id", .string(DbText.id(s.id))),
                    ("mode", .string(s.mode.rawValue)),
                    ("localDate", .string(DbText.date(s.localDate))),
                    ("status", .string(s.status.rawValue)),
                    ("startedAtUtc", .string(entry.started)),
                    ("endedAtUtc", .optional(s.endedAtUtc.map(DbText.utc))),
                    ("configJson", .optional(s.configJson)),
                    ("currentIndex", .int(s.currentIndex)),
                    ("activeMs", .int(s.activeMs)),
                ])
            }

        let itemRows = snapshot.items
            .map { (item: $0, sessionId: DbText.id($0.sessionId)) }
            .stableSorted { $0.sessionId != $1.sessionId ? $0.sessionId < $1.sessionId : $0.item.position < $1.item.position }
            .map { entry -> JSONValue in
                .object([
                    ("sessionId", .string(entry.sessionId)),
                    ("position", .int(entry.item.position)),
                    ("slot", .string(entry.item.slot.rawValue)),
                    ("problemJson", .string(DbText.problemJSON(entry.item.problem))),
                ])
            }

        let attemptRows = snapshot.attempts.map { a -> JSONValue in
            .object([
                ("sessionId", .string(DbText.id(a.sessionId))),
                ("position", .int(a.position)),
                ("mode", .string(a.mode.rawValue)),
                ("slot", .string(a.slot.rawValue)),
                ("kind", .string(a.problem.kind.rawValue)),
                ("operands", .string(DbText.operands(a.problem.operands))),
                ("problemKey", .string(a.problem.key)),
                ("level", .optional(a.problem.level)),
                ("drill", .optional(a.problem.drill?.rawValue)),
                ("shortcuts", .int(a.problem.shortcuts.rawValue)),
                ("expected", .int(a.expected)),
                ("given", .int(a.given)),
                ("givenText", .string(a.givenText)),
                ("isCorrect", .bool(a.isCorrect)),
                ("responseMs", .int(a.responseMs)),
                ("errorKind", .optional(a.errorKind?.rawValue)),
                ("answeredAtUtc", .string(DbText.utc(a.answeredAtUtc))),
                ("localDate", .string(DbText.date(a.localDate))),
            ])
        }

        let file = JSONValue.object([
            ("format", .string(format)),
            ("version", .int(version)),
            ("exportedAtUtc", .string(DbText.utc(now))),
            ("appVersion", .string(appVersion)),
            ("settings", exported.jsonValue),
            ("levelProgress", .array(levelRows)),
            ("sessions", .array(sessionRows)),
            ("sessionItems", .array(itemRows)),
            ("attempts", .array(attemptRows)),
        ])

        return Data(JSONWriter.indented(file).utf8)
    }

    /// Replaces all progress and the settings (except the window placement) with the file's content.
    /// A file that fails validation changes nothing and gives an invalid result. Store errors are thrown.
    public static func `import`(_ data: Data, store: ProgressStore, settings: SettingsStore, now: Date) throws -> ImportResult {
        let file: ImportFile
        do {
            file = try read(data)
        } catch is JSONError {
            return .invalid(ImportResult.invalidMessage)
        } catch is DbFormatError {
            return .invalid(ImportResult.invalidMessage)
        }

        var snapshot = file.snapshot
        if !snapshot.levelProgress.contains(where: { $0.level == 1 }) {
            snapshot.levelProgress.append(LevelProgressRecord(level: 1, unlockedAtUtc: now, masteredAtUtc: nil))
        }

        let currentWindow = (try? settings.load())?.window
        try store.replaceProgress(with: snapshot)
        var imported = (file.settings ?? AppSettings()).normalized()
        imported.window = currentWindow
        try settings.save(imported)
        return .ok(sessions: snapshot.sessions.count, attempts: snapshot.attempts.count)
    }

    /// Deletes all sessions, attempts, and level progress, then unlocks level 1. Settings stay.
    public static func resetProgress(store: ProgressStore, now: Date) throws {
        try store.replaceProgress(with: ProgressSnapshot(
            levelProgress: [LevelProgressRecord(level: 1, unlockedAtUtc: now, masteredAtUtc: nil)],
            sessions: [],
            items: [],
            attempts: []))
    }

    private struct ImportFile {
        var settings: AppSettings?
        var snapshot: ProgressSnapshot
    }

    /// Checks every row the way the C# porter's `Canonical` does and builds typed rows.
    /// Throws for data the app could not have written.
    private static func read(_ data: Data) throws -> ImportFile {
        let root = try JSONParser.parse(data)
        if root.isNull {
            throw DbFormatError("Empty file.")
        }

        let fileFormat = try root.string("format")
        let fileVersion = try root.integer("version", range: int32Range)
        guard fileFormat == format, (1...version).contains(fileVersion) else {
            throw DbFormatError("Unknown format or version.")
        }

        _ = try root.string("exportedAtUtc")
        _ = try root.string("appVersion")

        var settings: AppSettings?
        switch try root.member("settings") {
        case nil, .null?:
            settings = nil
        case let value?:
            settings = try AppSettings(json: value)
        }

        guard let levelRows = try root.array("levelProgress"), let sessionRows = try root.array("sessions"),
              let itemRows = try root.array("sessionItems"), let attemptRows = try root.array("attempts")
        else {
            throw DbFormatError("Missing sections.")
        }

        var levels = Set<Int>()
        var levelProgress: [LevelProgressRecord] = []
        for row in levelRows {
            let l = try notNull(row)
            let level = try l.integer("level", range: int32Range)
            guard (1...LevelCatalog.levelCount).contains(level), levels.insert(level).inserted else {
                throw DbFormatError("Bad level.")
            }

            levelProgress.append(LevelProgressRecord(
                level: level,
                unlockedAtUtc: try DbText.parseUTC(text(l.string("unlockedAtUtc"))),
                masteredAtUtc: try l.string("masteredAtUtc").map(DbText.parseUTC)))
        }

        var sessionModes: [UUID: SessionMode] = [:]
        var dailyDates = Set<DateOnly>()
        var sessions: [SessionRecord] = []
        for row in sessionRows {
            let s = try notNull(row)
            guard let id = try s.string("id").flatMap(DbText.parseId) else {
                throw DbFormatError("Bad session id.")
            }

            let mode = try DbText.parseEnum(text(s.string("mode")), as: SessionMode.self)
            let localDate = try DbText.parseDate(text(s.string("localDate")))
            guard sessionModes[id] == nil, mode != .daily || dailyDates.insert(localDate).inserted else {
                throw DbFormatError("Duplicate session.")
            }

            sessionModes[id] = mode
            let currentIndex = try s.integer("currentIndex", range: int32Range)
            let activeMs = try s.integer("activeMs", range: int64Range)
            guard currentIndex >= 0, activeMs >= 0 else {
                throw DbFormatError("Negative session values.")
            }

            sessions.append(SessionRecord(
                id: id,
                mode: mode,
                localDate: localDate,
                status: try DbText.parseEnum(text(s.string("status")), as: SessionStatus.self),
                startedAtUtc: try DbText.parseUTC(text(s.string("startedAtUtc"))),
                endedAtUtc: try s.string("endedAtUtc").map(DbText.parseUTC),
                configJson: try config(mode, s.string("configJson")),
                currentIndex: currentIndex,
                activeMs: activeMs))
        }

        var itemCounts: [UUID: Int] = [:]
        var itemKeys = Set<String>()
        var items: [SessionItemRecord] = []
        for row in itemRows {
            let i = try notNull(row)
            let sessionId = try sessionIdOf(i.string("sessionId"), sessionModes)
            let position = try i.integer("position", range: int32Range)
            guard position >= 0, itemKeys.insert("\(sessionId)#\(position)").inserted else {
                throw DbFormatError("Bad item position.")
            }

            itemCounts[sessionId, default: 0] += 1
            items.append(SessionItemRecord(
                sessionId: sessionId,
                position: position,
                slot: try DbText.parseEnum(text(i.string("slot")), as: SessionSlot.self),
                problem: try DbText.parseProblemJSON(text(i.string("problemJson")))))
        }

        if sessions.contains(where: { $0.currentIndex > itemCounts[$0.id, default: 0] }) {
            throw DbFormatError("Session index past its last item.")
        }

        var attemptKeys = Set<String>()
        var attempts: [AttemptRecord] = []
        for row in attemptRows {
            let a = try notNull(row)
            let sessionId = try sessionIdOf(a.string("sessionId"), sessionModes)
            let mode = try DbText.parseEnum(text(a.string("mode")), as: SessionMode.self)
            let position = try a.integer("position", range: int32Range)
            guard mode == sessionModes[sessionId], position >= 0, attemptKeys.insert("\(sessionId)#\(position)").inserted else {
                throw DbFormatError("Attempt does not match its session.")
            }

            let problem = try DbText.toProblem(
                kind: text(a.string("kind")),
                operands: DbText.parseOperands(text(a.string("operands"))),
                level: a.optionalInteger("level", range: int32Range),
                drill: a.string("drill"),
                shortcuts: a.integer("shortcuts", range: int32Range))
            let expected = try a.integer("expected", range: int64Range)
            let given = try a.integer("given", range: int64Range)
            let isCorrect = try a.bool("isCorrect")
            let problemKey = try a.string("problemKey")
            guard problem.answer == expected, problem.key == problemKey, (given == expected) == isCorrect else {
                throw DbFormatError("Attempt does not match its problem.")
            }

            let responseMs = try a.integer("responseMs", range: int64Range)
            let givenText = try a.string("givenText")
            let errorText = try a.string("errorKind")
            guard responseMs >= 0, given >= 0, let givenText, isCorrect == (errorText == nil) else {
                throw DbFormatError("Bad answer values.")
            }

            attempts.append(AttemptRecord(
                sessionId: sessionId,
                position: position,
                mode: mode,
                slot: try DbText.parseEnum(text(a.string("slot")), as: SessionSlot.self),
                problem: problem,
                expected: expected,
                given: given,
                givenText: givenText,
                isCorrect: isCorrect,
                responseMs: responseMs,
                errorKind: try errorText.map { try DbText.parseEnum($0, as: ErrorKind.self) },
                answeredAtUtc: try DbText.parseUTC(text(a.string("answeredAtUtc"))),
                localDate: try DbText.parseDate(text(a.string("localDate")))))
        }

        return ImportFile(
            settings: settings,
            snapshot: ProgressSnapshot(levelProgress: levelProgress, sessions: sessions, items: items, attempts: attempts))
    }

    /// A daily set needs the level it was built for; an endless session needs valid settings.
    private static func config(_ mode: SessionMode, _ json: String?) throws -> String {
        if mode == .daily {
            guard let level = SessionConfigJson.readProgressionLevel(json) else {
                throw DbFormatError("Bad daily config.")
            }

            return SessionConfigJson.daily(level)
        }

        guard var config = SessionConfigJson.readEndless(json), (1...LevelCatalog.levelCount).contains(config.startLevel) else {
            throw DbFormatError("Bad endless config.")
        }

        config.shortcutFilter = config.shortcutFilter.intersection(ShortcutKinds.all)
        return SessionConfigJson.endless(config)
    }

    private static func sessionIdOf(_ text: String?, _ sessions: [UUID: SessionMode]) throws -> UUID {
        guard let id = text.flatMap(DbText.parseId), sessions[id] != nil else {
            throw DbFormatError("Row without session.")
        }

        return id
    }

    private static func notNull(_ row: JSONValue) throws -> JSONValue {
        if row.isNull {
            throw DbFormatError("Empty row.")
        }

        _ = try row.objectMembers()
        return row
    }

    private static func text(_ value: String?) throws -> String {
        guard let value else {
            throw DbFormatError("Missing value.")
        }

        return value
    }
}
