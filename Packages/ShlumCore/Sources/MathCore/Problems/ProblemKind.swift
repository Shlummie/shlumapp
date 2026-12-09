import Foundation

public enum ProblemKind: String, MathCoreEnum {
    case multiply
    case add
    case chainSum
    case sumOfProducts
}

public enum DrillKind: String, MathCoreEnum {
    case carryAddition
    case runningTotal
    case workingMemory
    case shortcut
    case factFluency
}

/// Shortcut flags (C# `[Flags] enum ShortcutKind`).
public struct ShortcutKind: OptionSet, Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let none: ShortcutKind = []
    public static let eleven = ShortcutKind(rawValue: 1)
    public static let squareFive = ShortcutKind(rawValue: 2)
    public static let complement = ShortcutKind(rawValue: 4)
    public static let differenceOfSquares = ShortcutKind(rawValue: 8)
    public static let powerOfFive = ShortcutKind(rawValue: 16)
    public static let nearRound = ShortcutKind(rawValue: 32)

    /// The camelCase name of a single flag.
    public var name: String? {
        switch self {
        case .eleven: "eleven"
        case .squareFive: "squareFive"
        case .complement: "complement"
        case .differenceOfSquares: "differenceOfSquares"
        case .powerOfFive: "powerOfFive"
        case .nearRound: "nearRound"
        default: nil
        }
    }

    /// The System.Text.Json text of the flags: "none", "eleven, squareFive", or the number when bits are undefined.
    public var description: String {
        if self == .none {
            return "none"
        }

        if !ShortcutKinds.all.isSuperset(of: self) {
            return String(rawValue)
        }

        return ShortcutKinds.singles.filter(contains).compactMap(\.name).joined(separator: ", ")
    }

    /// Reads flag text written by `description` (names match case-insensitively).
    public init?(text: String) {
        var value = ShortcutKind.none
        for part in text.split(separator: ",", omittingEmptySubsequences: false) {
            let name = part.trimmingCharacters(in: .whitespaces).lowercased()
            if name == "none" {
                continue
            }

            guard let flag = ShortcutKinds.singles.first(where: { $0.name?.lowercased() == name }) else {
                return nil
            }

            value.insert(flag)
        }

        self = value
    }
}

public enum ShortcutKinds {
    /// Shortcuts that change the method, not only the arithmetic.
    public static let strong: ShortcutKind = [.eleven, .squareFive, .complement, .differenceOfSquares, .powerOfFive]

    public static let all: ShortcutKind = strong.union(.nearRound)

    /// The single flags in declaration order.
    public static let singles: [ShortcutKind] = [.eleven, .squareFive, .complement, .differenceOfSquares, .powerOfFive, .nearRound]
}
