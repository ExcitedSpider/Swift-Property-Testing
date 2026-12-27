import Testing

@testable import PropertyTesting

@Suite struct RandomTests {
    /// Reference output of SplitMix64 for seed 0. A change here breaks every saved seed.
    @Test func knownOutput() {
        var rng = SeededRNG(seed: 0)
        #expect(rng.next() == 0xE220_A839_7B1D_CDAF)
        #expect(rng.next() == 0x6E78_9E6A_A1B9_65F4)
    }

    @Test func belowCoversItsRange() {
        var rng = SeededRNG(seed: 7)
        var seen: Set<Int> = []
        for _ in 0..<1_000 { seen.insert(rng.below(10)) }
        #expect(seen == Set(0..<10))
    }

    @Test func casesDiffer() {
        let firsts = (0..<1_000).map { index in
            var rng = SeededRNG(seed: 7, caseIndex: index)
            return rng.next()
        }
        #expect(Set(firsts).count == 1_000)
    }

    @Test func simplerValuesAreSmaller() {
        #expect(simplerValues(than: 0) == [])
        for value: UInt64 in [1, 2, 3, 1_000, .max] {
            let lower = simplerValues(than: value)
            #expect(lower.first == 0)
            #expect(lower.last == value - 1)
            #expect(lower.allSatisfy { $0 < value })
        }
    }
}
