import PropertyExpectations
@testable import PropertyTesting
import Testing

private struct Broken: Error {}
private func fail() throws -> Bool { throw Broken() }

private final class Gate: @unchecked Sendable {
    private let lock = Lock()
    private let size: Int
    private var arrived = 0
    private(set) var made = 0
    init(size: Int) { self.size = size }

    @discardableResult func countProperty() -> Int { lock.withLock { made += 1; return made } }

    /// Gives up after a while, so that cases that run one by one fail the test.
    func meet() -> Bool {
        lock.withLock { arrived += 1 }
        let deadline = ContinuousClock.now + .seconds(20)
        while ContinuousClock.now < deadline { if lock.withLock({ arrived >= size }) { return true } }
        return false
    }
}

/// Not Sendable: each thread must have its own.
private final class Counter { var runs = 0 }

@Suite struct ParallelTests {
    /// The report on one thread without a team is what every number of threads must give.
    private func same<P: Proposition>(
        _ name: String, cases: Int = 200, seeds: ClosedRange<UInt64> = 1...12, _ property: @escaping @Sendable () throws -> P
    ) throws {
        for seed in seeds {
            let expected = examine(try property(), seed: seed, cases: cases).description
            for threads in [1, 2, 4, 7] {
                let found = try examine(seed: seed, cases: cases, parallel: threads, property).description
                #expect(found == expected, "\(name), seed \(seed), \(threads) threads")
            }
        }
    }

    @Test func passes() throws { try same("pass") { forAll(.int) { $0 &+ 0 == $0 } } }

    @Test func rareFailures() throws {
        try same("rare") { forAll(.int(in: 0...100_000), .int(in: 0...200)) { a, b in b != 77 || a < 50 } }
    }

    @Test func discardsAndGivingUp() throws {
        try same("discards") { forAll(Gen.int(in: 0...50)) { (n: Int) throws -> Bool in if n % 3 > 0 { throw Discard() }; return n != 48 } }
        try same("gives up") { forAll(.int(in: 0...999)) { ($0 == 1) ⇒ true } }
        try same("vacuous") { forAll(.int(in: 0...9)) { ($0 > 10) ⇒ false } }
    }

    @Test func thrownErrors() throws {
        try same("throws") { forAll(.int(in: 0...300)) { n in try n == 211 ? fail() : true } }
    }

    @Test func nestedSearches() throws {
        try same("∀∃", cases: 60, seeds: 1...4) { forAll(.int(in: 0...60)) { x in exists(.int(in: 0...60)) { y in x + y == 60 } } }
        try same("∃∀", cases: 60, seeds: 1...4) { exists(.int(in: 0...20)) { x in forAll(.int(in: 0...60)) { y in x <= y } } }
        try same("two searches", seeds: 1...6) {
            forAll(.int(in: 0...9)) { $0 < 10 } ∧ forAll(.int(in: 0...400)) { $0 != 5 } ∧ exists(.int(in: 0...9)) { $0 == 3 }
        }
        try same("finite outside", seeds: 1...4) { forAll(in: 0..<4) { k in forAll(.int(in: 0...300)) { $0 != 100 * k } } }
        try same("finite ∃ outside", seeds: 1...4) { exists(in: 0..<4) { k in forAll(.int(in: 0...300)) { $0 >= k } } }
    }

    @Test func coverageAndKnownIssues() throws {
        try same("covering") {
            forAll(.int(in: 0...100)) { n in
                (n != 99 ⇒ n < 101).covering("size \(n / 20)", true).covering("even", n % 2 == 0, atLeast: 0.45)
            }
        }
        try same("known") {
            forAll(.int(in: 0...100)) { n in knownIssue("#1", when: n % 10 == 0) { n % 10 != 0 && n != 57 } }
        }
    }

    @Test func eachThreadHasItsOwnState() throws {
        try same("state", cases: 300) {
            let counter = Counter()
            return forAll(.int(in: 0...500)) { n in counter.runs += 1; return n != 400 }
        }
    }

    @Test func builderErrors() {
        struct NoTool: Error {}
        #expect(throws: NoTool.self) {
            try check(parallel: 4) { () throws -> Property in throw NoTool() }
        }
    }

    @Test func modelsWithConditions() throws {
        // The second operation is never possible.
        for limit in [3, 1_000] {
            try same("equivalent", seeds: 1...4) {
                equivalent(0, 0,
                    afterAnySequenceOf: {
                        operation("add", .int(in: 0...3)) { $0 += $1 } and: { $0 += $1 }
                        operation("reset", when: { $0 > limit }) { $0 = 0 } and: { $0 = 0 }
                    },
                    observing: { query("value") { $0 } and: { $0 } })
            }
        }
    }

    /// Each case waits until as many are running as there are threads.
    @Test func casesOverlap() throws {
        let gate = Gate(size: 3)
        try check(cases: 3, parallel: 3) { forAll(.int) { _ in gate.meet() } }
        #expect(gate.made == 0)
    }

    @Test func eachThreadMakesOneProperty() throws {
        let gate = Gate(size: 1)
        try check(cases: 50, parallel: 5) {
            gate.countProperty()
            return forAll(.int) { _ in true }
        }
        #expect(gate.made == 5)
    }

    /// Not through `check`, where one thread could finish before the other starts.
    @Test func differentPropertiesFail() throws {
        let team = Team(size: 1)
        func search(place: UInt64) throws {
            _ = try team.search(0, place: place, wanted: 1) { _ in
                Team.Case(outcome: .passed, tally: Tally(), refuter: Source(replaying: []))
            }
        }
        try search(place: 1)
        try search(place: 1)
        #expect(throws: DifferentProperties.self) { try search(place: 2) }
        #expect(team.error is DifferentProperties)
    }

    @Test func expectTakesTheSameArguments() {
        expect(cases: 20, parallel: 2) { forAll(.int) { $0 == $0 } }
        withKnownIssue { expect(cases: 20, parallel: 2) { forAll(.int) { $0 != $0 } } }
    }

    @Test func shrinkOptionsApply() throws {
        var announced: [String] = []
        let report = try examine(
            seed: 1, shrinkFor: .zero, parallel: 2, announceAfter: .zero, announce: { announced.append($0) }
        ) { forAll(.array(of: .int)) { $0.count < 5 } }
        #expect(report.description.contains("stopped at shrinkFor"))
        let full = try examine(
            seed: 1, parallel: 2, announceAfter: .zero, announce: { announced.append($0) }
        ) { forAll(.array(of: .int)) { $0.count < 5 } }
        #expect(!full.description.contains("stopped"))
        #expect(announced.count == 1)
    }

    /// Plants an error: a property that depends on the thread must not pass for another reason.
    @Test func equalityCanFail() throws {
        let one = try examine(seed: 1, cases: 50, parallel: 4) { forAll(.int(in: 0...9)) { $0 != 3 } }.description
        let two = try examine(seed: 2, cases: 50, parallel: 4) { forAll(.int(in: 0...9)) { $0 != 4 } }.description
        #expect(one != two)
    }
}
