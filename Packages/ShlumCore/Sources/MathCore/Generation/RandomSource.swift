/// Source of randomness for generation (C# `IRandomSource`).
public protocol RandomSource: AnyObject {
    /// A value in `minInclusive..<maxExclusive`; returns `minInclusive` when the range is empty, like .NET `Random.Next`.
    func next(_ minInclusive: Int, _ maxExclusive: Int) -> Int

    /// A value in `0..<1`.
    func nextDouble() -> Double
}

extension RandomSource {
    public func pick<T>(_ items: [T]) -> T { items[next(0, items.count)] }

    public func coin() -> Bool { next(0, 2) == 0 }

    /// A number with `digits` digits and no zero digit.
    public func noZeroDigits(_ digits: Int) -> Int {
        var value = 0
        for _ in 0..<digits {
            value = value * 10 + next(1, 10)
        }

        return value
    }
}

public final class SystemRandomSource: RandomSource {
    private var generator = SystemRandomNumberGenerator()

    public init() {}

    public func next(_ minInclusive: Int, _ maxExclusive: Int) -> Int {
        precondition(minInclusive <= maxExclusive, "minInclusive must not exceed maxExclusive.")
        if minInclusive == maxExclusive {
            return minInclusive
        }

        return Int.random(in: minInclusive..<maxExclusive, using: &generator)
    }

    public func nextDouble() -> Double { Double.random(in: 0..<1, using: &generator) }
}

/// A deterministic source (SplitMix64). The same seed always gives the same sequence on every platform.
public final class SeededRandomSource: RandomSource {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public convenience init(seed: Int) {
        self.init(seed: UInt64(bitPattern: Int64(seed)))
    }

    public func next(_ minInclusive: Int, _ maxExclusive: Int) -> Int {
        precondition(minInclusive <= maxExclusive, "minInclusive must not exceed maxExclusive.")
        if minInclusive == maxExclusive {
            return minInclusive
        }

        let range = UInt64(maxExclusive - minInclusive)
        // Lemire's unbiased bounded integer.
        var product = nextUInt64().multipliedFullWidth(by: range)
        if product.low < range {
            let threshold = (0 &- range) % range
            while product.low < threshold {
                product = nextUInt64().multipliedFullWidth(by: range)
            }
        }

        return minInclusive + Int(product.high)
    }

    public func nextDouble() -> Double { Double(nextUInt64() >> 11) * 0x1p-53 }

    private func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
