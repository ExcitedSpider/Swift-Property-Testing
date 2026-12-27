import Foundation
import PropertyTesting
import Testing

@testable import PatriciaTree

private typealias RealMap = PatriciaMap<TestKey, TestValue>
private typealias BrokenMap = FaultyMap<TestKey, TestValue>

private func key(_ bits: UInt64) -> TestKey { TestKey(patriciaBits: bits) }

/// Mostly few keys, so that they collide, some around a power of two, and any key.
private let anyKey: Gen<TestKey> = Gen<Int>.oneOf(
    (3, .int(in: 0...7)),
    (1, .element(of: [1 << 32, 1 << 32 + 1, .max, .min, -1])),
    (1, .int)
).map { key(UInt64(bitPattern: Int64($0))) }
private let anyValue = Gen.int(in: 0...6).map { TestValue(number: $0) }

/// For exhaustive checks: 0 and 1 differ in the last bit, 2 in the next, and one key
/// only in the top bit. The value 0 is marked and light, and 4 is heavy.
private let fewKeys = Gen.element(of: [key(0), key(1), key(2), key(1 << 63)])
private let fewValues = Gen.element(of: [TestValue(number: 0), TestValue(number: 4)])

/// The map behaves like `Dictionary`: no sequence of operations tells them apart.
private func behavesLikeDictionary<Map: MapUnderTest>(
    _: Map.Type, keys: Gen<TestKey> = anyKey, values: Gen<TestValue> = anyValue
) -> Property {
    equivalent(Map(), [TestKey: TestValue](),
        afterAnySequenceOf: {
            // An update is an insert of a key that is there, which few keys make likely.
            operation("insert", keys, values) { $0[$1] = $2 } and: { $0[$1] = $2 }
            operation("delete", keys) { $0[$1] = nil } and: { $0[$1] = nil }
            operation("filter") {
                $0 = $0.filter { $0.value.number > 2 }
            } and: {
                $0 = $0.filter { $0.value.number > 2 }
            }
            operation("increment") { $0 = $0.mapValues(successor) } and: { $0 = $0.mapValues(successor) }
            combination("merge") { map, other in
                let merged = map.merged(with: other)
                map = merged.map
                return (sameAsLeft: merged.sameAsLeft, sameAsRight: merged.sameAsRight)
            } and: { model, other in
                model = model.reduce(into: [:]) { result, entry in
                    if let right = other[entry.key] { result[entry.key] = combine(entry.value, right).value }
                }
            } ensuring: { before, other, after, flags in
                // They may be false when unknown, but must not claim too much.
                (flags.sameAsLeft ⇒ after ≡ before) ∧ (flags.sameAsRight ⇒ after ≡ other)
            }
        },
        observing: {
            query("lookup", keys) { $0[$1] } and: { $0[$1] }
            query("count") { $0.count } and: { $0.count }
            query("isEmpty") { $0.isEmpty } and: { $0.isEmpty }
            query("entries") { list($0) } and: { sorted($0) }
            comparison("==") { $0 == $1 } and: { $0 == $1 }
            query("marked") { map in
                var marked: [TestValue] = []
                map.forEachMarkedValue { marked.append($0) }
                return marked
            } and: { model in
                sorted(model).map(\.value).filter(\.isMarked)
            }
            query("containsMarkedValue") { $0.containsMarkedValue } and: { $0.values.contains(where: \.isMarked) }
            invariant("canonical tree") { try $0.checkInvariants() }
            // The shape depends only on the entries, not on the order of insertion.
            invariant("equal to a rebuilt map") { $0 == Map(Array($0).reversed()) }
        })
}

private struct Entry: Equatable, CustomStringConvertible {
    let key: TestKey
    let value: TestValue
    var description: String { "\(key): \(value)" }
}
private func list(_ entries: some Sequence<(key: TestKey, value: TestValue)>) -> [Entry] {
    entries.map { Entry(key: $0.key, value: $0.value) }
}
private func sorted(_ model: [TestKey: TestValue]) -> [Entry] {
    list(model.map { ($0.key, $0.value) }.sorted { $0.0.patriciaBits < $1.0.patriciaBits })
}
private func successor(_ value: TestValue) -> TestValue { TestValue(number: value.number + 1) }

private struct Iterated<Map: MapUnderTest> {
    var map = Map()
    var rest = Map().makeIterator()
}
private struct IteratedModel {
    var entries: [TestKey: TestValue] = [:]
    var rest: ArraySlice<Entry> = []
}

@Suite struct PatriciaEquivalenceTests {
    @Test func patriciaMapBehavesLikeDictionary() throws {
        try check(behavesLikeDictionary(RealMap.self))
    }

    @Test func iteratorsKeepTheirVersion() throws {
        try check(iteratorsAreIndependent(RealMap.self))
        Fault.$planted.withValue(.insertMutatesShared) {
            #expect(throws: PropertyFailure.self) { try check(iteratorsAreIndependent(BrokenMap.self), seed: 1) }
        }
    }

    /// An iterator goes on over the map it was made from, whatever happens to that map.
    private func iteratorsAreIndependent<Map: MapUnderTest>(_: Map.Type) -> Property {
        equivalent(Iterated<Map>(), IteratedModel(),
            afterAnySequenceOf: {
                operation("insert", anyKey, anyValue) { $0.map[$1] = $2 } and: { $0.entries[$1] = $2 }
                operation("delete", anyKey) { $0.map[$1] = nil } and: { $0.entries[$1] = nil }
                operation("iterate") { $0.rest = $0.map.makeIterator() } and: { $0.rest = sorted($0.entries)[...] }
                operation("next") {
                    $0.rest.next().map { Entry(key: $0.key, value: $0.value) }
                } and: {
                    $0.rest.popFirst()
                }
            },
            observing: {
                query("the rest") { list(IteratorSequence($0.rest)) } and: { Array($0.rest) }
            })
    }

    @Test func patriciaMapBehavesLikeDictionaryOnEveryShortSequence() throws {
        try check(
            behavesLikeDictionary(RealMap.self, keys: fewKeys, values: fewValues),
            exhaustively: Bound(length: 3, values: 1))
    }

    /// The fewest steps that reveal each planted bug.
    private static let minimalSteps: [Fault: Int] = [
        .truncatesKey: 1, .lookupIgnoresKey: 2, .weightIgnoresRight: 2, .lowestBitBranches: 2, .mergeSkipsHeavy: 2,
        .insertIgnoresPrefix: 3, .mergeOverclaimsLeft: 3, .insertMutatesShared: 4, .equalityIgnoresRight: 4,
        .mergeSwapsOperands: 6,
    ]

    @Test(arguments: Fault.allCases, 0..<5)
    func plantedBugsAreFoundAndShrunk(fault: Fault, seed: Int) throws {
        try Fault.$planted.withValue(fault) {
            var report = ""
            do { try check(behavesLikeDictionary(BrokenMap.self), seed: UInt64(seed)) } catch { report = "\(error)" }
            try #require(!report.isEmpty, "the bug was not found")
            // The second line of a report lists the steps.
            let steps = report.split(separator: "\n")[1].components(separatedBy: "; ")
            #expect(steps.count == Self.minimalSteps[fault], "\(report)")
        }
    }

    /// Confirms the sizes above without the shrinker: no shorter sequence fails. That
    /// holds for these keys and values, which are enough to reveal each bug.
    @Test(arguments: Fault.allCases)
    func noShorterSequenceFails(fault: Fault) throws {
        let keys: [TestKey] = switch fault {
        case .truncatesKey: [key(0), key(1 << 32)]
        case .insertIgnoresPrefix, .lowestBitBranches: [key(0), key(1), key(2)]
        default: [key(0), key(1)]
        }
        let values = [TestValue(number: 1), TestValue(number: 4)]
        let minimum = try #require(Self.minimalSteps[fault])
        // `mergeSwapsOperands` needs 6 steps, which takes minutes. Stop below that.
        let longest = min(minimum, 4)
        try Fault.$planted.withValue(fault) {
            var report = ""
            do {
                try check(
                    behavesLikeDictionary(
                        BrokenMap.self, keys: .element(of: keys), values: .element(of: values)),
                    exhaustively: Bound(length: longest, values: 1))
            } catch { report = "\(error)" }
            if minimum > longest { return #expect(report.isEmpty, "\(report)") }
            try #require(!report.isEmpty, "the bug was not found")
            #expect(report.split(separator: "\n")[1].components(separatedBy: "; ").count == minimum, "\(report)")
        }
    }

    /// What an exhaustive check misses: these keys cannot reveal the bug.
    @Test func fewKeysMissABug() throws {
        try Fault.$planted.withValue(.truncatesKey) {
            try check(
                behavesLikeDictionary(BrokenMap.self, keys: .element(of: [key(0), key(1)]), values: fewValues),
                exhaustively: Bound(length: 3, values: 1))
        }
    }
}
