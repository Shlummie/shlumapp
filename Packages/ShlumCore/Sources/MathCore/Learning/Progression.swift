import Foundation

public struct LevelSample: Hashable, Sendable {
    public var isCorrect: Bool
    public var responseMs: Int

    public init(isCorrect: Bool, responseMs: Int) {
        self.isCorrect = isCorrect
        self.responseMs = responseMs
    }
}

public enum ProgressionRules {
    public static let windowSize = 15
    public static let requiredAttempts = 10
    public static let requiredAccuracy = 0.90

    /// 0...1 progress toward mastery from a level's last-15 window.
    public static func mastery(level: Int, window: [LevelSample]) -> Double {
        let n = window.count
        if n == 0 {
            return 0
        }

        if isMastered(level: level, window: window) {
            return 1
        }

        let correct = window.filter(\.isCorrect).count
        let accuracy = Double(correct) / Double(n)
        let median = medianCorrectMs(window)
        let target = Double(LevelCatalog.get(level).targetMedianMs)
        let speed = median.map { min(1, target / max(1, $0)) } ?? 0
        return min(1, Double(n) / Double(requiredAttempts)) * min(1, accuracy / requiredAccuracy) * speed
    }

    /// At least 10 attempts, at least 90% correct, and a median correct time within the target.
    public static func isMastered(level: Int, window: [LevelSample]) -> Bool {
        let n = window.count
        if n < requiredAttempts {
            return false
        }

        let correct = window.filter(\.isCorrect).count
        if correct * 10 < n * 9 {
            return false
        }

        guard let median = medianCorrectMs(window) else {
            return false
        }

        return median <= Double(LevelCatalog.get(level).targetMedianMs)
    }

    public static func medianCorrectMs(_ samples: [LevelSample]) -> Double? {
        median(samples.filter(\.isCorrect).map(\.responseMs))
    }

    public static func median(_ values: [Int]) -> Double? {
        let sorted = values.sorted()
        if sorted.isEmpty {
            return nil
        }

        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? Double(sorted[mid]) : Double(sorted[mid - 1] + sorted[mid]) / 2.0
    }
}

/// The working level W of an adaptive endless session. Six answers move it down when they go badly and up when they go well,
/// but never above a ceiling; a level above the ceiling is reached by mastering the level below it (`advance(to:)`).
public final class AdaptiveDifficulty {
    public static let evaluationSize = 6

    private var window: [LevelSample] = []

    public private(set) var workingLevel: Int

    public init(startLevel: Int) {
        workingLevel = LevelCatalog.clamp(startLevel)
    }

    /// Records a leveled attempt. Returns true if the working level changed. Good answers move it up to `ceiling` at most.
    @discardableResult
    public func record(level: Int, isCorrect: Bool, responseMs: Int, ceiling: Int) -> Bool {
        if level != workingLevel {
            return false
        }

        window.append(LevelSample(isCorrect: isCorrect, responseMs: responseMs))
        if window.count < Self.evaluationSize {
            return false
        }

        let last = window.takeLast(Self.evaluationSize)
        let correct = last.filter(\.isCorrect).count
        let median = ProgressionRules.medianCorrectMs(last)
        var next = workingLevel
        if correct >= 5, let median, median <= Double(LevelCatalog.get(workingLevel).targetMedianMs) {
            if workingLevel < LevelCatalog.clamp(ceiling) {
                next = workingLevel + 1
            }
        } else if correct <= 3 {
            next = max(1, workingLevel - 1)
        }

        if next == workingLevel {
            return false
        }

        workingLevel = next
        window.removeAll()
        return true
    }

    /// Moves the working level up to `level` (after a level-up) and starts a fresh evaluation. Never moves it down.
    public func advance(to level: Int) {
        let target = LevelCatalog.clamp(level)
        if target <= workingLevel {
            return
        }

        workingLevel = target
        window.removeAll()
    }
}

/// The progression level P and the unlock and mastery times of each level. P never decreases.
public final class ProgressionState {
    private var byLevel: [Int: LevelProgressRecord] = [:]

    public init(_ records: [LevelProgressRecord]) {
        for record in records where (1...LevelCatalog.levelCount).contains(record.level) {
            byLevel[record.level] = record
        }
    }

    /// The highest unlocked level, at least 1.
    public var level: Int { byLevel.keys.max() ?? 1 }

    /// The records in level order.
    public var records: [LevelProgressRecord] { byLevel.keys.sorted().map { byLevel[$0]! } }

    public func isMastered(_ level: Int) -> Bool { byLevel[level]?.masteredAtUtc != nil }

    public var masteredCount: Int { byLevel.values.filter { $0.masteredAtUtc != nil }.count }

    /// Applies the promotion rule after a leveled attempt at `level`. Returns the records that changed.
    @discardableResult
    public func apply(level: Int, window: [LevelSample], nowUtc: Date) -> [LevelProgressRecord] {
        if level < self.level || !ProgressionRules.isMastered(level: level, window: window) {
            return []
        }

        var changed: [LevelProgressRecord] = []
        for l in 1...level {
            if let existing = byLevel[l] {
                if existing.masteredAtUtc == nil {
                    var mastered = existing
                    mastered.masteredAtUtc = nowUtc
                    set(mastered, &changed)
                }
            } else {
                set(LevelProgressRecord(level: l, unlockedAtUtc: nowUtc, masteredAtUtc: nowUtc), &changed)
            }
        }

        let next = min(LevelCatalog.levelCount, level + 1)
        if byLevel[next] == nil {
            set(LevelProgressRecord(level: next, unlockedAtUtc: nowUtc, masteredAtUtc: nil), &changed)
        }

        return changed
    }

    private func set(_ record: LevelProgressRecord, _ changed: inout [LevelProgressRecord]) {
        byLevel[record.level] = record
        changed.append(record)
    }
}
