import Testing

@testable import PropertyTesting

private struct Broken: Error {}

/// Collects the values that a property was given.
private final class Seen<T> { var values: [T] = [] }

@Suite struct ExhaustiveTests {
    private func outcome(_ property: some Proposition, length: Int, values: Int, cases: Int = 100_000) -> String {
        "\(examine(property, exhaustively: Bound(length: length, values: values, cases: cases)).outcome)"
    }

    /// Exactly the lists that nested loops give, each once per length tried.
    @Test func triesEveryCaseOnce() {
        let seen = Seen<[Int]>()
        let lists = Gen.array(of: .int(in: 0...9))
        let report = examine(forAll(lists) { seen.values.append($0); return true }, exhaustively: Bound(length: 3, values: 2))
        var expected: [[Int]] = [[]]
        var longest: [[Int]] = [[]]
        for _ in 1...3 {
            longest = longest.flatMap { list in [0, 1].map { list + [$0] } }
            expected += longest
        }
        #expect(Set(seen.values) == Set(expected))
        #expect(seen.values.count == 1 + 3 + 7 + 15)
        #expect(report.cases == 15)
    }

    @Test func valuesAreTheSimplest() {
        let seen = Seen<Int>()
        _ = examine(forAll(.int) { seen.values.append($0); return true }, exhaustively: Bound(length: 0, values: 4))
        #expect(seen.values == [0, -1, 1, -2])
        // Choices that are not numbers are never left out.
        let names = Seen<String>()
        let letters = Gen.oneOf(.element(of: ["a", "b", "c"]), Gen.bool.map { "\($0)" })
        #expect(outcome(forAll(letters) { names.values.append($0); return true }, length: 0, values: 1) .contains("proved"))
        #expect(names.values == ["a", "b", "c", "false", "true"])
    }

    /// Only a search that left nothing out can prove a ∀, or refute an ∃.
    /// Every sequence of up to 3 coin flips without two heads in a row.
    @Test func dependentSteps() {
        let seen = Seen<String>()
        let flips = Gen.steps(from: "", count: 0...3) { state, source in
            let face = try source.choose(upTo: 1) == 0 ? "t" : "h"
            let last = state.last
            state += face
            // Too late to leave the state alone: it has to be restored.
            return last == "h" && face == "h" ? nil : face
        }
        let report = examine(
            forAll(flips) { steps, state in
                seen.values.append(state)
                return steps.joined() == state && !state.contains("hh")
            }, exhaustively: Bound(length: 3, values: 1))
        #expect(report.headline == "proved")
        #expect(Set(seen.values) == ["", "t", "h", "tt", "th", "ht", "ttt", "tth", "tht", "htt", "hth"])
    }

    @Test func verdicts() {
        let digits = Gen.int(in: 0...9)
        #expect(outcome(forAll(digits) { $0 < 10 }, length: 0, values: 10).contains("proved"))
        #expect(outcome(forAll(digits) { $0 < 10 }, length: 0, values: 9).contains("notRefuted"))
        #expect(outcome(forAll(digits) { $0 < 9 }, length: 0, values: 10).contains("refuted"))
        #expect(outcome(exists(digits) { $0 > 9 }, length: 0, values: 10).contains("refuted"))
        #expect(outcome(exists(digits) { $0 > 9 }, length: 0, values: 9).contains("notProved"))
        #expect(outcome(exists(digits) { $0 == 9 }, length: 0, values: 10).contains("proved"))
        // A list can be longer than the limit, unless its generator says otherwise.
        #expect(outcome(forAll(.array(of: .bool)) { _ in true }, length: 2, values: 1).contains("notRefuted"))
        #expect(outcome(forAll(.array(of: .bool, count: 0...2)) { _ in true }, length: 2, values: 1).contains("proved"))
    }

    @Test func nestedSearches() {
        let digits = Gen.int(in: 0...9)
        #expect(outcome(forAll(digits) { x in exists(digits) { $0 == 9 - x } }, length: 0, values: 10).contains("proved"))
        // Refuted, since no digit is a witness for 0.
        let property = forAll(digits) { x in exists(digits) { $0 == x - 1 } }
        let report = examine(property, exhaustively: Bound(length: 0, values: 10))
        #expect(report.evidence.first == "∀ fails for 0")
        #expect(report.recording.isEmpty, "a replay skips the search for a witness, so it cannot fail")
    }

    /// Only counterexamples are kept short, not witnesses.
    @Test func witnessesCanBeLong() {
        let lists = Gen.array(of: .bool)
        #expect(outcome(forAll(.bool) { x in exists(lists) { $0 == [x, !x] } }, length: 2, values: 1).contains("proved"))
    }

    /// 1 is a witness only because the left side is never true for it.
    @Test func vacuousWitnessesDoNotCount() {
        let property = exists(.int(in: 0...1)) { z in forAll(.int(in: 0...2)) { x in x == z + 2 ==> false } }
        #expect(outcome(property, length: 0, values: 3).contains("notProved"))
    }

    /// Stopping early is a failure, and does not hide how far it got.
    @Test func aSearchThatIsCutShortFails() {
        let property = forAll(.array(of: .int)) { _ in true }
        // Lengths 0, 1 and 2 take 1 + 4 + 13 cases.
        for cases in 18..<18 + 40 {
            let report = examine(property, exhaustively: Bound(length: 3, values: 3, cases: cases))
            #expect(!report.passes)
            #expect(report.headline.hasSuffix("Up to length 2, there is no counterexample"), "\(report)")
        }
        #expect(examine(property, exhaustively: Bound(length: 3, values: 3, cases: 18 + 40)).passes)
        // Also inside the search for a witness.
        let nested = forAll(.bool) { _ in exists(.int) { _ in false } }
        #expect(outcome(nested, length: 0, values: 100, cases: 50) == "cutShort(length: nil)")
    }

    @Test func nothingTriedIsNotAPass() {
        let never = Gen<Int> { _ in throw Discard() }
        #expect(outcome(forAll(never) { _ in true }, length: 1, values: 3) == "vacuous")
        #expect(outcome(forAll(.int) { x in x > 100 ==> false }, length: 1, values: 3) == "vacuous")
        #expect(outcome(forAll(.int) { x in forAll(never) { _ in true } }, length: 1, values: 3) == "vacuous")
        // Rejected values are not part of the domain.
        let even = Gen<Int> { source in
            let x = try Int(source.choose(upTo: 9))
            if x % 2 == 1 { throw Discard() }
            return x
        }
        #expect(outcome(forAll(even) { $0 % 2 == 0 }, length: 0, values: 1).contains("proved"))
    }

    /// The first counterexample in order is not the simplest: [0, 0, 9] comes before [9].
    @Test func findsTheSimplestCounterexample() {
        let lists = Gen.array(of: .int(in: 0...9))
        let report = examine(forAll(lists) { !$0.contains(9) }, exhaustively: Bound(length: 3, values: 10))
        #expect(report.evidence.first == "∀ fails for [9]")
        #expect(report.recording == [1, 9, 0])
        // Two elements at most, but the simplest is found late.
        let sums = examine(forAll(lists, lists) { $0.reduce(0, +) + $1.reduce(0, +) < 18 }, exhaustively: Bound(length: 3, values: 10))
        #expect(sums.evidence.first == "∀ fails for [], [9, 9]" || sums.evidence.first == "∀ fails for [9], [9]", "\(sums)")
        #expect(sums.notes == ["no simpler case within these limits fails"])
    }

    /// Both cases have the same length bound, and the longer recording comes first.
    @Test func laterCounterexamplesCanBeSimpler() {
        let number = Gen<Int> { source in
            try source.choose(upTo: 1) == 0
                ? Int(source.choose(upTo: 3) + source.choose(upTo: 3)) : Int(source.choose(upTo: 6))
        }
        let property = forAll(number) { $0 < 3 }
        let report = examine(property, exhaustively: Bound(length: 0, values: 1))
        #expect(report.recording == [1, 3])
        // Cut short after the first one, [0, 0, 3], which is the fourth case.
        let early = examine(property, exhaustively: Bound(length: 0, values: 1, cases: 4))
        #expect(early.recording == [0, 0, 3])
        #expect(early.notes == ["there may be a simpler one: the search was cut short"])
    }

    /// Against brute force: replay every shorter or smaller recording.
    @Test func theSimplestIsConfirmedByReplay() {
        let lists = Gen.array(of: .int(in: 0...3), count: 0...3)
        let property = forAll(lists) { xs in Set(xs).count < 3 || xs.last == 0 }
        let report = examine(property, exhaustively: Bound(length: 3, values: 4))
        var recordings: [[UInt64]] = [[]]
        for _ in 1...report.recording.count { recordings += recordings.flatMap { r in (0...3).map { r + [$0] } } }
        let failing = Set(recordings).filter { !examine(property, replaying: $0).passes }
            .map { examine(property, replaying: $0).recording }
        #expect(failing.contains(report.recording))
        #expect(!failing.contains { isSimpler($0, than: report.recording) })
    }

    @Test func reportsCanBeReplayed() {
        let property = forAll(.array(of: .int)) { xs in forAll(.int(in: 0...5)) { !xs.contains($0 + 1) } }
        let report = examine(property, exhaustively: Bound(length: 2, values: 6))
        #expect(report.evidence == ["∀ fails for [1]", "  ∀ fails for 0"])
        #expect(examine(property, replaying: report.recording).evidence == report.evidence)
        #expect("\(report)".contains("every case up to length 1 with 6 values"))
        #expect(!"\(report)".contains("seed"))
    }

    @Test func errorsAreCounterexamples() {
        let property = forAll(.array(of: .int)) { xs in if xs.count == 2 { throw Broken() } else { true } }
        let report = examine(property, exhaustively: Bound(length: 3, values: 3))
        #expect(report.headline.hasPrefix("threw Broken"))
        #expect(report.evidence == ["∀ [0, 0]"])
        #expect(throws: PropertyFailure.self) { try check(property, exhaustively: Bound(length: 3, values: 3)) }
        #expect(throws: Never.self) { try check(property, exhaustively: Bound(length: 1, values: 3)) }
    }

    @Test func equivalences() {
        func counters(wrongAt limit: Int, maxSteps: Int = 100) -> Property {
            equivalent(0, 0, maxSteps: maxSteps,
                afterAnySequenceOf: {
                    operation("add") { $0 += $0 == limit ? 2 : 1 } and: { $0 += 1 }
                    operation("subtract", when: { $0 > 0 }) { $0 -= 1 } and: { $0 -= 1 }
                },
                observing: {
                    query("value") { $0 } and: { $0 }
                })
        }
        #expect(outcome(counters(wrongAt: 3), length: 3, values: 1).contains("notRefuted"))
        let report = examine(counters(wrongAt: 3), exhaustively: Bound(length: 5, values: 1))
        #expect(report.evidence.first == "∀ fails for add(); add(); add(); add()")
        // The cap on steps is not a limit of the claim, so reaching it proves nothing.
        #expect(outcome(counters(wrongAt: 3, maxSteps: 2), length: 5, values: 1).contains("notRefuted"))
        // With no step at all, the condition cannot have held.
        #expect(outcome(counters(wrongAt: 3), length: 0, values: 1).contains("notRefuted"))
    }
}
