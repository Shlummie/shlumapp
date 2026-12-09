import Foundation

public enum SessionMode: String, MathCoreEnum {
    case daily
    case endless
}

public enum SessionStatus: String, MathCoreEnum {
    case active
    case completed
    case expired
    case ended
}

public enum SessionSlot: String, MathCoreEnum {
    case warmup
    case core
    case challenge
    case review
    case endless
}

public enum SessionPhase: String, MathCoreEnum {
    case awaitingAnswer
    case feedback
    case completed
}

/// Endless settings. A drill overrides the level choice; the level still sets the drill's stage.
public struct EndlessConfig: Hashable, Codable, Sendable {
    public var adaptive: Bool
    public var startLevel: Int
    public var drill: DrillKind?
    public var shortcutFilter: ShortcutKind

    public init(adaptive: Bool, startLevel: Int, drill: DrillKind?, shortcutFilter: ShortcutKind) {
        self.adaptive = adaptive
        self.startLevel = startLevel
        self.drill = drill
        self.shortcutFilter = shortcutFilter
    }

    public static func adaptiveAt(_ level: Int) -> EndlessConfig {
        EndlessConfig(adaptive: true, startLevel: level, drill: nil, shortcutFilter: .none)
    }

    public static func fixed(_ level: Int) -> EndlessConfig {
        EndlessConfig(adaptive: false, startLevel: level, drill: nil, shortcutFilter: .none)
    }
}

public struct SessionItem: Hashable, Sendable {
    public var position: Int
    public var slot: SessionSlot
    public var problem: Problem

    public init(position: Int, slot: SessionSlot, problem: Problem) {
        self.position = position
        self.slot = slot
        self.problem = problem
    }
}

public struct LevelUpInfo: Hashable, Sendable {
    public var newLevel: Int

    public init(newLevel: Int) {
        self.newLevel = newLevel
    }
}

public struct AttemptResult: Hashable, Sendable {
    public var isCorrect: Bool
    public var expected: Int
    public var given: Int
    public var error: ErrorKind?
    public var responseMs: Int
    public var levelUp: LevelUpInfo?
    public var sessionCompleted: Bool
}

/// The result of a submit (C# `SubmitIgnored` / `SubmitInvalid` / `SubmitRecorded`).
public enum SubmitOutcome: Hashable, Sendable {
    /// The session was not waiting for an answer.
    case ignored
    /// The text is not a whole number. Nothing was recorded.
    case invalid(AnswerParseError)
    case recorded(AttemptResult)

    public var result: AttemptResult? {
        if case let .recorded(result) = self {
            return result
        }

        return nil
    }
}

/// In-memory state of one practice session. It does no IO; `TrainingService` persists every change.
public final class PracticeSession {
    public let id: UUID
    public let mode: SessionMode
    public let localDate: DateOnly

    public private(set) var items: [SessionItem]

    /// Correctness per position; nil for questions not answered yet.
    public private(set) var results: [Bool?]

    public private(set) var currentIndex = 0
    public private(set) var phase = SessionPhase.awaitingAnswer

    /// True once the last daily question is answered, or once an endless session ends.
    public private(set) var isFinished = false
    public private(set) var status = SessionStatus.active
    public private(set) var lastResult: AttemptResult?
    public private(set) var activeMs = 0

    /// The progression level when a daily set was built.
    public let startProgressionLevel: Int

    public internal(set) var config: EndlessConfig
    public internal(set) var adaptive: AdaptiveDifficulty?

    public private(set) var solved = 0
    public private(set) var correct = 0
    public private(set) var currentStreak = 0
    public private(set) var bestStreak = 0
    public private(set) var responseTimes: [Int] = []

    init(id: UUID, mode: SessionMode, localDate: DateOnly, items: [SessionItem], startProgressionLevel: Int, config: EndlessConfig) {
        self.id = id
        self.mode = mode
        self.localDate = localDate
        self.items = items.stableSorted { $0.position < $1.position }
        results = Array(repeating: nil, count: self.items.count)
        self.startProgressionLevel = startProgressionLevel
        self.config = config
        adaptive = mode == .endless && config.adaptive ? AdaptiveDifficulty(startLevel: config.startLevel) : nil
    }

    public var current: SessionItem? { currentIndex < items.count ? items[currentIndex] : nil }

    public var workingLevel: Int { adaptive?.workingLevel ?? config.startLevel }

    public var total: Int { items.count }

    /// The persisted `current_index`: the number of questions answered so far.
    public var answeredIndex: Int { phase == .awaitingAnswer ? currentIndex : currentIndex + 1 }

    var canSubmit: Bool { phase == .awaitingAnswer && !isFinished && current != nil }

    /// True when the session waits for an answer and `raw` is that answer.
    public func isCorrectAnswer(_ raw: String?, culture: NumberCulture) -> Bool {
        guard canSubmit, let current else {
            return false
        }

        let parsed = AnswerParser.parse(raw, culture: culture)
        return parsed.isValid && parsed.value == current.problem.answer
    }

    /// Time spent on a question that was left unanswered.
    public func addActiveTime(_ ms: Int) {
        if ms > 0 {
            activeMs += ms
        }
    }

    func applyResult(_ result: AttemptResult) {
        if !canSubmit {
            return
        }

        results[currentIndex] = result.isCorrect
        count(result.isCorrect, result.responseMs)
        activeMs += result.responseMs
        lastResult = result
        phase = .feedback
        if result.sessionCompleted {
            isFinished = true
            status = .completed
        }
    }

    /// Moves on from feedback. Returns false when the session was not showing feedback.
    @discardableResult
    func advance() -> Bool {
        if phase != .feedback {
            return false
        }

        if isFinished {
            phase = .completed
            return true
        }

        if currentIndex + 1 >= items.count {
            return false
        }

        currentIndex += 1
        phase = .awaitingAnswer
        return true
    }

    func appendItem(_ item: SessionItem) {
        items.append(item)
        results.append(nil)
    }

    func markEnded() {
        isFinished = true
        phase = .completed
        if mode == .endless {
            status = .ended
        }
    }

    /// Rebuilds counters from stored attempts when a session is resumed.
    func restore(_ attempts: [AttemptRecord], currentIndex: Int, activeMs: Int, status: SessionStatus) {
        for attempt in attempts.stableSorted(by: { $0.position < $1.position }) {
            if attempt.position >= 0 && attempt.position < results.count {
                results[attempt.position] = attempt.isCorrect
            }

            count(attempt.isCorrect, attempt.responseMs)
        }

        self.activeMs = activeMs
        self.status = status
        if status != .active || currentIndex >= items.count {
            isFinished = true
            phase = .completed
            self.currentIndex = max(0, items.count - 1)
            return
        }

        self.currentIndex = max(0, currentIndex)
        phase = .awaitingAnswer
    }

    private func count(_ isCorrect: Bool, _ responseMs: Int) {
        solved += 1
        responseTimes.append(responseMs)
        if isCorrect {
            correct += 1
            currentStreak += 1
            bestStreak = max(bestStreak, currentStreak)
        } else {
            currentStreak = 0
        }
    }
}

/// Reads and writes the `config_json` column of a session, in the Windows app's exact JSON.
public enum SessionConfigJson {
    public static func daily(_ progressionLevel: Int) -> String {
        JSONWriter.compact(.object([("progressionLevel", .int(progressionLevel))]))
    }

    public static func endless(_ config: EndlessConfig) -> String {
        JSONWriter.compact(config.jsonValue)
    }

    /// The level a daily set was built for, or nil when the JSON is missing or invalid.
    public static func readProgressionLevel(_ json: String?) -> Int? {
        guard let value = tryParse(json), !value.isNull,
              let level = try? value.integer("progressionLevel", range: int32Range),
              (1...LevelCatalog.levelCount).contains(level)
        else {
            return nil
        }

        return level
    }

    public static func readEndless(_ json: String?) -> EndlessConfig? {
        guard let value = tryParse(json), !value.isNull else {
            return nil
        }

        return try? EndlessConfig(json: value)
    }

    private static func tryParse(_ json: String?) -> JSONValue? {
        guard let json, !json.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        return try? JSONParser.parse(json)
    }
}

extension EndlessConfig {
    var jsonValue: JSONValue {
        .object([
            ("adaptive", .bool(adaptive)),
            ("startLevel", .int(startLevel)),
            ("drill", drill.map { .string($0.rawValue) } ?? .null),
            ("shortcutFilter", shortcutFilter.jsonValue),
        ])
    }

    /// Reads System.Text.Json output; missing members take their default values like a C# positional record.
    /// `lenientDrill` maps an undefined drill number to nil, as `AppSettings.Normalized` does.
    init(json: JSONValue, lenientDrill: Bool = false) throws {
        _ = try json.objectMembers()
        let drill: DrillKind?
        switch try json.member("drill") {
        case nil, .null?:
            drill = nil
        case let .number(text)? where lenientDrill:
            guard let number = JSONValue.number(text).integerValue(range: int32Range) else {
                throw JSONError("Bad drill.")
            }

            drill = DrillKind(ordinal: number)
        case let value?:
            drill = try enumValue(value, DrillKind.self)
        }

        self.init(
            adaptive: try json.bool("adaptive"),
            startLevel: try json.integer("startLevel", range: int32Range),
            drill: drill,
            shortcutFilter: try ShortcutKind(json: json.member("shortcutFilter")))
    }
}

extension ShortcutKind {
    var jsonValue: JSONValue {
        description.first?.isNumber == true ? .number(description) : .string(description)
    }

    /// Reads flags as text ("none", "eleven, squareFive") or a number. Missing means none.
    init(json: JSONValue?) throws {
        switch json {
        case nil:
            self = .none
        case let .string(text)?:
            guard let value = ShortcutKind(text: text) else {
                throw JSONError("Unknown shortcut flags.")
            }

            self = value
        case let value?:
            guard let number = value.integerValue(range: int32Range), case .number = value else {
                throw JSONError("Bad shortcut flags.")
            }

            self = ShortcutKind(rawValue: number)
        }
    }
}

/// Reads a System.Text.Json string-enum value: a case-insensitive name, or an integer that names a case.
/// An integer outside the enum is an error here (the C# app would carry it until normalization dropped it).
func enumValue<E: MathCoreEnum>(_ value: JSONValue, _ type: E.Type) throws -> E {
    switch value {
    case let .string(text):
        let lowered = text.lowercased()
        guard let match = E.allCases.first(where: { $0.rawValue.lowercased() == lowered }) else {
            throw JSONError("Unknown \(E.self) '\(text)'.")
        }

        return match
    case .number:
        guard let number = value.integerValue(range: int32Range), let match = E(ordinal: number) else {
            throw JSONError("Unknown \(E.self) number.")
        }

        return match
    default:
        throw JSONError("Bad \(E.self).")
    }
}
