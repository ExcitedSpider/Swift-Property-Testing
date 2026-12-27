/// SplitMix64. The standard library's generator cannot be seeded.
///
/// Draw with the methods here, not with `Int.random(in:using:)`: how the standard
/// library maps raw bits to a range is not documented as stable, so a seed could
/// mean a different run after a toolchain upgrade.
package struct SeededRNG: Sendable {
    private var state: UInt64

    package init(seed: UInt64) { state = seed }

    /// The generator for one case. Cases are independent of each other, so a case
    /// can be rerun without running those before it.
    package init(seed: UInt64, caseIndex: Int) {
        var outer = SeededRNG(seed: seed)
        var inner = SeededRNG(seed: outer.next() ^ UInt64(caseIndex))
        state = inner.next()
    }

    package mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in `0...max`, by rejection.
    package mutating func upTo(_ max: UInt64) -> UInt64 {
        if max == .max { return next() }
        let bound = max + 1
        let threshold = (0 &- bound) % bound
        while true {
            let raw = next()
            if raw >= threshold { return raw % bound }
        }
    }

    /// Uniform in `0..<bound`.
    package mutating func below(_ bound: Int) -> Int {
        precondition(bound > 0, "below(_:) needs a positive bound")
        return Int(upTo(UInt64(bound - 1)))
    }

    package mutating func pick<T>(_ items: [T]) -> T { items[below(items.count)] }
}
