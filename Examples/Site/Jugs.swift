// The website's puzzle: measuring with two jugs, stated with quantifiers, logic and time.
import Foundation
import PropertyTemporal
import PropertyTesting
import Testing

/// Two jugs without marks, next to a tap.
struct Jugs {
    let sizes: (left: Int, right: Int)
    var left = 0
    var right = 0

    mutating func pourLeftIntoRight() {
        let amount = min(left, sizes.right - right)
        left -= amount
        right += amount
    }
    mutating func pourRightIntoLeft() {
        let amount = min(right, sizes.left - left)
        right -= amount
        left += amount
    }
}

func jugs(_ left: Int, _ right: Int) -> Runs<Jugs> {
    runs(of: Jugs(sizes: (left, right))) {
        operation("fillLeft") { $0.left = $0.sizes.left }
        operation("fillRight") { $0.right = $0.sizes.right }
        operation("emptyLeft") { $0.left = 0 }
        operation("emptyRight") { $0.right = 0 }
        operation("pourLeftIntoRight") { $0.pourLeftIntoRight() }
        operation("pourRightIntoLeft") { $0.pourRightIntoLeft() }
    }
}

func measured(_ goal: Int) -> Temporal<Jugs> {
    atom { $0.left == goal || $0.right == goal }
}

/// If two jug sizes have no common factor, the jugs measure every amount up to the larger.
var coprimeJugsMeasureEverything: Property {
    ∀(1...5, { a in ∀(1...5, { b in
        ¬∃(2...5, { d in a % d == 0 ∧ b % d == 0 }) ⇒
            ∀(0...max(a, b), { goal in
                ¬(jugs(a, b) ⊨ □(¬measured(goal)))
            })
    }) })
}

/// Many cases, because the longest solutions are rare among random runs. Each search
/// stops at the first one.
@Test func theTheoremHolds() throws {
    try check(coprimeJugsMeasureEverything, cases: 100_000)
}

/// The check would also pass if no counterexample were found. Here the verdict is stronger.
@Test func theTheoremIsProved() {
    #expect(examine(coprimeJugsMeasureEverything, cases: 100_000).headline == "proved")
}

/// Without the premise it is false: two jugs of 2 never measure 1. No sample can show
/// that an amount is never reached, so the check fails as inconclusive.
@Test func theTheoremNeedsItsPremise() {
    let withoutPremise = ∀(1...5, { a in ∀(1...5, { b in
        ∀(0...max(a, b), { goal in
            ¬(jugs(a, b) ⊨ □(¬measured(goal)))
        })
    }) })
    let report = examine(withoutPremise, seed: 1)
    #expect(report.headline.hasPrefix("inconclusive"))
    #expect(report.evidence.prefix(3).map { $0.trimmingCharacters(in: .whitespaces) } == [
        "∀ not settled for 2", "∀ not settled for 2", "∀ not settled for 1",
    ])
}

@Test func evenJugsNeverMeasureAnOddAmount() throws {
    try check(jugs(2, 4) ⊨ □(¬(measured(1) ∨ measured(3))))
}

// Not a test, since it fails, with the solution of the puzzle. The search is exhaustive
// and does not use the seed.
func fourLitersAreImpossible(seed: UInt64) throws {
    try check(jugs(3, 5) ⊨ □(¬measured(4)), exhaustively: Bound(length: 6, values: 1))
}

@Test func fiveStepsAreTooFewForFourLiters() throws {
    try check(jugs(3, 5) ⊨ □(¬measured(4)), exhaustively: Bound(length: 5, values: 1))
}
