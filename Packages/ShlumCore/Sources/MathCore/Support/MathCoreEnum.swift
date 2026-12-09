import Foundation

/// The engine's plain enums. The raw value is the stored text (C# enum name in camelCase), and order is declaration order.
public protocol MathCoreEnum: RawRepresentable, CaseIterable, Hashable, Comparable, Codable, Sendable
where RawValue == String, AllCases == [Self] {}

extension MathCoreEnum {
    /// Position in declaration order, like the C# enum's integer value.
    public var ordinal: Int { Self.allCases.firstIndex(of: self)! }

    public init?(ordinal: Int) {
        guard Self.allCases.indices.contains(ordinal) else {
            return nil
        }

        self = Self.allCases[ordinal]
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.ordinal < rhs.ordinal }

    /// Case-insensitive name, or a decimal number naming a defined case, like C# `Enum.TryParse(ignoreCase: true)` + `IsDefined`.
    static func parseLenient(_ text: String) -> Self? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let number = Int(trimmed) {
            return Self(ordinal: number)
        }

        let lowered = trimmed.lowercased()
        return allCases.first { $0.rawValue.lowercased() == lowered }
    }
}

extension Sequence {
    /// A stable sort, like LINQ `OrderBy`.
    func stableSorted(by areInIncreasingOrder: (Element, Element) -> Bool) -> [Element] {
        enumerated()
            .sorted { a, b in
                if areInIncreasingOrder(a.element, b.element) { return true }
                if areInIncreasingOrder(b.element, a.element) { return false }
                return a.offset < b.offset
            }
            .map(\.element)
    }

    /// Groups in first-appearance order of keys, like LINQ `GroupBy`.
    func orderedGroups<Key: Hashable>(by key: (Element) -> Key) -> [(key: Key, items: [Element])] {
        var order: [Key] = []
        var groups: [Key: [Element]] = [:]
        for element in self {
            let k = key(element)
            if groups[k] == nil {
                order.append(k)
                groups[k] = [element]
            } else {
                groups[k]!.append(element)
            }
        }

        return order.map { ($0, groups[$0]!) }
    }
}

extension Array {
    /// The last `count` elements, like LINQ `TakeLast`.
    func takeLast(_ count: Int) -> [Element] { Array(suffix(Swift.max(0, count))) }
}
