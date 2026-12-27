import Testing

@testable import PropertyTesting

/// Every symbol against the operation it stands for.
@Suite struct SymbolTests {
    private func holds(_ p: some Proposition) -> Bool {
        // The evaluator directly, since `check` rejects vacuous implications.
        (try? Evaluator(seed: 1, cases: 200).evaluate(p.asProperty.formula).verdict.passes) ?? false
    }

    @Test func connectives() {
        for p in [false, true] {
            #expect((¬p) == !p)
            #expect(holds(¬p.asProperty) == !p)
            for q in [false, true] {
                #expect((p ∧ q) == (p && q))
                #expect((p ∨ q) == (p || q))
                #expect(holds(p.asProperty ∧ q) == (p && q))
                #expect(holds(p ∧ q.asProperty) == (p && q))
                #expect(holds(p.asProperty ∨ q) == (p || q))
                #expect(holds(p ∨ q.asProperty) == (p || q))
                #expect(holds(p ⇒ q) == (!p || q))
                for r in [false, true] {
                    #expect(holds(p ⇒ q ⇒ r) == (!p || !q || r))
                    #expect(holds(¬p ∨ q ∧ r ⇒ q) == (!(!p || (q && r)) || q))
                }
            }
        }
    }

    @Test func relations() {
        for a in 0..<3 {
            for b in 0..<3 {
                #expect((a ≤ b) == (a <= b))
                #expect((a ≥ b) == (a >= b))
                #expect((a ≠ b) == (a != b))
                #expect(holds(a ≡ b) == (a == b))
                #expect((a ∈ 0..<b) == (a < b))
                #expect((a ∉ 0..<b) == (a >= b))
            }
        }
    }

    @Test func quantifiers() {
        let small = Gen.int(in: 0...3)
        for bound in [3, 4] {
            let all = bound == 4
            #expect(holds(∀(0..<4, { $0 < bound })) == all)
            #expect(holds(¬∀(0..<4, { $0 < bound })) == !all)
            #expect(holds(∃(0..<4, { $0 >= bound })) == !all)
            #expect(holds(¬∃(0..<4, { $0 >= bound })) == all)
            #expect(holds(∀(small, { $0 < bound })) == all)
            #expect(holds(¬∀(small, { $0 < bound })) == !all)
            #expect(holds(∃(small, { $0 >= bound })) == !all)
            #expect(holds(¬∃(small, { $0 >= bound })) == all)
            #expect(holds(∀(small, small, { max($0, $1) < bound })) == all)
            #expect(holds(∀(small, small, small, { max($0, $1, $2) < bound })) == all)
            #expect(holds(∀(small, small, small, small, { max($0, $1, $2, $3) < bound })) == all)
        }
    }
}
