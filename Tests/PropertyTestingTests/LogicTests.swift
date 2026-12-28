import Testing

@testable import PropertyTesting

/// A random formula over small numbers, which can be decided by brute force.
private indirect enum Sentence {
    /// (sum of all variables in scope, weighted, plus shift) mod 3 < bound
    case atom(weights: [Int], shift: Int, bound: Int)
    case not(Sentence)
    case and(Sentence, Sentence)
    case or(Sentence, Sentence)
    case implies(Sentence, Sentence)
    /// The variable ranges over `0..<size`, enumerated or sampled.
    case quantified(Quantifier, size: Int, isSampled: Bool, Sentence)

    static func random(
        _ rng: inout SeededRNG, depth: Int, quantifiers: Int, sampling: Bool, implications: Bool
    ) -> Sentence {
        func next(_ rng: inout SeededRNG, _ quantifiers: Int) -> Sentence {
            random(&rng, depth: depth - 1, quantifiers: quantifiers, sampling: sampling, implications: implications)
        }
        if depth == 0 || rng.below(8) == 0 {
            return .atom(weights: (0..<4).map { _ in rng.below(3) }, shift: rng.below(3), bound: rng.below(4))
        }
        if quantifiers > 0, rng.below(2) == 0 {
            let isSampled = sampling && rng.below(3) > 0
            return .quantified(
                rng.pick([.forAll, .exists]), size: isSampled ? 1 + rng.below(3) : rng.below(4),
                isSampled: isSampled, next(&rng, quantifiers - 1))
        }
        switch rng.below(implications ? 4 : 3) {
        case 0: return .not(next(&rng, quantifiers))
        case 1: return .and(next(&rng, quantifiers), next(&rng, quantifiers))
        case 2: return .or(next(&rng, quantifiers), next(&rng, quantifiers))
        default: return .implies(next(&rng, quantifiers), next(&rng, quantifiers))
        }
    }

    /// The classical truth value.
    func isTrue(_ scope: [Int] = []) -> Bool {
        switch self {
        case .atom(let weights, let shift, let bound):
            return (zip(weights, scope).reduce(shift) { $0 + $1.0 * $1.1 }) % 3 < bound
        case .not(let p): return !p.isTrue(scope)
        case .and(let p, let q): return p.isTrue(scope) && q.isTrue(scope)
        case .or(let p, let q): return p.isTrue(scope) || q.isTrue(scope)
        case .implies(let p, let q): return !p.isTrue(scope) || q.isTrue(scope)
        case .quantified(.forAll, let size, _, let p): return (0..<size).allSatisfy { p.isTrue(scope + [$0]) }
        case .quantified(.exists, let size, _, let p): return (0..<size).contains { p.isTrue(scope + [$0]) }
        }
    }

    /// The same formula in the library.
    func property(_ scope: [Int] = []) -> Property {
        switch self {
        case .atom: return isTrue(scope).asProperty
        case .not(let p): return !p.property(scope)
        case .and(let p, let q): return p.property(scope) && q.property(scope)
        case .or(let p, let q): return p.property(scope) || q.property(scope)
        case .implies(let p, let q): return p.property(scope) ==> q.property(scope)
        case .quantified(.forAll, let size, true, let p):
            return forAll(.int(in: 0...size - 1)) { p.property(scope + [$0]) }
        case .quantified(.exists, let size, true, let p):
            return exists(.int(in: 0...size - 1)) { p.property(scope + [$0]) }
        case .quantified(.forAll, let size, false, let p):
            return forAll(in: 0..<size) { p.property(scope + [$0]) }
        case .quantified(.exists, let size, false, let p):
            return exists(in: 0..<size) { p.property(scope + [$0]) }
        }
    }
}

/// The evaluator against classical logic, on random formulas.
@Suite struct LogicTests {
    private struct Tally {
        var outcomes: [String: Int] = [:]
        subscript(_ name: String) -> Int { outcomes[name] ?? 0 }
    }

    /// Formulas per part. The parts are test cases, so that they run in parallel.
    private static let size = 200

    private func compare(sampling: Bool, implications: Bool, part: Int) -> Tally {
        var tally = Tally()
        for index in part * Self.size..<(part + 1) * Self.size {
            var rng = SeededRNG(seed: 11, caseIndex: index)
            let sentence = Sentence.random(
                &rng, depth: 5, quantifiers: 3, sampling: sampling, implications: implications)
            let truth = sentence.isTrue()
            let report = examine(sentence.property(), seed: UInt64(index), cases: 200)
            switch report.outcome {
            case .settled(let verdict):
                tally.outcomes["\(verdict)", default: 0] += 1
                #expect(verdict != .proved || truth, "proved a false formula: \(sentence)")
                #expect(verdict != .refuted || !truth, "refuted a true formula: \(sentence)")
                // The domains are tiny, so 200 samples should not miss anything.
                #expect(!verdict.passes || truth, "passed a false formula: \(sentence)")
                if !implications {
                    #expect(verdict.passes == truth, "\(verdict), but the truth is \(truth): \(sentence)")
                }
                if !sampling { #expect(verdict == (truth ? .proved : .refuted), "\(sentence)") }
            case .vacuous: tally.outcomes["vacuous", default: 0] += 1
            case .gaveUp: tally.outcomes["gaveUp", default: 0] += 1
            case .cutShort: Issue.record("this is not an exhaustive check")
            case .neverEnabled: Issue.record("there are no operations")
            case .missingIssues, .tooFew: Issue.record("there are no known issues or classes")
            case .threw(let error): Issue.record(error)
            }
        }
        return tally
    }

    @Test(arguments: 0..<4) func finiteFormulasAreDecided(part: Int) {
        let tally = compare(sampling: false, implications: true, part: part)
        #expect(tally["proved"] > 20 && tally["refuted"] > 20, "\(tally)")
    }

    @Test(arguments: 0..<4) func sampledFormulasMatchTheTruth(part: Int) {
        let tally = compare(sampling: true, implications: false, part: part)
        for verdict in Verdict.allCases { #expect(tally["\(verdict)"] > 5, "\(tally)") }
    }

    @Test(arguments: 0..<4) func sampledImplicationsAreSound(part: Int) {
        let tally = compare(sampling: true, implications: true, part: part)
        for verdict in Verdict.allCases { #expect(tally["\(verdict)"] > 5, "\(tally)") }
    }

    /// Over whole domains, an exhaustive check must decide a formula, whatever it nests.
    /// With too few values it may be unsure, but not wrong.
    @Test(arguments: 0..<4, [2, 3]) func exhaustiveChecksMatchTheTruth(part: Int, values: Int) {
        var tally = Tally()
        for index in part * Self.size..<(part + 1) * Self.size {
            for implications in [false, true] {
                var rng = SeededRNG(seed: 12, caseIndex: index)
                let sentence = Sentence.random(
                    &rng, depth: 5, quantifiers: 3, sampling: true, implications: implications)
                let truth = sentence.isTrue()
                let report = examine(sentence.property(), exhaustively: Bound(length: 0, values: values))
                guard case .settled(let verdict) = report.outcome else {
                    guard case .vacuous = report.outcome else { Issue.record("\(report)"); continue }
                    tally.outcomes["vacuous", default: 0] += 1
                    continue
                }
                tally.outcomes["\(verdict)", default: 0] += 1
                #expect(verdict != .proved || truth, "proved a false formula: \(sentence)")
                #expect(verdict != .refuted || !truth, "refuted a true formula: \(sentence)")
                if values == 3, !implications { #expect(verdict == (truth ? .proved : .refuted), "\(sentence)") }
                if values == 3 { #expect(!verdict.passes || truth, "\(sentence)") }
            }
        }
        #expect(tally["proved"] > 20 && tally["refuted"] > 20, "\(tally)")
        if values == 2 { #expect(tally["notProved"] > 5 && tally["notRefuted"] > 5, "\(tally)") }
    }
}
