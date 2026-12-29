import Foundation
import PropertyExpectations
import Testing

@testable import PropertyTesting

private struct Broken: Error {}

private func verdict(_ property: some Proposition, seed: UInt64 = 1) -> Verdict? {
    if case .settled(let verdict) = examine(property, seed: seed).outcome { verdict } else { nil }
}

private func isVacuous(_ property: some Proposition) -> Bool {
    if case .vacuous = examine(property, seed: 1).outcome { true } else { false }
}

private let small = Gen.int(in: 0...9)

@Suite struct SourceTests {
    @Test func replayRepeatsTheChoices() throws {
        let gen = Gen.array(of: Gen.oneOf(.int, small))
        for index in 0..<200 {
            var random = Source(rng: SeededRNG(seed: 5, caseIndex: index))
            let value = try gen.run(&random)
            var replayed = Source(replaying: random.recording)
            #expect(try gen.run(&replayed) == value)
            #expect(replayed.recording == random.recording)
        }
    }

    @Test func anExhaustedRecordingGivesZeros() throws {
        var source = Source(replaying: [3])
        #expect(try [source.choose(upTo: 9), source.choose(upTo: 9), source.choose(upTo: 9)] == [3, 0, 0])
        #expect(source.recording == [3, 0, 0])
    }

    @Test func anOversizedChoiceIsClamped() throws {
        var source = Source(replaying: [50, 4])
        #expect(try source.choose(upTo: 9) == 9)
        #expect(source.recording == [9])
    }

    /// Arrays stop at the end of a recording, and any recording gives some value.
    @Test func anyRecordingIsAccepted() throws {
        let gen = Gen.array(of: .int)
        for index in 0..<200 {
            var rng = SeededRNG(seed: 6, caseIndex: index)
            var source = Source(replaying: (0..<rng.below(20)).map { _ in rng.next() >> UInt64(rng.below(64)) })
            _ = try gen.run(&source)
        }
        var empty = Source(replaying: [])
        #expect(try gen.run(&empty) == [])
    }

    @Test func aGeneratorThatNeverStopsIsDiscarded() {
        let endless = Gen<Int> { source in while true { _ = try source.choose(upTo: 1) } }
        let report = examine(forAll(endless) { _ in true }, seed: 1, cases: 2)
        guard case .gaveUp = report.outcome else { return #expect(Bool(false), "\(report)") }
    }
}

@Suite struct GenTests {
    /// Every range within -6...6, and all its values: each once, nearest to 0 first.
    @Test func integerRangesAreEnumeratedByDistanceFromZero() {
        for low in -6...6 {
            for high in low...6 {
                let values = (0...UInt64(high - low)).map { Gen.simplest($0, in: low...high) }
                #expect(Set(values) == Set(low...high) && values.count == high - low + 1)
                #expect(values.map(\.magnitude) == values.map(\.magnitude).sorted())
            }
        }
    }

    @Test func extremeIntegerRanges() {
        #expect(Gen.simplest(.max, in: .min ... .max) == .min)
        #expect(Gen.simplest(.max - 1, in: .min ... .max) == .max)
        #expect(Gen.simplest(.max, in: .min ... .max) == .min)
        #expect(Gen.simplest(UInt64(Int.max), in: 0 ... .max) == .max)
        #expect(Gen.simplest(1 << 63, in: .min ... 0) == .min)
        #expect(Gen.simplest(1 << 63, in: .min ... 1) == .min + 1)
        #expect(Gen.simplest(1 << 63 + 1, in: .min ... 1) == .min)
    }

    private func samples<T>(_ gen: Gen<T>) throws -> [T] {
        try (0..<2_000).map { index in
            var source = Source(rng: SeededRNG(seed: 8, caseIndex: index))
            return try gen.run(&source)
        }
    }

    @Test func generatorsReachWhatTheyShould() throws {
        #expect(Set(try samples(.int(in: -3...3))) == Set(-3...3))
        #expect(Set(try samples(.bool)) == [true, false])
        #expect(Set(try samples(.element(of: ["a", "b", "c"]))) == ["a", "b", "c"])
        #expect(Set(try samples(.oneOf(.int(in: 0...1), .int(in: 5...6)))) == [0, 1, 5, 6])
        #expect(Set(try samples(.array(of: .bool, count: 2...4)).map(\.count)) == [2, 3, 4])
        let any = Set(try samples(.int))
        #expect(any.isSuperset(of: [0, -1, 1, .min, .max]))
        #expect(any.contains { $0 > 1 << 40 } && any.contains { $0 < -(1 << 40) })
    }

    @Test func flatMapDependsOnTheFirstValue() throws {
        let gen = small.flatMap { n in Gen.array(of: .bool, count: n...n).map { (n, $0.count) } }
        for (n, count) in try samples(gen) { #expect(n == count) }
    }
}

@Suite struct VerdictOfChecksTests {
    @Test func theFourVerdicts() {
        #expect(verdict(forAll(in: 0..<5) { $0 < 5 }) == .proved)
        #expect(verdict(exists(small) { $0 == 7 }) == .proved)
        #expect(verdict(forAll(small) { $0 < 10 }) == .notRefuted)
        #expect(verdict(exists(small) { $0 == 10 }) == .notProved)
        #expect(verdict(forAll(small) { $0 < 9 }) == .refuted)
        #expect(verdict(exists(in: 0..<5) { $0 == 5 }) == .refuted)
    }

    @Test func negationSwapsThem() {
        #expect(verdict(!forAll(small) { $0 < 10 }) == .notProved)
        #expect(verdict(!exists(small) { $0 == 10 }) == .notRefuted)
        #expect(verdict(!forAll(small) { $0 < 9 }) == .proved)
        #expect(verdict(!exists(small) { $0 == 7 }) == .refuted)
    }

    @Test func nesting() {
        #expect(verdict(forAll(small) { x in exists(small) { y in x + y == 9 } }) == .notRefuted)
        #expect(verdict(forAll(small) { x in exists(small) { y in x + y == 10 } }) == .notProved)
        #expect(verdict(forAll(small) { x in exists(in: 0..<9) { y in x + y == 9 } }) == .refuted)
        // The order matters: no single x works for every y.
        #expect(verdict(exists(small) { x in forAll(small) { y in x + y == 9 } }) == .notProved)
        #expect(verdict(exists(small) { x in forAll(small) { y in x * y == 0 } }) == .notRefuted)
        // Each b has its own counterexample, so one shared sample would miss this.
        #expect(verdict(exists(in: 0..<10) { b in forAll(small) { y in y != b } }) == .refuted)
        #expect(verdict(forAll(small) { x in
            exists(in: 0..<10) { b in forAll(small) { y in y != b || x > 9 } }
        }) == .refuted)
    }

    @Test func aFailingCheckThrowsAndAPassingOneDoesNot() throws {
        try check(forAll(small) { $0 < 10 })
        #expect(throws: PropertyFailure.self) { try check(forAll(small) { $0 < 9 }) }
        #expect(throws: PropertyFailure.self) { try check(exists(small) { $0 == 10 }) }
        #expect(throws: PropertyFailure.self) { try check(!forAll(small) { $0 < 10 }) }
        #expect(throws: PropertyFailure.self) { try check(false) }
    }

    @Test func theRightSideIsNotEvaluatedNeedlessly() throws {
        #expect(verdict(forAll(.array(of: small)) { xs in !xs.isEmpty ==> xs[0] < 10 }) == .notRefuted)
        func broken() throws -> Property { throw Broken() }
        let shortAnd = try false.asProperty && broken()
        let shortOr = try true.asProperty || broken()
        #expect(verdict(shortAnd) == .refuted)
        #expect(verdict(shortOr) == .proved)
    }
}

@Suite struct NestedImplicationTests {
    /// Every combination of truth values, against the classical formulas.
    @Test func implicationGroupsToTheRight() {
        for p in [false, true] {
            for q in [false, true] {
                for r in [false, true] {
                    let chained = examine(p ==> q ==> r, seed: 1)
                    let toTheLeft = examine((p ==> q) ==> r, seed: 1)
                    #expect(chained.isRefuted == !(!p || !q || r))
                    #expect(toTheLeft.isRefuted == !(!(!p || q) || r))
                }
            }
        }
    }

    @Test func chainedPremises() {
        #expect(verdict(forAll(small, small, small) { x, y, z in x <= y ==> y <= z ==> x <= z }) == .notRefuted)
        let wrong = examine(forAll(small, small, small) { x, y, z in x <= y ==> y <= z ==> x < z }, seed: 1)
        #expect(wrong.evidence == ["∀ fails for 0, 0, 0"])
        // The second premise never holds together with the first.
        #expect(isVacuous(forAll(in: 0..<9) { x in x > 5 ==> x < 3 ==> false }))
    }

    @Test func implicationAsAPremise() {
        // If f never goes down between neighbours, it never goes down.
        let f = [0, 1, 1, 4, 9]
        let steps = forAll(in: 0..<4) { i in f[i] <= f[i + 1] }
        let ordered = forAll(in: 0..<5) { i in forAll(in: 0..<5) { j in i <= j ==> f[i] <= f[j] } }
        #expect(verdict(steps ==> ordered) == .proved)
    }
}

extension Report {
    fileprivate var isRefuted: Bool { if case .settled(.refuted) = outcome { true } else { false } }
}

@Suite struct VacuityTests {
    @Test func whatIsNeverExercisedFails() {
        #expect(isVacuous(forAll(in: 0..<0) { _ in true }))
        #expect(isVacuous(!exists(in: 0..<0) { _ in true }))
        #expect(isVacuous(forAll(small) { _ in forAll(in: [Int]()) { _ in false } }))
        #expect(isVacuous(forAll(in: 0..<5) { x in x > 5 ==> false }))
        #expect(isVacuous(forAll(in: 0..<5) { x in
            if x >= 0 { throw Discard() }
            return true
        }))
        #expect(isVacuous(false ==> true))
        #expect(isVacuous(!(!(false ==> true))))
        // One part being exercised does not excuse another.
        #expect(isVacuous(forAll(in: 0..<5) { $0 < 5 } && forAll(in: 0..<0) { _ in true }))
        #expect(isVacuous(forAll(in: 0..<5) { x in (x > 1 ==> x > 0) && (x > 7 ==> x > 0) }))
    }

    @Test func anInnerDomainMayBeEmptySometimes() {
        #expect(verdict(forAll(in: 0..<5) { n in forAll(in: 0..<n) { $0 < n } }) == .proved)
        #expect(verdict(forAll(.array(of: small)) { xs in forAll(in: xs) { $0 < 10 } }) == .notRefuted)
    }

    @Test func aFalseLeftSideIsADiscard() {
        let report = examine(forAll(small) { x in x == 0 ==> x < 1 }, seed: 1, cases: 1_000)
        #expect(report.passes)
        #expect(report.cases == 1_000)
        #expect(report.discards > 5_000)
    }

    /// Not a witness, or `exists` of an implication would nearly always hold.
    @Test func aFalseLeftSideIsNoWitness() {
        #expect(verdict(exists(small) { x in x > 5 ==> x > 9 }) == .notProved)
    }

    /// But it can be a counterexample: ∀x. !(P ==> Q) says that P always holds.
    @Test func aFalseLeftSideCanRefute() {
        #expect(verdict(forAll(small) { x in !(x < 5 ==> x > 20) }) == .refuted)
        #expect(verdict(!exists(small) { x in x < 5 ==> x > 20 }) == .refuted)
        #expect(verdict(forAll(small) { x in !(x < 10 ==> x > 20) }) == .notRefuted)
    }

    @Test(arguments: [false, true])
    func tooManyDiscardsFail(negated: Bool) {
        let property = forAll(.int(in: 0...200)) { x in x == 0 ==> x == 0 }
        let report = examine(negated ? !property : property, seed: 1)
        guard case .gaveUp = report.outcome else { return #expect(Bool(false), "\(report)") }
        #expect(!report.passes)
        #expect(report.discards == 10_001)
    }

    @Test(arguments: [false, true])
    func aThrownErrorFails(negated: Bool) {
        let property = forAll(small) { x in
            if x > 3 { throw Broken() }
            return true
        }
        let report = examine(negated ? !property : property, seed: 1)
        guard case .threw(let error) = report.outcome else { return #expect(Bool(false), "\(report)") }
        #expect(error is Broken)
    }
}

@Suite struct ShrinkingTests {
    /// The shrunk values, as the report shows them.
    private func shrunk(_ property: some Proposition, seed: Int) -> String {
        let report = examine(property, seed: UInt64(seed))
        return report.passes ? "passed" : report.evidence.joined(separator: " / ")
    }

    @Test(arguments: 0..<20)
    func knownMinima(seed: Int) {
        let ints = Gen.array(of: .int)
        #expect(shrunk(forAll(.int) { $0 < 1_000 }, seed: seed) == "∀ fails for 1000")
        #expect(shrunk(forAll(.int) { $0 > -1_000 }, seed: seed) == "∀ fails for -1000")
        #expect(shrunk(forAll(ints) { $0.count < 5 }, seed: seed) == "∀ fails for [0, 0, 0, 0, 0]")
        #expect(shrunk(forAll(ints) { $0 == $0.sorted() }, seed: seed) == "∀ fails for [0, -1]")
        #expect(shrunk(forAll(.array(of: small)) { Set($0).count == $0.count }, seed: seed)
            == "∀ fails for [0, 0]")
        #expect(shrunk(forAll(.array(of: .int(in: 0...100))) { $0.reduce(0, +) < 77 }, seed: seed)
            == "∀ fails for [77]")
        #expect(shrunk(forAll(small, small) { $0 != $1 }, seed: seed) == "∀ fails for 0, 0")
    }

    /// A length chosen up front, instead of the library's own array.
    @Test(arguments: 0..<20)
    func lengthPrefixedArrays(seed: Int) {
        let gen = small.flatMap { n in Gen.array(of: small, count: n...n) }
        #expect(shrunk(forAll(gen) { !$0.contains(7) }, seed: seed) == "∀ fails for [7]")
    }

    @Test(arguments: 0..<20)
    func nestedCounterexamples(seed: Int) {
        // Both quantifiers shrink, although the second depends on the first.
        #expect(shrunk(forAll(small) { x in forAll(.array(of: small)) { !$0.contains(x) || x < 3 } }, seed: seed)
            == "∀ fails for 3 /   ∀ fails for [3]")
        // Under a negation, the refuter picks the witness.
        #expect(shrunk(!exists(small) { x in exists(small) { y in x + y == 9 } }, seed: seed)
            == "∃ holds for 0 /   ∃ holds for 9")
        // The first part passes, but its choices must not disturb the second.
        #expect(shrunk(forAll(small) { $0 < 10 } && forAll(small) { $0 < 5 }, seed: seed) == "∀ fails for 5")
        #expect(shrunk(forAll(small) { x in exists(in: 0..<x) { _ in false } }, seed: seed)
            == "∀ fails for 0 /   ∃ holds for none of 0")
    }

    @Test(arguments: 0..<20)
    func errorsShrinkToo(seed: Int) {
        let property = forAll(small) { x in
            forAll(.array(of: small)) { xs in
                if xs.count > x, x > 1 { throw Broken() }
                return true
            }
        }
        #expect(shrunk(property, seed: seed) == "∀ 2 /   ∀ [0, 0, 0]")
    }

    /// A source that made these choices.
    private func source(of choices: [UInt64]) -> Source {
        var source = Source(replaying: choices)
        for _ in choices { _ = try! source.choose(upTo: .max) }
        return source
    }

    @Test func everyAcceptedStepIsStrictlySimpler() {
        var last: [UInt64] = (0..<40).map { $0 * 31 }
        let start = last
        let result = shrink(source(of: start), limit: 100_000) { candidate in
            guard candidate.reduce(0, +) >= 500 else { return nil }
            #expect(isSimpler(candidate, than: last))
            last = candidate
            return source(of: candidate)
        }
        #expect(result.recording == [500])
        #expect(result.stoppedBy == nil)
    }

    /// Two toggles can go, but neither can alone, and they are not neighbours.
    @Test func superfluousPairsAreRemoved() throws {
        let steps = Gen.array(of: Gen<String> { source in
            switch try source.choose(upTo: 4) {
            case 0: "toggle"
            case 2: "work \(try source.choose(upTo: 2))"
            case 4: "end"
            default: "other"
            }
        })
        /// The steps, if they are only toggles and work 2, with one end, and balanced.
        func failing(_ choices: [UInt64]) -> Source? {
            var source = Source(replaying: choices)
            guard let found = try? steps.run(&source), found.last == "end", found.contains("work 2") else { return nil }
            let toggles = found.filter { $0 == "toggle" }.count
            let work = found.filter { $0 == "work 2" }.count
            return toggles % 2 == 0 && toggles + work + 1 == found.count ? source : nil
        }
        let start = try #require(failing([1, 0, 1, 2, 2, 1, 0, 1, 4, 0]))
        #expect(shrink(start, limit: 10_000, failing: failing).recording == [1, 2, 2, 1, 4, 0])
    }

    /// No part of [1], [2] fails, but one other step does. Its recording is longer.
    /// It is modelled on a step of the first failing case, so there has to be one of
    /// its kind, which seed 11 does not have.
    @Test(arguments: Array(0..<11) + Array(12..<20))
    func twoElementsAreReplacedByOne(seed: Int) {
        let steps = Gen<[Int]> { source in
            switch try source.choose(upTo: 2) {
            case 0: [1]
            case 1: [2]
            default: [3, Int(try source.choose(upTo: 1)), Int(try source.choose(upTo: 1)), Int(try source.choose(upTo: 1))]
            }
        }
        let property = forAll(.array(of: steps)) { steps in
            !(steps.contains([3, 1, 1, 1]) || steps.contains([1]) && steps.contains([2]))
        }
        #expect(examine(property, seed: UInt64(seed)).evidence.first == "∀ fails for [[3, 1, 1, 1]]")
    }

    /// Neither a flaky property nor a generator that asks for more may loop forever.
    @Test(arguments: 0..<20)
    func shrinkingTerminates(seed: Int) {
        var rng = SeededRNG(seed: UInt64(seed))
        let result = shrink(source(of: (0..<20).map { $0 * 31 }), limit: 1_000_000) { candidate in
            rng.below(3) == 0 ? source(of: candidate + Array(repeating: 9, count: rng.below(3))) : nil
        }
        #expect(result.stoppedBy == nil)
    }

    @Test func theLimitIsKeptAndReported() {
        let property = forAll(.array(of: .int)) { $0.count < 5 }
        func report(limit: Int) -> String {
            do { try check(property, seed: 1, shrinkLimit: limit) } catch { return "\(error)" }
            return "passed"
        }
        #expect(report(limit: 3).contains("in 3 runs (stopped at shrinkLimit, may not be minimal)"))
        #expect(report(limit: 0).contains("in 0 runs (stopped at shrinkLimit, may not be minimal)"))
        #expect(!report(limit: 20_000).contains("shrinkLimit"))
    }

    @Test func shrinkingStopsWhenTheTimeIsUp() throws {
        let property = forAll(.array(of: .int)) { $0.count < 5 }
        do {
            try check(property, seed: 1, shrinkFor: .zero)
            Issue.record("passed")
        } catch { #expect("\(error)".contains("in 0 runs (stopped at shrinkFor, may not be minimal)")) }
        let relaxed = examine(property, seed: 1, shrinkFor: .seconds(3600))
        #expect(relaxed.description == examine(property, seed: 1).description)
    }

    /// Shrinking can take long, so a slow check says early what it has found.
    @Test func slowChecksShowACounterexampleBeforeShrinkingEnds() throws {
        let property = forAll(.array(of: .int)) { $0.count < 5 }
        var texts: [String] = []
        let report = examine(property, seed: 1, announceAfter: .zero) { texts.append($0) }
        #expect(texts.count == 1)
        let text = try #require(texts.first)
        #expect(text.contains("still shrinking") && text.contains("refuted\n  ∀ fails for [") && text.contains("seed 1"))
        // It can be replayed, and it is not the final one.
        #expect(text.contains("replaying: [") && !text.contains("replaying: \(report.recording)"))
        texts = []
        _ = examine(property, seed: 1, announceAfter: .seconds(3600)) { texts.append($0) }
        #expect(texts.isEmpty)
    }

    /// The pattern in the README: definitions, and later parts that refer to them.
    @Test(arguments: 0..<40)
    func unusedDefinitionsAreRemoved(seed: Int) throws {
        struct Function: CustomStringConvertible {
            let work: Int, calls: [Int]
            var description: String { "\(work)\(calls)" }
        }
        let functions = Gen.steps(from: 0, count: 1...6) { earlier, source -> Function? in
            let work = Int(try source.choose(upTo: 9))
            // How far back each called function is. The numbers are always drawn, also for the first function.
            let calls = try Gen.array(of: .int(in: 1...5), count: 0...2).run(&source).map { earlier - $0 }.filter { $0 >= 0 }
            earlier += 1
            return Function(work: work, calls: calls)
        }
        let programs = Gen<(functions: [Function], main: [Int])> { source in
            let functions = try functions.run(&source).steps
            return (functions, try Gen.array(of: .element(of: functions.indices.reversed()), count: 1...4).run(&source))
        }
        /// Main calls a function that does 7 and calls one that does 5.
        let property = forAll(programs) { program in
            !program.main.contains { index in
                let function = program.functions[index]
                return function.work == 7 && function.calls.contains { program.functions[$0].work == 5 }
            }
        }
        #expect(examine(property, seed: UInt64(seed), cases: 10_000).evidence.first
            == "∀ fails for (functions: [5[], 7[0]], main: [1])")
    }

    /// The same with plain numbers from the front, which change when an earlier function goes.
    @Test(arguments: 0..<20)
    func removingADefinitionRenumbersTheOthers(seed: Int) {
        let programs = Gen<(functions: [Int], main: [Int])> { source in
            let functions = try Gen.array(of: .int(in: 0...9), count: 1...6).run(&source)
            return (functions, try Gen.array(of: .element(of: Array(functions.indices)), count: 1...4).run(&source))
        }
        /// Main calls a function that does 7 right after one that does 5.
        let property = forAll(programs) { program in
            let work = program.main.map { program.functions[$0] }
            return !zip(work, work.dropFirst()).contains { $0 == (5, 7) }
        }
        let evidence = examine(property, seed: UInt64(seed), cases: 10_000, shrinkLimit: 2_000).evidence.first
        #expect(evidence == "∀ fails for (functions: [5, 7], main: [0, 1])"
            || evidence == "∀ fails for (functions: [7, 5], main: [1, 0])")
    }

    /// Zeros at the end make no difference, since replay reads 0 there anyway.
    @Test func nothingIsReplayedTwice() {
        var seen: Set<[UInt64]> = []
        let start: [UInt64] = [3, 0, 0, 7, 0, 1, 7, 0, 0, 0, 0, 0]
        let result = shrink(source(of: start), limit: 100_000) { candidate in
            var key = candidate
            while key.last == 0 { key.removeLast() }
            #expect(seen.insert(key).inserted, "\(candidate) again")
            // Like a generator that always makes 12 choices.
            let padded = candidate + Array(repeating: 0, count: max(0, 12 - candidate.count))
            return padded.reduce(0, +) >= 10 ? source(of: padded) : nil
        }
        #expect(result.recording == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 10])
    }

    /// Runs one random instruction. Nil if it is not possible.
    private static func instruction(_ registers: inout [Int], _ source: inout Source) throws -> String? {
        let kind = try source.choose(upTo: 3)
        let (a, b) = (Int(try source.choose(upTo: 3)), Int(try source.choose(upTo: 3)))
        switch kind {
        case 0: registers[a] = Int(try source.choose(upTo: 8))
        case 1: registers[a] += registers[b]
        case 2: registers[a] /= 2
        default:
            registers[a] -= registers[b]
            // `Gen.steps` has to undo this.
            guard registers[a] > 0 else { return nil }
        }
        return "\(kind) \(a) \(b) \(registers[a])"
    }

    /// Halving to 3 is planted as the bug. The numbers after the program do not matter.
    private func shrunkProgram(
        seed: Int, _ steps: @escaping @Sendable ([Int], inout Source) throws -> [String]
    ) -> Report {
        let programs = Gen<[String]> { source in
            let registers = try (0..<16).map { _ in Int(try source.choose(upTo: 8)) }
            let result = try steps(registers, &source)
            for _ in 0..<40 { _ = try source.choose(upTo: 63) }
            return result
        }
        return examine(forAll(programs) { !$0.contains { $0.hasPrefix("2") && $0.hasSuffix(" 3") } }, seed: UInt64(seed))
    }

    /// Here shrinking does not know where a step begins and ends.
    @Test(arguments: 0..<10)
    func handWrittenLoopsShrinkWithinTheLimit(seed: Int) throws {
        let report = shrunkProgram(seed: seed) { registers, source in
            var registers = registers
            var steps: [String] = []
            for _ in 0..<(try source.choose(upTo: 7) + 1) {
                var changed = registers
                guard let step = try Self.instruction(&changed, &source) else { continue }
                registers = changed
                steps.append(step)
            }
            return steps
        }
        let steps = try #require(report.evidence.first).components(separatedBy: ", ")
        // The register is a 6 or 7 from the start, or a step before makes it one.
        #expect(steps.count <= 2, "\(report)")
        #expect(!report.description.contains("shrinkLimit"), "\(report)")
    }

    @Test(arguments: 0..<20)
    func dependentStepsShrinkWithinTheLimit(seed: Int) throws {
        let report = shrunkProgram(seed: seed) { registers, source in
            try Gen.steps(from: registers, count: 1...8, Self.instruction).run(&source).steps
        }
        let steps = try #require(report.evidence.first).components(separatedBy: ", ")
        #expect(steps.count <= 2, "\(report)")
        #expect(!report.description.contains("shrinkLimit"), "\(report)")
    }

    /// Steps can be removed from the longest list without disturbing what is drawn after it.
    @Test(arguments: 0..<20, [0, 1])
    func fullListsOfStepsShrink(seed: Int, fewest: Int) {
        let steps = Gen<[Int]> { source in
            let steps = Gen.steps(from: 0, count: fewest...4) { state, source in
                state += 1
                return Int(try source.choose(upTo: 9))
            }
            return try steps.run(&source).steps + [100 + Int(source.choose(upTo: 9))]
        }
        #expect(shrunk(forAll(steps) { !($0.contains(7) && $0.last == 103) }, seed: seed) == "∀ fails for [7, 103]")
    }

    @Test func impossibleStepsLeaveTheStateAlone() throws {
        let steps = Gen.steps(from: 0, count: 5...5) { state, source in
            state += 1
            return try source.choose(upTo: 1) == 1 ? state : nil
        }
        var source = Source(replaying: [1, 1, 1, 0, 1, 1, 1, 0, 1, 1])
        let (list, state) = try steps.run(&source)
        #expect(list == [1, 2, 3])
        #expect(state == 3)
    }

    @Test func aDifferentFailureIsReported() {
        let property = forAll(small) { x in
            if x == 1 { throw Broken() }
            return x < 5
        }
        let reports = (0..<20).map { examine(property, seed: $0) }
        #expect(reports.contains { $0.description.contains("before shrinking, it was refuted") })
    }
}

/// The README's first example, on dictionaries whose write is broken.
@Suite struct ReadOverWriteTests {
    typealias Write = @Sendable (inout [Int: Int], Int, Int) -> Void

    private func readOverWrite(keys: Gen<Int>, _ write: @escaping Write) -> Property {
        let dictionaries = Gen.array(of: keys).map { Dictionary($0.map { ($0, $0) }, uniquingKeysWith: { $1 }) }
        return forAll(dictionaries, keys, keys, .int) { d, k, j, v in
            var updated = d
            write(&updated, k, v)
            return equal(updated[j], j == k ? v : d[j])
        }
    }

    /// Wrong only when j == k, and k is there already.
    private let ignoresOverwrite: Write = { d, k, v in if d[k] == nil { d[k] = v } }
    /// Wrong only when j != k.
    private let clearsNeighbour: Write = { d, k, v in d[k] = v; d[k + 1] = nil }

    @Test(arguments: 0..<20)
    func bothBranchesAreTested(seed: Int) {
        let keys = Gen.int(in: 0...9)
        #expect(examine(readOverWrite(keys: keys) { $0[$1] = $2 }, seed: UInt64(seed)).passes)
        #expect(examine(readOverWrite(keys: keys, ignoresOverwrite), seed: UInt64(seed)).evidence.first
            == "∀ fails for [0: 0], 0, 0, -1")
        #expect(examine(readOverWrite(keys: keys, clearsNeighbour), seed: UInt64(seed)).evidence.first
            == "∀ fails for [1: 1], 0, 1, 0")
    }

    /// Why the example does not draw its keys from `.int`.
    @Test func wideKeysMissTheOverwriteBug() {
        let missed = (0..<20).count { examine(readOverWrite(keys: .int, ignoresOverwrite), seed: UInt64($0)).passes }
        #expect(missed > 0)
    }
}

@Suite struct ReplayTests {
    private let property = forAll(.array(of: small)) { xs in equal(xs, xs.sorted()) }

    /// Pinned, since hashing is seeded per process: iterating over a Set would
    /// change this between runs of the tests, not within one. It has to be updated
    /// when the generators or the shrinker change.
    @Test func pinnedReport() {
        #expect(examine(property, seed: 3).description == """
            refuted
              ∀ fails for [1, 0]
                ≡ left:  [1, 0]
                  right: [0, 1]
              seed 3, 1 cases, 0 discards
              shrunk from 17 to 5 choices in 48 runs
              replaying: [1, 1, 1, 0, 0]
            """)
    }

    @Test func aSeedRepeatsTheRun() {
        #expect(examine(property, seed: 9).description == examine(property, seed: 9).description)
        #expect(examine(property, seed: 9).description != examine(property, seed: 10).description)
        #expect(examine(property).seed != examine(property).seed)
    }

    @Test func aRecordingRepeatsTheCounterexample() {
        let report = examine(property, seed: 3)
        let again = examine(property, seed: 3, replaying: report.recording)
        #expect(again.evidence == report.evidence)
        #expect(!again.passes)
        // After a fix, the same recording passes.
        #expect(examine(forAll(.array(of: small)) { _ in true }, replaying: report.recording).passes)
    }

    @Test func expectRecordsAnIssue() {
        withKnownIssue { expect(forAll(small) { $0 < 9 }) } matching: {
            $0.comments.contains { "\($0)".contains("fails for 9") }
        }
        expect(forAll(small) { $0 < 10 })
    }
}

/// A false ∃x ∀y should not pass because one of many x got lucky.
@Suite struct WitnessTests {
    /// For every x, one y in 200 is a counterexample. A search of 1,000 misses it for 1 in 150 x.
    private static let x = Gen<Int> { try Int($0.choose(upTo: 999_999)) }
    private static let y = Gen<Int> { try Int($0.choose(upTo: 199_999)) }
    private static func holds(_ x: Int, _ y: Int) -> Bool { (x + y) % 200 != 0 }

    @Test(arguments: 0..<10) func luckyWitnessesAreFound(seed: Int) {
        let claim = exists(Self.x) { x in forAll(Self.y) { Self.holds(x, $0) } }
        let dual = !forAll(Self.x) { x in exists(Self.y) { !Self.holds(x, $0) } }
        let finite = exists(in: 0..<1_000) { x in forAll(Self.y) { Self.holds(x, $0) } }
        let finiteDual = !forAll(in: 0..<1_000) { x in exists(Self.y) { !Self.holds(x, $0) } }
        for property in [claim, dual, finite, finiteDual] {
            #expect(!examine(property, seed: UInt64(seed)).passes)
        }
    }

    @Test func confirmationDrawsFreshValues() {
        final class Seen { var values: Set<Int> = [] }
        let seen = Seen()
        let wide = Gen<Int> { try Int($0.choose(upTo: 1 << 60)) }
        #expect(examine(exists(.bool) { _ in forAll(wide) { seen.values.insert($0); return true } }, seed: 1, cases: 50).passes)
        #expect(seen.values.count == 550)
    }

    /// Only the refuter's search is longer, and only once per witness.
    @Test func trueWitnessesAreConfirmedOnce() {
        final class Counter { var calls = 0 }
        func calls(_ property: (Counter) -> Property) -> Int {
            let counter = Counter()
            #expect(examine(property(counter), seed: 1, cases: 100).passes)
            return counter.calls
        }
        #expect(calls { c in exists(Self.x) { _ in forAll(Self.y) { _ in c.calls += 1; return true } } } == 1_100)
        #expect(calls { c in !forAll(Self.x) { _ in exists(Self.y) { _ in c.calls += 1; return false } } } == 1_100)
        #expect(calls { c in exists(in: 0..<3) { _ in forAll(Self.y) { _ in c.calls += 1; return true } } } == 1_300)
        // A witness that needs no search for a counterexample is not tried again.
        #expect(calls { c in exists(Self.x) { _ in c.calls += 1; return true } } == 1)
        // A nested witness gets its own confirmation, not a share of the outer one: 100 values
        // of y, then 1,000 more, and for each of them 100 and then 1,000 values of w.
        #expect(calls { c in
            exists(in: 0..<1) { _ in
                forAll(Self.y) { _ in exists(in: 0..<1) { _ in forAll(Self.y) { _ in c.calls += 1; return true } } }
            }
        } == 1_100 * 1_100)
        // Nor is the ordinary alternation.
        #expect(calls { c in forAll(Self.x) { _ in exists(Self.y) { _ in c.calls += 1; return true } } } == 100)
    }
}

/// `Discard` restricts the domain, and the report says how often.
@Suite struct RejectionTests {
    @Test func rejectedElementsAreCounted() {
        func body(_ x: Int) throws -> Bool { if x == 1 { throw Discard() } else { x != 1 } }
        let all = examine(forAll(in: 0..<3, body))
        #expect(all.headline == "proved" && all.discards == 1)
        #expect(all.evidence == ["∀ holds for all 2 that were not rejected"])
        let none = examine(exists(in: 0..<3) { x in try !body(x) })
        #expect(none.headline == "refuted" && none.discards == 1)
        #expect(none.evidence == ["∃ holds for none of 2 that were not rejected"])
        #expect(examine(forAll(in: 0..<3) { _ -> Bool in throw Discard() }).passes == false)
    }
}
