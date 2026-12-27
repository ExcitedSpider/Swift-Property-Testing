@testable import PatriciaTree

struct TestKey: PatriciaKey, CustomStringConvertible {
    let patriciaBits: UInt64
    var description: String { "\(patriciaBits)" }
}

/// The weight is the number, and multiples of 3 are marked.
struct TestValue: PatriciaValue, CustomStringConvertible {
    let number: Int
    var isMarked: Bool { number % 3 == 0 }
    var weight: Int { number }
    var description: String { "\(number)" }
}

/// What the property needs from a map. `PatriciaMap` and `FaultyMap` both have it,
/// so the planted bugs are tested by exactly the property the real map must pass.
protocol MapUnderTest: Equatable, Sequence where Element == (key: TestKey, value: TestValue) {
    init()
    init<S: Sequence>(_ entries: S) where S.Element == (key: TestKey, value: TestValue)
    subscript(key: TestKey) -> TestValue? { get set }
    var count: Int { get }
    var isEmpty: Bool { get }
    var containsMarkedValue: Bool { get }
    func forEachMarkedValue(_ body: (TestValue) -> Void)
    func filter(_ isIncluded: ((key: TestKey, value: TestValue)) throws -> Bool) rethrows -> Self
    func mapValues(_ transform: (TestValue) throws -> TestValue) rethrows -> Self
    func merged(with other: Self) -> (map: Self, sameAsLeft: Bool, sameAsRight: Bool)
    func checkInvariants() throws
}

extension PatriciaMap: MapUnderTest where Key == TestKey, Value == TestValue {
    func merged(with other: Self) -> (map: Self, sameAsLeft: Bool, sameAsRight: Bool) {
        let result = merging(other, idempotentWeight: weightLimit, combine)
        return (result.map, result.sameAsLeft, result.sameAsRight)
    }
}

extension FaultyMap: MapUnderTest where Key == TestKey, Value == TestValue {
    func merged(with other: Self) -> (map: Self, sameAsLeft: Bool, sameAsRight: Bool) {
        let result = merging(other, idempotentWeight: weightLimit, combine)
        return (result.map, result.sameAsLeft, result.sameAsRight)
    }
}

let weightLimit = 3

/// Prefers the left number unless it is 0, and caps it. It depends on the order of
/// its operands, and changes a value above the limit when combined with itself, so
/// it exposes swapped operands and shared subtrees that are wrongly skipped.
func combine(_ left: TestValue, _ right: TestValue) -> (value: TestValue, sameAsLeft: Bool, sameAsRight: Bool) {
    let value = TestValue(number: min(left.number == 0 ? right.number : left.number, weightLimit))
    return (value, value == left, value == right)
}
