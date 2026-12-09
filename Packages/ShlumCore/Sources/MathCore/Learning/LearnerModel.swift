import Foundation

/// One answered question. Mirrors a row of the attempts table.
public struct AttemptRecord: Hashable, Sendable {
    public static let maxResponseMs = 300_000

    public var sessionId: UUID
    public var position: Int
    public var mode: SessionMode
    public var slot: SessionSlot
    public var problem: Problem
    public var expected: Int
    public var given: Int
    public var givenText: String
    public var isCorrect: Bool
    public var responseMs: Int
    public var errorKind: ErrorKind?
    public var answeredAtUtc: Date
    public var localDate: DateOnly

    public init(
        sessionId: UUID, position: Int, mode: SessionMode, slot: SessionSlot, problem: Problem, expected: Int, given: Int,
        givenText: String, isCorrect: Bool, responseMs: Int, errorKind: ErrorKind?, answeredAtUtc: Date, localDate: DateOnly
    ) {
        self.sessionId = sessionId
        self.position = position
        self.mode = mode
        self.slot = slot
        self.problem = problem
        self.expected = expected
        self.given = given
        self.givenText = givenText
        self.isCorrect = isCorrect
        self.responseMs = responseMs
        self.errorKind = errorKind
        self.answeredAtUtc = answeredAtUtc
        self.localDate = localDate
    }

    public static func capResponse(_ ms: Int) -> Int { min(max(ms, 0), maxResponseMs) }
}

public enum SkillArea: String, MathCoreEnum {
    case carrying
    case workingMemory
    case runningTotals
    case shortcuts
    case factFluency
}

public enum SkillAreas {
    private static let memoryThresholdByStage = [2, 8, 16, 30]

    public static func `for`(_ drill: DrillKind) -> SkillArea {
        switch drill {
        case .carryAddition: .carrying
        case .workingMemory: .workingMemory
        case .runningTotal: .runningTotals
        case .shortcut: .shortcuts
        case .factFluency: .factFluency
        }
    }

    public static func drillFor(_ area: SkillArea) -> DrillKind {
        switch area {
        case .carrying: .carryAddition
        case .workingMemory: .workingMemory
        case .runningTotals: .runningTotal
        case .shortcuts: .shortcut
        case .factFluency: .factFluency
        }
    }

    public static func label(_ area: SkillArea) -> String {
        switch area {
        case .carrying: "Carrying & addition"
        case .workingMemory: "Working memory"
        case .runningTotals: "Running totals"
        case .shortcuts: "Shortcut recognition"
        case .factFluency: "Fact fluency"
        }
    }

    public static func drillLabel(_ drill: DrillKind) -> String { label(self.for(drill)) }

    /// The skill areas an attempt counts for. A drill counts only for its own area.
    /// A leveled multiplication counts for each area whose feature condition it meets.
    public static func of(_ problem: Problem) -> [SkillArea] {
        if let drill = problem.drill {
            return [self.for(drill)]
        }

        guard problem.kind == .multiply, let level = problem.level else {
            return []
        }

        let f = FeatureExtractor.extract(problem.operands[0], problem.operands[1])
        let stage = LevelCatalog.stageOf(level)
        var areas: [SkillArea] = []
        if f.carries >= 2 {
            areas.append(.carrying)
        }

        if f.memoryLoad >= memoryThresholdByStage[stage - 1] {
            areas.append(.workingMemory)
        }

        if f.partialTerms >= 6 {
            areas.append(.runningTotals)
        }

        if !problem.shortcuts.intersection(ShortcutKinds.strong).isEmpty {
            areas.append(.shortcuts)
        }

        if f.hardFacts >= 2 {
            areas.append(.factFluency)
        }

        return areas
    }
}

public struct FactStat: Hashable, Sendable {
    public var pair: FactPair
    public var exposure: Double
    public var weightedCorrect: Double

    public var accuracy: Double { exposure > 0 ? weightedCorrect / exposure : 0 }
}

public struct SkillStat: Hashable, Sendable {
    public var area: SkillArea
    public var n: Int
    public var accuracy: Double
}

/// A fixed-capacity FIFO window.
struct BoundedQueue<Element> {
    private(set) var items: [Element] = []
    let capacity: Int

    init(capacity: Int) {
        self.capacity = capacity
    }

    mutating func push(_ item: Element) {
        items.append(item)
        if items.count > capacity {
            items.removeFirst(items.count - capacity)
        }
    }
}

/// What the learner knows, built from recent attempts and kept current with `add`.
public final class LearnerModel {
    public static let historySize = 5_000
    public static let areaWindow = 60
    public static let mistakeWindow = 200
    public static let recentKeyCount = 150
    public static let factWindowDays = 90
    public static let weakFactMinExposure = 3.0
    public static let weakFactAccuracy = 0.85
    public static let weakAreaMinN = 8
    public static let weakAreaAccuracy = 0.90

    private var levels = Array(repeating: BoundedQueue<LevelSample>(capacity: ProgressionRules.windowSize), count: LevelCatalog.levelCount)
    private var exposureByFact = Array(repeating: 0.0, count: FactPair.count)
    private var weightedCorrectByFact = Array(repeating: 0.0, count: FactPair.count)
    private var areas = Array(repeating: BoundedQueue<Bool>(capacity: LearnerModel.areaWindow), count: SkillArea.allCases.count)
    private var mistakes = BoundedQueue<ErrorKind>(capacity: LearnerModel.mistakeWindow)
    private var recentKeyQueue = BoundedQueue<String>(capacity: LearnerModel.recentKeyCount)
    private var recentKeySet: Set<String>?

    public init() {}

    public static func build(_ newestFirst: [AttemptRecord], nowUtc: Date) -> LearnerModel {
        let model = LearnerModel()
        let factCutoff = nowUtc.addingTimeInterval(-Double(factWindowDays) * 86_400)
        let attempts = newestFirst.prefix(historySize)
        for attempt in attempts.reversed() {
            model.add(attempt, includeFacts: attempt.answeredAtUtc >= factCutoff)
        }

        return model
    }

    public func add(_ attempt: AttemptRecord) { add(attempt, includeFacts: true) }

    public func levelWindow(_ level: Int) -> [LevelSample] { levels[level - 1].items }

    public var recentKeys: Set<String> {
        if let recentKeySet {
            return recentKeySet
        }

        let set = Set(recentKeyQueue.items)
        recentKeySet = set
        return set
    }

    public var facts: [FactStat] {
        FactPair.all().map { FactStat(pair: $0, exposure: exposureByFact[$0.index], weightedCorrect: weightedCorrectByFact[$0.index]) }
    }

    /// Weak fact pairs and their weakness (0.85 − accuracy).
    public var weakFacts: [FactPair: Double] {
        var weak: [FactPair: Double] = [:]
        for fact in facts where fact.exposure >= Self.weakFactMinExposure && fact.accuracy < Self.weakFactAccuracy {
            weak[fact.pair] = Self.weakFactAccuracy - fact.accuracy
        }

        return weak
    }

    public var skills: [SkillStat] {
        SkillArea.allCases.map { area in
            let window = areas[area.ordinal].items
            let accuracy = window.isEmpty ? 0 : Double(window.filter { $0 }.count) / Double(window.count)
            return SkillStat(area: area, n: window.count, accuracy: accuracy)
        }
    }

    /// The area with the lowest accuracy among those with n ≥ 8 and accuracy below 90%.
    public var weakestArea: SkillArea? {
        skills
            .filter { $0.n >= Self.weakAreaMinN && $0.accuracy < Self.weakAreaAccuracy }
            .stableSorted { $0.accuracy < $1.accuracy }
            .first?.area
    }

    public var mistakeCounts: [ErrorKind: Int] {
        mistakes.items.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    }

    private func add(_ attempt: AttemptRecord, includeFacts: Bool) {
        let problem = attempt.problem

        if problem.kind == .multiply, let level = problem.level, (1...LevelCatalog.levelCount).contains(level) {
            levels[level - 1].push(LevelSample(isCorrect: attempt.isCorrect, responseMs: attempt.responseMs))
        }

        if includeFacts && problem.kind == .multiply {
            let pairs = FactPair.in(problem)
            if !pairs.isEmpty {
                let weight = 1.0 / Double(pairs.count)
                for pair in pairs {
                    exposureByFact[pair.index] += weight
                    if attempt.isCorrect {
                        weightedCorrectByFact[pair.index] += weight
                    }
                }
            }
        }

        for area in SkillAreas.of(problem) {
            areas[area.ordinal].push(attempt.isCorrect)
        }

        if !attempt.isCorrect {
            mistakes.push(attempt.errorKind ?? .other)
        }

        recentKeyQueue.push(problem.key)
        recentKeySet = nil
    }
}
