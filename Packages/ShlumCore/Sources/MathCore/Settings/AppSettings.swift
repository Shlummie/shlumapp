import Foundation

public enum AppTheme: String, MathCoreEnum {
    case system
    case light
    case dark
}

public enum AppAccent: String, MathCoreEnum {
    case indigo
    case blue
    case teal
    case violet
    case graphite
}

public enum MotionPreference: String, MathCoreEnum {
    case system
    case reduced
    case full
}

public struct WindowPlacement: Hashable, Codable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public var isMaximized: Bool

    public init(x: Int, y: Int, width: Int, height: Int, isMaximized: Bool) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.isMaximized = isMaximized
    }
}

public struct AppSettings: Hashable, Sendable {
    public static let dailyQuestionCounts = [10, 20, 30, 40]

    public var theme = AppTheme.system
    public var accent = AppAccent.indigo
    public var motion = MotionPreference.system
    public var dailyQuestionCount = 20

    /// A correct answer goes in as soon as it is typed, and the next question follows. A wrong answer still needs Enter.
    public var autoSubmitCorrect = true

    /// Shows a number pad during practice.
    public var showNumberPad = true
    public var autoShowSolution = false
    public var showResponseTime = false
    public var soundEnabled = false
    public var reminderEnabled = false
    public var reminderTime = TimeOnly(hour: 19, minute: 0)

    /// Action name → chord text such as "Ctrl+D". Missing actions use their defaults.
    public var shortcuts: [String: String] = [:]

    /// The Windows app's window position. Kept so settings round-trip; unused on iPhone.
    public var window: WindowPlacement?

    /// Nil means adaptive practice at the current progression level.
    public var lastEndlessConfig: EndlessConfig?

    public init() {}

    /// Returns a copy with out-of-range values replaced by defaults.
    public func normalized() -> AppSettings {
        var copy = self
        if !Self.dailyQuestionCounts.contains(dailyQuestionCount) {
            copy.dailyQuestionCount = 20
        }

        if var last = lastEndlessConfig {
            last.startLevel = LevelCatalog.clamp(last.startLevel)
            last.shortcutFilter = last.shortcutFilter.intersection(ShortcutKinds.all)
            copy.lastEndlessConfig = last
        }

        return copy
    }

    /// The JSON the Windows app stores and exports (System.Text.Json web defaults, camelCase enums).
    public func json() -> String { JSONWriter.compact(jsonValue) }

    /// Reads settings JSON and normalizes it, like the C# `SqliteSettingsStore.TryParse`. Nil when the JSON can't be read.
    public static func parse(json: String) -> AppSettings? {
        guard let value = try? JSONParser.parse(json) else {
            return nil
        }

        if value.isNull {
            return AppSettings()
        }

        return (try? AppSettings(json: value))?.normalized()
    }

    var jsonValue: JSONValue {
        .object([
            ("theme", .string(theme.rawValue)),
            ("accent", .string(accent.rawValue)),
            ("motion", .string(motion.rawValue)),
            ("dailyQuestionCount", .int(dailyQuestionCount)),
            ("autoSubmitCorrect", .bool(autoSubmitCorrect)),
            ("showNumberPad", .bool(showNumberPad)),
            ("autoShowSolution", .bool(autoShowSolution)),
            ("showResponseTime", .bool(showResponseTime)),
            ("soundEnabled", .bool(soundEnabled)),
            ("reminderEnabled", .bool(reminderEnabled)),
            ("reminderTime", .string(reminderTime.text)),
            ("shortcuts", .object(shortcuts.keys.sorted().map { ($0, .string(shortcuts[$0]!)) })),
            ("window", window.map { w in
                .object([
                    ("x", .int(w.x)), ("y", .int(w.y)), ("width", .int(w.width)), ("height", .int(w.height)),
                    ("isMaximized", .bool(w.isMaximized)),
                ])
            } ?? .null),
            ("lastEndlessConfig", lastEndlessConfig?.jsonValue ?? .null),
        ])
    }

    /// Reads an object member by member; missing members keep their defaults. Undefined enum numbers fall back
    /// to the defaults that `Normalized` would choose.
    init(json: JSONValue) throws {
        self.init()
        _ = try json.objectMembers()
        if let value = try json.member("theme") {
            theme = try Self.lenientEnum(value, default: .system)
        }

        if let value = try json.member("accent") {
            accent = try Self.lenientEnum(value, default: .indigo)
        }

        if let value = try json.member("motion") {
            motion = try Self.lenientEnum(value, default: .system)
        }

        dailyQuestionCount = try json.integer("dailyQuestionCount", range: int32Range, missing: dailyQuestionCount)
        autoSubmitCorrect = try json.bool("autoSubmitCorrect", missing: autoSubmitCorrect)
        showNumberPad = try json.bool("showNumberPad", missing: showNumberPad)
        autoShowSolution = try json.bool("autoShowSolution", missing: autoShowSolution)
        showResponseTime = try json.bool("showResponseTime", missing: showResponseTime)
        soundEnabled = try json.bool("soundEnabled", missing: soundEnabled)
        reminderEnabled = try json.bool("reminderEnabled", missing: reminderEnabled)
        if let value = try json.member("reminderTime") {
            guard case let .string(text) = value, let time = TimeOnly(text: text) else {
                throw JSONError("Bad reminderTime.")
            }

            reminderTime = time
        }

        switch try json.member("shortcuts") {
        case nil, .null?:
            shortcuts = [:]
        case let value?:
            var map: [String: String] = [:]
            for (key, item) in try value.objectMembers() {
                switch item {
                case let .string(text): map[key] = text
                case .null: continue
                default: throw JSONError("Shortcut values must be strings.")
                }
            }

            shortcuts = map
        }

        switch try json.member("window") {
        case nil, .null?:
            window = nil
        case let value?:
            window = WindowPlacement(
                x: try value.integer("x", range: int32Range),
                y: try value.integer("y", range: int32Range),
                width: try value.integer("width", range: int32Range),
                height: try value.integer("height", range: int32Range),
                isMaximized: try value.bool("isMaximized"))
        }

        switch try json.member("lastEndlessConfig") {
        case nil, .null?:
            lastEndlessConfig = nil
        case let value?:
            lastEndlessConfig = try EndlessConfig(json: value, lenientDrill: true)
        }
    }

    private static func lenientEnum<E: MathCoreEnum>(_ value: JSONValue, default fallback: E) throws -> E {
        if case .number = value {
            guard let number = value.integerValue(range: int32Range) else {
                throw JSONError("Bad \(E.self).")
            }

            return E(ordinal: number) ?? fallback
        }

        return try enumValue(value, E.self)
    }
}
