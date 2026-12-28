import Testing

@testable import PropertyTesting

private let digits = Gen.int(in: 0...9)
private struct Broken: Error {}

private func isTooFew(_ report: Report) -> Bool { if case .tooFew = report.outcome { true } else { false } }
private func isMissingIssue(_ report: Report) -> Bool { if case .missingIssues = report.outcome { true } else { false } }

@Suite struct CoverageTests {
    @Test func aPassingCheckShowsTheShares() throws {
        let report = try check(∀(digits, { x in (x ≥ 0).covering("even", x % 2 == 0).covering("any", true) }), seed: 1)
        #expect(report.description.contains("1000 cases, 0 discards"))
        #expect(report.description.contains("% even\n  100.0% any"))
        let share = try #require(report.report.notes.first.flatMap { Double($0.prefix { $0 != "%" }) })
        #expect((45...55).contains(share))
    }

    @Test func tooSmallAShareFails() {
        func property(_ share: Double) -> Property {
            ∀(digits, { x in (x ≥ 0).covering("nine", x == 9, atLeast: share) })
        }
        #expect(examine(property(0.05), seed: 1).passes)
        let report = examine(property(0.2), seed: 1)
        #expect(isTooFew(report) && !report.passes)
        #expect(report.headline.contains("nine (at least 20% required)"), "\(report)")
        #expect(throws: PropertyFailure.self) { try check(property(0.2), seed: 1) }
        // The truth value is that of the claim, but a negation does not hide the shortage.
        #expect(isTooFew(examine(¬(¬property(0.2)), seed: 1)))
    }

    /// 7 of 100 is 7%, although 0.07 * 100 is more than 7 in floating point.
    @Test func aShareThatIsJustEnoughPasses() {
        #expect(examine(∀(0..<100, { x in (x ≥ 0).covering("small", x < 7, atLeast: 0.07) }), seed: 1).passes)
        #expect(isTooFew(examine(∀(0..<100, { x in (x ≥ 0).covering("small", x < 6, atLeast: 0.07) }), seed: 1)))
    }

    @Test func aShareIsNeverRoundedUp() {
        var coverage = Coverage(order: 0)
        for index in 0..<10_000 { coverage.note(CoverageClass(name: "x", minimum: 0.2), isMember: index < 1_999) }
        #expect(coverage.lines(isExhaustive: false)[0] == ("19.9% x (at least 20% required)", false))
        var rare = Coverage(order: 0)
        for index in 0..<10_000 { rare.note(CoverageClass(name: "x", minimum: 0), isMember: index == 0) }
        #expect(rare.lines(isExhaustive: false)[0] == ("under 0.1% x", true))
    }

    /// Discards by the generator, the body, a false left side and an outer claim. Only 5...9 remain.
    @Test func discardedCasesDoNotCount() {
        for report in [
            examine(∀(digits, { x in (x ≥ 5 ⇒ x ≥ 0).covering("low", x < 5).covering("high", x ≥ 5) }), seed: 1),
            examine(∀(digits, { x in
                (x ≥ 0).covering("low", x < 5).covering("high", x ≥ 5) ∧ (try x < 5 ? { throw Discard() }() : true)
            }), seed: 1),
            examine(∀(digits, { x in
                (x ≥ 0).covering("low", x < 5).covering("high", x ≥ 5) ∧ knownIssue("low", when: x < 5) { x ≥ 5 }
            }), seed: 1),
            examine(∀(0...9, { x in
                (x ≥ 0).covering("low", x < 5).covering("high", x ≥ 5) ∧ knownIssue("low", when: x < 5) { x ≥ 5 }
            }), seed: 1),
            examine(∀(digits, { x in (x ≥ 5 ⇒ x ≥ 0).covering("low", x < 5).covering("high", x ≥ 5) }),
                exhaustively: Bound(length: 1, values: 10)),
            examine(∀(0...9, { x in (x ≥ 5 ⇒ x ≥ 0).covering("low", x < 5).covering("high", x ≥ 5) }), seed: 1),
            examine(∀(digits, { x in (x ≥ 5).covering("low", x < 5).covering("high", x ≥ 5) ⇒ x ≥ 0 }), seed: 1),
            examine(∀(digits, { x in (x ≥ 5).covering("low", x < 5).covering("high", x ≥ 5) ⇒ x ≥ 0 }),
                exhaustively: Bound(length: 1, values: 10)),
        ] {
            #expect(report.passes && report.notes.contains("0.0% low") && report.notes.contains("100.0% high"), "\(report)")
        }
    }

    @Test func anExhaustiveCheckNeedsOneCase() {
        func report(_ target: Int) -> Report {
            examine(∀(digits, { x in (x ≥ 0).covering("target", x == target, atLeast: 0.9) }),
                exhaustively: Bound(length: 1, values: 10))
        }
        #expect(report(3).passes)
        #expect(isTooFew(report(10)))
    }

    @Test func countingDoesNotChangeTheCasesOrTheCounterexample() {
        let plain = examine(∀(digits, digits, { x, y in x + y < 15 }), seed: 3)
        let counted = examine(∀(digits, digits, { x, y in (x + y < 15).covering("a", x > y, atLeast: 1) }), seed: 3)
        #expect(plain.description == counted.description)
    }

    /// The outcome would be lost, so it must not pass.
    @Test func aRuleCannotCount() {
        let property = equivalent(0, 0,
            afterAnySequenceOf: {
                operation("add") { $0 += 1; return $0 } and: { $0 += 1 } ensuring: { _, after, result in
                    (result ≡ after).covering("large", after > 1_000_000, atLeast: 1)
                }
            },
            observing: {})
        #expect(examine(property, seed: 1).headline.contains("CoverageInRule"))
    }
}

@Suite struct KnownIssueTests {
    /// Two planted bugs: one for 3, and `other` for numbers above 20.
    private func claim(_ x: Int, other: Bool) -> Bool { x ≠ 3 ∧ ¬(other && x > 20) }
    private let numbers = Gen.int(in: 0...50)

    @Test func theSearchGoesOnPastAKnownIssue() {
        let unmarked = (UInt64(1)...50).map { examine(∀(numbers, { claim($0, other: true) }), seed: $0).evidence.first }
        #expect(unmarked.contains("∀ fails for 3"))
        for seed in 1...50 as ClosedRange<UInt64> {
            let report = examine(∀(numbers, { x in
                knownIssue("three", when: x == 3) { claim(x, other: true) }
            }), seed: seed)
            // Shrinking tries 3, which is simpler, but must not end there.
            #expect(report.evidence.first == "∀ fails for 21", "\(report)")
        }
    }

    @Test func aKnownIssueAloneIsSkippedAndCounted() {
        for property in [
            ∀(numbers, { x in knownIssue("three", when: x == 3) { claim(x, other: false) } }),
            ∀(0...50, { x in knownIssue("three", when: x == 3) { claim(x, other: false) } }),
        ] {
            let report = examine(property, seed: 1)
            #expect(report.passes && report.discards > 0, "\(report)")
            #expect(report.description.contains("with known issue three"), "\(report)")
        }
        let exhaustive = examine(
            ∀(numbers, { x in knownIssue("three", when: x == 3) { claim(x, other: false) } }),
            exhaustively: Bound(length: 1, values: 60))
        #expect(exhaustive.passes && exhaustive.notes == ["skipped 1 case with known issue three"], "\(exhaustive)")
    }

    @Test func aFixedIssueFails() {
        let report = examine(∀(numbers, { x in knownIssue("three", when: x == 3) { x ≥ 0 } }), seed: 1)
        #expect(isMissingIssue(report) && report.headline.contains("none failed, so it may be fixed"), "\(report)")
        let exhaustive = examine(
            ∀(numbers, { x in knownIssue("three", when: x == 3) { x ≥ 0 } }), exhaustively: Bound(length: 1, values: 60))
        #expect(exhaustive.headline.contains("three did not appear. 1 case met"), "\(exhaustive)")
    }

    @Test func anIssueThatWasNotReachedFails() {
        let report = examine(∀(numbers, { x in knownIssue("large", when: x > 50) { x ≤ 50 } }), seed: 1)
        #expect(isMissingIssue(report) && report.headline.contains("No case met its condition"), "\(report)")
        // A false left side does not test the claim either.
        let vacuous = examine(∀(numbers, { x in
            x ≥ 0 ∧ knownIssue("three", when: x == 3) { x ≠ 3 ⇒ x ≥ 0 }
        }), seed: 1)
        #expect(vacuous.headline.contains("No case met its condition"), "\(vacuous)")
    }

    @Test func anIntermittentIssueMayBeAbsent() {
        let property = ∀(numbers, { x in knownIssue("x", when: x > 50, isIntermittent: true) { x ≤ 50 } })
        #expect(examine(property, seed: 1).passes)
    }

    @Test func anErrorCanBeTheKnownIssue() {
        func property(_ known: Int) -> Property {
            ∀(numbers, { x in
                knownIssue("throws", when: x == known) { () throws -> Bool in
                    if x == 3 { throw Broken() }
                    return true
                }
            })
        }
        #expect(examine(property(3), seed: 1).passes)
        guard case .threw = examine(property(4), seed: 1).outcome else { return #expect(Bool(false)) }
    }

    /// Without a case to skip, it would hide everything.
    @Test func itNeedsAQuantifier() {
        let steps = equivalent(0, 0,
            afterAnySequenceOf: { operation("add") { $0 += 2 } and: { $0 += 1 } }, observing: { abstraction { $0 } })
        for claim in [steps, 1 ≡ 2, 1 ≡ 1] {
            let report = examine(knownIssue("all", when: true) { claim }, seed: 1)
            #expect(report.headline.contains("KnownIssueOutsideQuantifier"), "\(report)")
        }
    }

    @Test func aNegationDoesNotTurnAKnownIssueIntoAPass() {
        #expect(!examine(∀(numbers, { x in ¬knownIssue("all", when: true) { x < 0 } }), seed: 1).passes)
    }

    @Test func severalIssuesAreCountedApart() {
        let report = examine(∀(numbers, { x in
            knownIssue("ten", when: x == 10) { knownIssue("three", when: x == 3) { x ≠ 3 ∧ x ≠ 10 } }
        }), seed: 1)
        #expect(report.passes && report.notes.count == 2 && report.notes[0].hasSuffix("ten"), "\(report)")
    }
}
