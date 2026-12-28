import Testing

@testable import PropertyTemporal
@testable import PropertyTesting

private enum Event: Equatable { case work(Int), cancelRequested, cancelled }

@Suite struct TraceTests {
    private let isCancelled = □(atom { $0 == Event.cancelRequested } ⇒ ◇{ $0 == .cancelled })
    private let lists = Gen.array(of: .int(in: 0...9), count: 1...10)

    @Test func recordedEvents() {
        let events: [Event] = [.work(1), .cancelRequested, .work(2), .cancelled]
        for isComplete in [true, false] {
            #expect(examine(trace(events, isComplete: isComplete) ⊨ isCancelled).passes)
            #expect(!examine(trace(events.dropLast(), isComplete: isComplete) ⊨ isCancelled).passes)
            // Nothing was cancelled, so this says nothing.
            #expect(examine(trace([Event.work(1)], isComplete: isComplete) ⊨ isCancelled).headline.hasPrefix("vacuous"))
        }
        let complete = examine(trace(events.dropLast(), isComplete: true) ⊨ isCancelled)
        #expect(complete.headline == "refuted")
        #expect(complete.evidence == [
            "□ fails for state 1: cancelRequested", "  ◇ holds for none of 2",
            "    state 1: cancelRequested", "    state 2: work(2)",
        ])
        #expect(examine(trace(events.dropLast()) ⊨ isCancelled).headline.hasPrefix("inconclusive"))
    }

    @Test func completeTracesSettleMore() {
        #expect(examine(trace([1, 2], isComplete: true) ⊨ □{ $0 > 0 }).headline == "proved")
        #expect(examine(trace([1, 2]) ⊨ □{ $0 > 0 }).headline.hasPrefix("passed"))
    }

    /// A negation must not turn an empty trace into a pass.
    @Test func emptyTracesFail() {
        let claim = trace([Int]()) ⊨ □{ $0 > 0 }
        for claim in [claim, ¬claim, true.asProperty ∧ claim] {
            #expect(examine(claim).headline.hasPrefix("threw EmptyTrace"))
        }
    }

    /// Only a refuted case is shrunk.
    @Test(arguments: 0..<10)
    func generatedTraces(seed: Int) {
        let seed = UInt64(seed)
        let settled = examine(∀(lists, { trace($0, isComplete: true) ⊨ ◇{ $0 == 3 } }), seed: seed)
        #expect(settled.evidence == ["∀ fails for [0]", "  ◇ holds for none of 1", "    state 0: 0"])
        let open = examine(∀(lists, { trace($0) ⊨ ◇{ $0 == 3 } }), seed: seed)
        #expect(open.headline.hasPrefix("inconclusive") && open.recording.isEmpty)
        let sorted = examine(∀(lists, { trace($0) ⊨ □(step { $0 <= $1 }) }), seed: seed)
        #expect(sorted.evidence == ["∀ fails for [1, 0]", "  □ fails for states 0 and 1: 1, then 0"])
        #expect(examine(∀(lists, { trace($0.sorted()) ⊨ □(step { $0 <= $1 }) }), seed: seed).passes)
    }

    @Test func steps() {
        func headline(_ states: [Int], _ p: Temporal<Int>) -> String { examine(trace(states, isComplete: true) ⊨ p).headline }
        let grows = step { (before: Int, after: Int) in before < after }
        #expect(headline([1, 2, 3], □grows) == "proved")
        #expect(headline([1, 2, 2], □grows) == "refuted")
        #expect(headline([2, 1, 2], ◇grows) == "proved")
        #expect(headline([2, 1, 1], ◇grows) == "refuted")
        #expect(headline([1], □grows).hasPrefix("vacuous"))
        #expect(headline([1], ◇grows) == "refuted")
        #expect(examine(trace([2, 1]) ⊨ ◇grows).evidence
            == ["◇ holds for none of 1, but the run could go on", "  state 0: 2", "  state 1: 1"])
        // Only the steps from there on count.
        #expect(headline([5, 1, 2, 3], □(atom { $0 == 1 } ⇒ □grows)) == "proved")
        #expect(headline([1, 2, 1], □(atom { $0 == 1 } ⇒ □grows)) == "refuted")
        // A state that is a pair is not taken apart.
        #expect(examine(trace([(2, 1), (3, 1)]) ⊨ □(step { $0 < $1 })).passes)
    }

    @Test func stepsOfGeneratedRuns() {
        let counter = runs(of: 0) { operation("add", Gen.int(in: 0...3)) { $0 += $1 } }
        #expect(examine(counter ⊨ □(step { $0 <= $1 }), seed: 1).passes)
        #expect(examine(counter ⊨ □(step { $0 < $1 }), seed: 1).evidence
            == ["∀ fails for add(0)", "  □ fails for states 0 and 1: 0, then 0"])
    }

    /// 5 may still come if the run goes on, so the left side is not known to be false.
    @Test func anOpenLeftSideIsNotVacuous() {
        func claim(isComplete: Bool) -> Property { trace([1], isComplete: isComplete) ⊨ ◇{ $0 == 5 } ⇒ □{ $0 == 9 } }
        #expect(examine(claim(isComplete: true)).headline.hasPrefix("vacuous"))
        #expect(examine(claim(isComplete: false)).headline.hasPrefix("passed"))
    }
}
