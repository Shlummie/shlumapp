import Foundation

/// A request the service cannot satisfy, such as a summary of a session that does not exist.
public struct TrainingServiceError: Error, Hashable, Sendable, CustomStringConvertible {
    public let description: String

    public init(_ description: String) {
        self.description = description
    }
}

/// Source of the current time (C# `IClock`). The local date decides which daily set is active.
public protocol Clock: AnyObject {
    var utcNow: Date { get }

    var today: DateOnly { get }
}

public final class SystemClock: Clock {
    public init() {}

    /// The current time to whole milliseconds, so stored times stay short and `DbText.utc` round-trips them.
    public var utcNow: Date {
        let t = Date().timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (t * 1000).rounded(.down) / 1000)
    }

    public var today: DateOnly { DateOnly.local(Date()) }
}

public enum DailyState: String, MathCoreEnum {
    case notStarted
    case inProgress
    case completed
}

public struct DailyStatus: Hashable, Sendable {
    public var state: DailyState
    public var sessionId: UUID?
    public var answered: Int
    public var correct: Int
    public var total: Int

    public init(state: DailyState, sessionId: UUID?, answered: Int, correct: Int, total: Int) {
        self.state = state
        self.sessionId = sessionId
        self.answered = answered
        self.correct = correct
        self.total = total
    }
}

public struct SlotScore: Hashable, Sendable {
    public var slot: SessionSlot
    public var correct: Int
    public var total: Int
}

public struct MistakeEntry: Hashable, Sendable {
    public var problem: Problem
    public var given: Int
    public var expected: Int
    public var error: ErrorKind
}

public struct SessionSummary: Hashable, Sendable {
    public var id: UUID
    public var mode: SessionMode
    public var localDate: DateOnly
    public var status: SessionStatus
    public var answered: Int
    public var correct: Int
    public var slots: [SlotScore]
    public var bestStreak: Int
    public var medianCorrectMs: Double?
    public var levelsPracticed: [Int]
    public var mistakes: [MistakeEntry]
    public var progressLevel: Int?
    public var masteryBefore: Double?
    public var masteryAfter: Double?
    public var levelUps: [Int]
    public var endlessConfig: EndlessConfig?
}
