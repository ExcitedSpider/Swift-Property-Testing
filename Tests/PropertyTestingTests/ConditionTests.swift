import Testing

@testable import PropertyTesting

/// Counts calls that a condition should have prevented, where a real type would trap.
private final class Referee { var violations = 0 }

private protocol Stack {
    var items: [Int] { get }
    mutating func push(_ x: Int)
    mutating func pop() -> Int
    mutating func remove(at index: Int)
}
extension Stack { var isEmpty: Bool { items.isEmpty } }

private struct ArrayStack: Stack {
    var items: [Int] = []
    let referee: Referee
    /// Planted: the third element is lost.
    var losesThird = false

    mutating func push(_ x: Int) { if !(losesThird && items.count == 2) { items.append(x) } }
    mutating func pop() -> Int {
        if items.isEmpty { referee.violations += 1 }
        return items.popLast() ?? 0
    }
    mutating func remove(at index: Int) {
        guard items.indices.contains(index) else { return referee.violations += 1 }
        items.remove(at: index)
    }
}

private let digits = Gen.int(in: 0...9)

/// The faulty stack is shorter than the model allows for, so only the model is refereed.
private func stacksAgree(_ referee: Referee, losesThird: Bool = false) -> Property {
    equivalent(ArrayStack(referee: Referee(), losesThird: losesThird), ArrayStack(referee: referee),
        afterAnySequenceOf: {
            operation("push", digits) { $0.push($1) } and: { $0.push($1) }
            operation("pop", when: { !$0.isEmpty }) { $0.pop() } and: { $0.pop() }
            operation("remove", digits, when: { $0.items.indices.contains($1) }) {
                $0.remove(at: $1)
            } and: {
                $0.remove(at: $1)
            }
        },
        observing: {
            query("top", digits) { stack, _ in stack.items.last } and: { stack, _ in stack.items.last }
        })
}

@Suite struct ConditionTests {
    @Test func allowedStepsOnly() {
        let referee = Referee()
        let report = examine(stacksAgree(referee), seed: 1)
        #expect(report.passes, "\(report)")
        #expect(referee.violations == 0)
    }

    /// Deleting the push before a pop must not make shrinking run that pop.
    @Test(arguments: 0..<10)
    func shrinkingRespectsConditions(seed: Int) {
        let referee = Referee()
        let report = examine(stacksAgree(referee, losesThird: true), seed: UInt64(seed))
        #expect(report.evidence.first == "∀ fails for push(0); push(0); push(1); pop()")
        #expect(referee.violations == 0)
    }

    /// Whatever the recording, and also if it was made by hand.
    @Test func replayRespectsConditions() {
        let referee = Referee()
        let property = stacksAgree(referee)
        for index in 0..<2_000 {
            var rng = SeededRNG(seed: 5, caseIndex: index)
            let recording = (0..<30).map { _ in rng.upTo(3) }
            #expect(examine(property, replaying: recording).passes)
        }
        #expect(referee.violations == 0)
    }

    @Test func reportsMarkSkippedSteps() {
        // pop; push(0); push(0); push(1); pop
        let recording: [UInt64] = [1, 1, 1, 0, 0, 1, 0, 0, 1, 0, 1, 1, 1, 0]
        let report = examine(stacksAgree(Referee(), losesThird: true), replaying: recording)
        #expect(report.evidence.first == "∀ fails for pop() skipped; push(0); push(0); push(1); pop()")
    }

    /// Two operations with one name are still told apart.
    @Test func anOperationThatIsNeverEnabledFails() {
        func property(_ limit: Int) -> Property {
            equivalent(0, 0,
                afterAnySequenceOf: {
                    operation("add", when: { $0 >= 0 }) { $0 += 1 } and: { $0 += 1 }
                    operation("add", when: { $0 > limit }) { $0 += 1 } and: { $0 += 1 }
                },
                observing: {
                    query("value") { $0 } and: { $0 }
                })
        }
        #expect(examine(property(2), seed: 1).passes)
        let report = examine(property(1_000), seed: 1)
        #expect(!report.passes)
        #expect(report.headline == "vacuous: the condition of add never held")
        #expect(!examine(¬property(1_000), seed: 1).passes)
        // One of several parts is enough.
        #expect(!examine(property(2) ∧ property(1_000), seed: 1).passes)
    }

    /// Judged on the second model, also when both have one type.
    @Test func theTrustedModelDecides() {
        let property = equivalent(-1, 0, as: Int.self,
            afterAnySequenceOf: {
                operation("add", when: { $0 >= 0 }) { $0 += 1 }
            },
            observing: {
                query("sign") { $0 > 0 }
            })
        #expect(examine(property, seed: 1).evidence.first == "∀ fails for add()")
    }

    @Test func anErrorInAConditionFails() {
        struct Broken: Error {}
        let property = equivalent(0, 0,
            afterAnySequenceOf: {
                operation("add", when: { if $0 == 1 { throw Broken() } else { true } }) { $0 += 1 } and: { $0 += 1 }
            },
            observing: {
                query("value") { $0 } and: { $0 }
            })
        #expect(examine(property, seed: 1).evidence == ["∀ add(); add()"])
    }

    /// Every form of `operation` obeys its condition, with and without a result.
    @Test func everyFormHasConditions() {
        func isRespected(_ step: Step<Int, Int>) -> Bool {
            let property = equivalent(0, 0,
                afterAnySequenceOf: {
                    operation("reset") { $0 = 0 } and: { $0 = 0 }
                    step
                },
                observing: {
                    query("value") { $0 } and: { $0 }
                    invariant("small") { $0 <= 3 }
                })
            return examine(property, seed: 1).passes
        }
        let one = Gen.int(in: 1...1)
        // A list with its type, since Swift 6.0 is slow to check these inside `#expect`.
        let steps: [Step<Int, Int>] = [
            operation("a", when: { $0 < 3 }) { $0 += 1 } and: { $0 += 1 },
            operation("b", when: { $0 < 3 }) { $0 += 1; return $0 } and: { $0 += 1; return $0 },
            operation("c", one, when: { $0 + $1 <= 3 }) { $0 += $1 } and: { $0 += $1 },
            operation("d", one, when: { $0 + $1 <= 3 }) { $0 += $1; return $0 } and: { $0 += $1; return $0 },
            operation("e", one, one, when: { $0 + $1 <= 3 && $2 == 1 }) { $0 += $1 * $2 } and: { $0 += $1 * $2 },
            operation("f", one, one, when: { $0 + $1 <= 3 && $2 == 1 }) {
                $0 += $1 * $2
                return $0
            } and: {
                $0 += $1 * $2
                return $0
            },
            // One function for both models.
            operation("g", when: { $0 < 3 }) { $0 += 1 },
            operation("h", when: { $0 < 3 }) { $0 += 1; return $0 },
            operation("i", one, when: { $0 + $1 <= 3 }) { $0 += $1 },
            operation("j", one, when: { $0 + $1 <= 3 }) { $0 += $1; return $0 },
            operation("k", one, one, when: { $0 + $1 <= 3 && $2 == 1 }) { $0 += $1 * $2 },
            operation("l", one, one, when: { $0 + $1 <= 3 && $2 == 1 }) { $0 += $1 * $2; return $0 },
        ]
        for step in steps { #expect(isRespected(step), "\(step.name)") }
        #expect(!isRespected(operation("none") { $0 += 1 }))
    }
}
