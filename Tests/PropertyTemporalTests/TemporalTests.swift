import Testing

@testable import PropertyTemporal
@testable import PropertyTesting

/// A random formula of temporal logic, with its textbook meaning on finite traces.
private indirect enum Sentence {
    case below(Int)
    case not(Sentence), and(Sentence, Sentence), or(Sentence, Sentence), implies(Sentence, Sentence)
    case always(Sentence), eventually(Sentence), next(Sentence), until(Sentence, Sentence)
    /// Every step, or some step, goes up.
    case alwaysRises, eventuallyRises

    static func random(_ rng: inout SeededRNG, depth: Int) -> Sentence {
        if depth == 0 || rng.below(6) == 0 { return .below(rng.below(4)) }
        func sub() -> Sentence { random(&rng, depth: depth - 1) }
        switch rng.below(10) {
        case 0: return .not(sub())
        case 1: return .and(sub(), sub())
        case 2: return .or(sub(), sub())
        case 3: return .implies(sub(), sub())
        case 4: return .always(sub())
        case 5: return .eventually(sub())
        case 6: return .next(sub())
        case 7: return .alwaysRises
        case 8: return .eventuallyRises
        default: return .until(sub(), sub())
        }
    }

    /// LTLf, where `next` needs a next state.
    func holds(_ trace: ArraySlice<Int>) -> Bool {
        let rest = trace.dropFirst()
        switch self {
        case .below(let bound): return trace.first! < bound
        case .not(let p): return !p.holds(trace)
        case .and(let p, let q): return p.holds(trace) && q.holds(trace)
        case .or(let p, let q): return p.holds(trace) || q.holds(trace)
        case .implies(let p, let q): return !p.holds(trace) || q.holds(trace)
        case .always(let p): return p.holds(trace) && (rest.isEmpty || holds(rest))
        case .eventually(let p): return p.holds(trace) || (!rest.isEmpty && holds(rest))
        case .next(let p): return !rest.isEmpty && p.holds(rest)
        case .until(let p, let q): return q.holds(trace) || (p.holds(trace) && !rest.isEmpty && holds(rest))
        case .alwaysRises: return zip(trace, rest).allSatisfy { $0 < $1 }
        case .eventuallyRises: return zip(trace, rest).contains { $0 < $1 }
        }
    }

    var temporal: Temporal<Int> {
        switch self {
        case .below(let bound): atom { $0 < bound }
        case .not(let p): ¬p.temporal
        case .and(let p, let q): p.temporal ∧ q.temporal
        case .or(let p, let q): p.temporal ∨ q.temporal
        case .implies(let p, let q): p.temporal ⇒ q.temporal
        case .always(let p): □p.temporal
        case .eventually(let p): ◇p.temporal
        case .next(let p): ○p.temporal
        case .until(let p, let q): p.temporal.until(q.temporal)
        case .alwaysRises: □(step { $0 < $1 })
        case .eventuallyRises: ◇(step { $0 < $1 })
        }
    }
}

private func judge(_ p: Temporal<Int>, on trace: [Int], isComplete: Bool) throws -> Verdict {
    let formula = try p.formula(Suffix(states: trace[...], isComplete: isComplete))
    return try Evaluator(seed: 0, cases: 1).evaluate(formula).verdict
}

@Suite struct TemporalLogicTests {
    @Test(arguments: 0..<4)
    func agreesWithFiniteTraceLogic(part: Int) throws {
        var tally: [Verdict: Int] = [:]
        for index in part * 500..<(part + 1) * 500 {
            var rng = SeededRNG(seed: 21, caseIndex: index)
            let sentence = Sentence.random(&rng, depth: 4)
            let trace = (0...rng.below(5)).map { _ in rng.below(4) }
            let truth = sentence.holds(trace[...])

            #expect(try judge(sentence.temporal, on: trace, isComplete: true) == (truth ? .proved : .refuted),
                "\(sentence) on \(trace)")

            // On an unfinished run, the same answer is only provisional ...
            let verdict = try judge(sentence.temporal, on: trace, isComplete: false)
            tally[verdict, default: 0] += 1
            #expect(verdict.passes == truth, "\(verdict): \(sentence) on \(trace)")
            // ... unless it is settled: then no continuation may change it.
            if verdict == .proved || verdict == .refuted {
                for a in 0..<4 {
                    #expect(sentence.holds((trace + [a])[...]) == truth, "\(sentence) on \(trace), then \(a)")
                    for b in 0..<4 {
                        #expect(sentence.holds((trace + [a, b])[...]) == truth, "\(sentence) on \(trace), then \(a), \(b)")
                    }
                }
            }
        }
        for verdict in Verdict.allCases { #expect((tally[verdict] ?? 0) > 10, "\(tally)") }
    }

    /// What an unfinished run can settle.
    @Test func unfinishedRuns() throws {
        func verdict(_ p: Temporal<Int>, _ trace: [Int]) throws -> Verdict { try judge(p, on: trace, isComplete: false) }
        let one = atom { $0 == 1 }
        let two = atom { $0 == 2 }
        #expect(try verdict(□one, [1, 1]) == .notRefuted)
        #expect(try verdict(□one, [1, 0]) == .refuted)
        #expect(try verdict(◇two, [1, 1]) == .notProved)
        #expect(try verdict(◇two, [1, 2]) == .proved)
        #expect(try verdict(one.until(two), [1, 1]) == .notProved)
        #expect(try verdict(one.until(two), [1, 2]) == .proved)
        #expect(try verdict(one.until(two), [1, 0]) == .refuted)
        #expect(try verdict(○one, [1]) == .notProved)
        #expect(try verdict(¬(○one), [1]) == .notRefuted)
    }
}

/// Requests that wait in a queue until they are served.
private struct Server {
    var waiting: [Int] = []
    var served: Set<Int> = []
    var next = 0
    let losesThird: Bool

    mutating func submit() {
        if !(losesThird && waiting.count == 2) { waiting.append(next) }
        next += 1
    }
    mutating func serve() { if !waiting.isEmpty { served.insert(waiting.removeFirst()) } }
}

@Suite struct RunTests {
    private func server(losesThird: Bool, closing: Bool) -> Runs<Server> {
        // Two calls, since a result builder without `if` keeps the API small.
        closing
            ? runs(of: Server(losesThird: losesThird)) {
                operation("submit") { $0.submit() }
                operation("serve") { $0.serve() }
                PropertyTemporal.closing("serve", times: 101) { $0.serve() }
            }
            : runs(of: Server(losesThird: losesThird)) {
                operation("submit") { $0.submit() }
                operation("serve") { $0.serve() }
            }
    }
    private let firstIsServed: Temporal<Server> = □(atom { $0.next > 0 } ⇒ ◇{ $0.served.contains(0) })
    private let allAreServed: Temporal<Server> = ◇(□{ $0.served.count == $0.next })

    @Test func completeRunsSettleEventually() {
        #expect(examine(server(losesThird: false, closing: true) ⊨ firstIsServed, seed: 1).passes)
        #expect(examine(server(losesThird: false, closing: true) ⊨ allAreServed, seed: 1).passes)
    }

    @Test(arguments: 0..<10)
    func aLostRequestShrinks(seed: Int) {
        let report = examine(server(losesThird: true, closing: true) ⊨ allAreServed, seed: UInt64(seed))
        #expect(report.evidence.first == "∀ fails for submit(); submit(); submit(); closing: serve() × 101")
    }

    @Test func unfinishedRunsLeaveEventuallyOpen() {
        guard case .settled(.notProved) = examine(server(losesThird: false, closing: false) ⊨ firstIsServed, seed: 1).outcome
        else { return #expect(Bool(false)) }
        #expect(examine(server(losesThird: false, closing: false) ⊨ □{ $0.waiting.count <= $0.next }, seed: 1).passes)
    }

    /// The left side never holds in any run, so the check says nothing.
    @Test func vacuousImplicationsFail() {
        let report = examine(server(losesThird: false, closing: true) ⊨ □(atom { $0.next < 0 } ⇒ ◇{ _ in false }), seed: 1)
        #expect(!report.passes)
    }

    @Test func reportsNameTheState() {
        let counter = runs(of: 0) { operation("add", Gen.int(in: 1...3)) { $0 += $1 } }
        let report = examine(counter ⊨ □{ $0 < 4 }, seed: 1)
        #expect(report.evidence == ["∀ fails for add(1); add(3)", "  □ fails for state 2: 4"])
    }

    /// When ◇ or `until` fails, no one state is to blame, so the report shows the last ones.
    @Test func reportsShowTheEndOfTheRun() {
        func counter(closing: Bool) -> Runs<Int> {
            runs(of: 0) {
                for n in 1...5 { if closing { PropertyTemporal.closing("add \(n)", times: 1) { $0 += 1 } } }
                if closing { PropertyTemporal.closing("wait", times: 3) { _ in } }
                operation("add", when: { $0 >= 0 }) { $0 += 1 }
            }
        }
        // Only the last four, and equal neighbours together.
        let end = ["state 2: 2", "state 3: 3", "state 4: 4", "states 5 to 8: 5"]
        let run = "∀ fails for " + (1...5).map { "closing: add \($0)() × 1; " }.joined() + "closing: wait() × 3"
        let small = atom { $0 < 9 }
        #expect(examine(counter(closing: true) ⊨ ◇{ $0 < 0 }, seed: 1).evidence
            == [run, "  ◇ holds for none of 9"] + end.map { "    " + $0 })
        #expect(examine(counter(closing: true) ⊨ small.until(atom { $0 < 0 }), seed: 1).evidence
            == [run, "  until holds for none of 9"] + end.map { "    " + $0 })

        // Also when the run could go on. Nothing is shrunk then.
        let open = [◇{ $0 < 0 }, atom { $0 >= 0 }.until(atom { $0 < 0 })]
        for claim in open {
            let report = examine(runs(of: 7) { operation("wait") { _ in } } ⊨ claim, seed: 1)
            #expect(report.headline.hasPrefix("inconclusive"))
            #expect(report.evidence.last!.hasSuffix(": 7"), "\(report)")
        }
    }

    /// A state that a skipped step repeated would refute ○, and a wrong call the rest.
    @Test func conditionsInRuns() {
        func countdown(from start: Int) -> Runs<Int> {
            runs(of: start) {
                operation("subtract", Gen.int(in: 1...3), when: { $0 >= $1 }) { $0 -= $1 }
                PropertyTemporal.closing("finish", times: 100, when: { $0 > 0 }) { $0 -= 1 }
            }
        }
        let one = Gen.int(in: 1...1)
        let bounded = runs(of: 0) {
            operation("add", when: { $0 < 3 }) { $0 += 1 }
            operation("add two numbers", one, one, when: { $0 + $1 + $2 <= 3 }) { $0 += $1 + $2 }
        }
        #expect(examine(bounded ⊨ □{ $0 <= 3 }, seed: 1).passes)

        // A closing step is told apart from an operation of the same name.
        let neverFinishes = runs(of: 0) {
            operation("add", when: { $0 >= 0 }) { $0 += 1 }
            PropertyTemporal.closing("add", times: 1, when: { $0 < 0 }) { $0 += 1 }
        }
        #expect(examine(neverFinishes ⊨ □{ $0 >= 0 }, seed: 1).headline == "vacuous: the condition of add never held")

        let decreases = □((1...20).map { n in atom { $0 == n } ⇒ ○{ $0 < n } }.reduce(atom { _ in true }) { $0 ∧ $1 })
        let report = examine(countdown(from: 20) ⊨ decreases ∧ □{ $0 >= 0 } ∧ ◇{ $0 == 0 }, seed: 1)
        #expect(report.passes, "\(report)")
        #expect(examine(countdown(from: 0) ⊨ □{ $0 == 0 }, seed: 1).headline
            == "vacuous: the condition of finish, subtract never held")
        #expect(examine(countdown(from: 2) ⊨ □{ $0 != 1 }, seed: 1).evidence.first
            == "∀ fails for closing: finish() × 100")
    }

    @Test func conditionsLoopsAndWeights() {
        final class Tally { var counts: [Int: Int] = [:] }
        let tally = Tally()
        func counter(_ amounts: ClosedRange<Int>?) -> Runs<Int> {
            runs(of: 0) {
                if let amounts {
                    for amount in amounts {
                        operation("add \(amount)", weight: amount) { tally.counts[amount, default: 0] += 1; $0 += amount }
                    }
                }
            }
        }
        #expect(examine(counter(1...4) ⊨ □{ $0 >= 0 }, seed: 1).passes)
        let ratio = Double(tally.counts[4]!) / Double(tally.counts[1]!)
        #expect(3.5 < ratio && ratio < 4.5, "\(ratio)")
        #expect(examine(counter(1...4) ⊨ □{ $0 < 4 }, seed: 1).evidence.first == "∀ fails for add 4()")
        for claim in [counter(nil) ⊨ □{ $0 >= 0 }, ¬(counter(nil) ⊨ □{ $0 >= 0 })] {
            #expect(examine(claim, seed: 1).headline.hasPrefix("threw NothingToDo"))
        }
    }

    @Test func argumentsFromTheState() {
        func pool(_ size: Int) -> Runs<Set<Int>> {
            runs(of: []) {
                operation("open", .int(in: 0...9)) { if $0.count < size { $0.insert($1) } }
                operation("close", from: { $0 }) { $0.remove($1) }
                operation("replace", from: { $0 }, .int(in: 0...9)) { $0.remove($1); $0.insert($2) }
            }
        }
        #expect(examine(pool(3) ⊨ □{ $0.count <= 3 }, seed: 1).passes)
        #expect(examine(pool(3) ⊨ □{ !$0.contains(7) }, seed: 1).evidence.first == "∀ fails for open(7)")
        #expect(examine(pool(0) ⊨ □{ $0.isEmpty }, seed: 1).headline
            == "vacuous: there was never a value to pick for close, replace")
    }

    /// Two submits are not enough to lose the third request.
    @Test func exhaustiveRuns() {
        let property = server(losesThird: true, closing: true) ⊨ allAreServed
        #expect(examine(property, exhaustively: Bound(length: 2, values: 1)).passes)
        let report = examine(property, exhaustively: Bound(length: 5, values: 1))
        #expect(report.evidence.first == "∀ fails for submit(); submit(); submit(); closing: serve() × 101")
    }
}
