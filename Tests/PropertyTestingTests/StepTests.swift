import Foundation
import Testing

@testable import PropertyTesting

private struct Broken: Error {}
private final class Tally { var counts: [String: Int] = [:] }

/// A dictionary that also removes the smallest key, when there are three or more.
private struct Leaky {
    var items: [Int: Int] = [:]
    mutating func remove(_ key: Int) {
        if items.count > 2, items[key] != nil, let least = items.keys.min() { items[least] = nil }
        items[key] = nil
    }
}

/// `from:`, which picks an argument from the state of the trusted model.
@Suite struct PickedArgumentTests {
    private func leaky(_ remove: Step<Leaky, [Int: Int]>) -> Property {
        equivalent(Leaky(), [Int: Int](),
            afterAnySequenceOf: {
                operation("insert", .int, .int) { $0.items[$1] = $2 } and: { $0[$1] = $2 }
                remove
            },
            observing: {
                query("count") { $0.items.count } and: { $0.count }
            })
    }

    @Test(arguments: 0..<10)
    func reachesWhatIsThere(seed: Int) {
        let picking = leaky(operation("remove", from: { $0.keys }) { $0.remove($1) } and: { $0[$1] = nil })
        let report = examine(picking, seed: UInt64(seed))
        // The keys are sorted, and the first one is the simplest choice. The least key is removed anyway.
        #expect(report.evidence.first == "∀ fails for insert(0, 0); insert(-1, 0); insert(1, 0); remove(0)", "\(report)")
    }

    /// Without `from`, a random key is hardly ever there.
    @Test func guessingMissesTheBug() {
        let keys = Gen { Int(try $0.choose(upTo: 1 << 40)) }
        func property(_ remove: Step<Leaky, [Int: Int]>) -> Property {
            equivalent(Leaky(), [Int: Int](),
                afterAnySequenceOf: {
                    operation("insert", keys, .int) { $0.items[$1] = $2 } and: { $0[$1] = $2 }
                    remove
                },
                observing: {
                    query("count") { $0.items.count } and: { $0.count }
                })
        }
        let guess = property(operation("remove", keys) { $0.remove($1) } and: { $0[$1] = nil })
        let pick = property(operation("remove", from: { $0.keys }) { $0.remove($1) } and: { $0[$1] = nil })
        #expect(examine(guess, seed: 1, cases: 10_000).passes)
        #expect(!examine(pick, seed: 1, cases: 100).passes)
    }

    /// Every candidate, in the order given or else sorted, whatever the process.
    @Test func order() {
        func picked<C: Sequence>(_ candidates: C, index: UInt64) -> String? {
            let property = equivalent(0, 0,
                afterAnySequenceOf: {
                    operation("pick", from: { _ in candidates }) { _, _ in 1 } and: { _, _ in 2 }
                },
                observing: {})
            return examine(property, replaying: [1, 0, index, 0]).evidence.first
        }
        let names = Set((0..<20).map { "\($0)" })
        #expect((0..<20).map { picked(names, index: $0) } == names.sorted().map { "∀ fails for pick(\"\($0)\")" })
        #expect(picked([3, 1, 2], index: 0) == "∀ fails for pick(1)")
        // Larger numbers start again.
        #expect(picked([3, 1, 2], index: 3) == "∀ fails for pick(1)")
        struct Unordered: Hashable { var id: Int }
        #expect(picked([Unordered(id: 2), Unordered(id: 1)], index: 0) == "∀ fails for pick(Unordered(id: 2))")
    }

    @Test func withoutAnOrderItFails() {
        struct Unordered: Hashable { var id: Int }
        let property = equivalent(0, 0,
            afterAnySequenceOf: {
                operation("pick", from: { _ in Set([Unordered(id: 1)]) }) { _, _ in } and: { _, _ in }
            },
            observing: {
                query("value") { $0 } and: { $0 }
            })
        for claim in [property, ¬property] {
            #expect(examine(claim, seed: 1).headline.hasPrefix("threw NoFixedOrder: `from:` must give an array"))
        }
    }

    @Test func withoutCandidatesTheStepIsSkipped() {
        func property(_ limit: Int, when isAllowed: Bool = true) -> Property {
            equivalent([Int](), [Int](),
                afterAnySequenceOf: {
                    operation("append", .int(in: 0...5)) { $0.append($1) } and: { $0.append($1) }
                    operation("remove", from: { $0.filter { $0 > limit } }, when: { _, _ in isAllowed }) { items, x in
                        items.removeAll { $0 == x }
                    } and: { items, x in
                        items.removeAll { $0 == x }
                    }
                },
                observing: {
                    query("items") { $0 } and: { $0 }
                })
        }
        #expect(examine(property(3), seed: 1).passes)
        #expect(examine(property(5), seed: 1).headline == "vacuous: there was never a value to pick for remove")
        #expect(examine(property(3, when: false), seed: 1).headline == "vacuous: the condition of remove never held")
        #expect(examine(property(5), exhaustively: Bound(length: 2, values: 2)).headline
            == "vacuous: there was never a value to pick for remove")
    }

    @Test func reportsSayWhatWasNotPicked() {
        let property = equivalent(0, 0,
            afterAnySequenceOf: {
                operation("add") { $0 += 1 } and: { $0 += $0 == 1 ? 2 : 1 }
                operation("pick", from: { $0 == 0 ? [] : [$0] }) { _, _ in } and: { _, _ in }
            },
            observing: {
                query("value") { $0 } and: { $0 }
            })
        #expect(examine(property, replaying: [1, 1, 0, 1, 0, 1, 1, 0, 1, 0, 1, 1, 0, 0]).evidence.first
            == "∀ fails for pick(none) skipped; add(); pick(1); add(); pick(?)")
    }

    /// Each candidate is tried once, up to `values` of them.
    @Test func exhaustively() {
        func picks(values: Int) -> [String: Int] {
            let tally = Tally()
            let property = equivalent(0, 0,
                afterAnySequenceOf: {
                    operation("pick", from: { _ in 0..<3 }) { tally.counts["\($1)", default: 0] += 1; $0 = 1 } and: { $0 = $1 - $1 + 1 }
                },
                observing: {
                    query("value") { $0 } and: { $0 }
                })
            #expect(examine(property, exhaustively: Bound(length: 1, values: values)).passes)
            return tally.counts
        }
        #expect(picks(values: 2) == ["0": 1, "1": 1])
        #expect(picks(values: 9) == ["0": 1, "1": 1, "2": 1])
    }

    @Test func queriesAndTheShortForm() {
        func property(wrongAt wrong: Int) -> Property {
            equivalent([Int: Int](), [Int: Int](), as: [Int: Int].self,
                afterAnySequenceOf: {
                    operation("insert", .int, .int(in: 0...9)) { $0[$1] = $2 }
                    operation("update", from: { $0.keys }, .int(in: 0...9)) { $0.updateValue($2, forKey: $1) }
                    operation("remove", from: { $0.keys }) { $0[$1] = nil }
                },
                observing: {
                    query("lookup", from: { $0.keys }) { $0[$1] }
                    query("known", from: { $0.keys }) { $0[$1]! == wrong } and: { _, _ in false }
                })
        }
        #expect(examine(property(wrongAt: 7), seed: 1).evidence.first
            == "∀ fails for insert(0, 7); known(0)")
    }
}

/// `ensuring:`, a rule for the result of a step.
@Suite struct RuleTests {
    /// A set whose union says which operand it equals. It may say false when unsure.
    private struct Flagged {
        enum Bug { case none, claimsRight, neverSure }
        var items: Set<Int> = []
        var bug = Bug.none
        mutating func formUnion(_ other: Flagged) -> (sameAsLeft: Bool, sameAsRight: Bool) {
            let before = items
            items.formUnion(other.items)
            if bug == .neverSure { return (false, false) }
            return (items == before, items == other.items || bug == .claimsRight && items.count == 2)
        }
    }

    private func flags(_ bug: Flagged.Bug) -> Property {
        equivalent(Flagged(bug: bug), Set<Int>(),
            afterAnySequenceOf: {
                operation("insert", .int(in: 0...5)) { $0.items.insert($1) } and: { $0.insert($1) }
                combination("union") { $0.formUnion($1) } and: { $0.formUnion($1) } ensuring: { before, other, after, result in
                    (result.sameAsLeft ⇒ after ≡ before) ∧ (result.sameAsRight ⇒ after ≡ other)
                }
            },
            observing: {
                query("items") { $0.items } and: { $0 }
            })
    }

    @Test(arguments: 0..<10)
    func aBrokenRuleIsReported(seed: Int) {
        #expect(examine(flags(.none), seed: UInt64(seed)).passes)
        let evidence = examine(flags(.claimsRight), seed: UInt64(seed)).evidence
        #expect(evidence.first?.components(separatedBy: "; ").count == 4)
        // The snapshot can also come second, which takes as many steps.
        guard evidence.first?.contains("for snapshot") == true else { return }
        #expect(evidence == [
            "∀ fails for snapshot; insert(0); insert(1); union(snapshot 1)",
            "  union(snapshot 1) breaks its rule",
            "    before: [0, 1]", "    other: []", "    after: [0, 1]",
            "    result: (sameAsLeft: true, sameAsRight: true)",
            "    ≡ left:  [0, 1]", "      right: []",
        ])
    }

    /// The flags are then never tested, so the check must not pass.
    @Test func aPremiseThatNeverHoldsFails() {
        let headline = "vacuous: the left side of a ==> in the rule of union never held"
        #expect(examine(flags(.neverSure), seed: 1).headline == headline)
        #expect(examine(flags(.neverSure), exhaustively: Bound(length: 3, values: 2)).headline == headline)
    }

    /// With one operation, each rule gets the right states and result.
    @Test func operations() {
        func property(_ claim: @escaping (Int, Int, Int) -> Bool, argument: Bool) -> Property {
            equivalent(0, 0,
                afterAnySequenceOf: {
                    if argument {
                        operation("add", .int(in: 1...3)) { $0 += $1; return $1 } and: { $0 += $1 } ensuring: { claim($0, $1, $2) }
                    } else {
                        operation("next") { $0 += 1; return 1 } and: { $0 += 1 } ensuring: { claim($0, $1, $2) }
                    }
                    operation("up", from: { [$0 + 1] }) { $0 = $1; return 1 } and: { $0 = $1 } ensuring: { claim($0, $1, $2) }
                },
                observing: {})
        }
        for argument in [true, false] {
            #expect(examine(property({ $0 + $2 == $1 }, argument: argument), seed: 1).passes)
            let report = examine(property({ $1 != 1 || $2 != 1 }, argument: argument), seed: 1)
            #expect(report.evidence.suffix(4) == ["  \(argument ? "add(1)" : "next()") breaks its rule",
                "    before: 0", "    after: 1", "    result: 1"], "\(report)")
        }
    }

    @Test func whatARuleCannotDo() {
        func property(_ rule: @escaping (Int) throws -> Property) -> Property {
            equivalent(0, 0,
                afterAnySequenceOf: {
                    operation("add") { $0 += 1; return $0 } and: { $0 += 1 } ensuring: { _, after, _ in try rule(after) }
                },
                observing: {})
        }
        #expect(examine(property { n in ∀(0..<n, { $0 < n }) }, seed: 1).passes)
        let sampled = property { n in ∀(.int, { $0 != n }) }
        let throwing = property { _ in throw Broken() }
        for (claim, error) in [(sampled, "SampledRule"), (¬sampled, "SampledRule"), (throwing, "Broken"), (¬throwing, "Broken")] {
            #expect(examine(claim, seed: 1).headline.hasPrefix("threw \(error)"))
        }

        final class Counter { var value = 0 }
        let object = equivalent(0, Counter(),
            afterAnySequenceOf: {
                operation("add") { $0 += 1; return $0 } and: { $0.value += 1 } ensuring: { before, after, _ in before.value == after.value }
            },
            observing: {})
        for claim in [object, ¬object] { #expect(examine(claim, seed: 1).headline.hasPrefix("threw RuleNeedsValues")) }
    }

    /// The first model is not copied for the rule, or it would never change in place.
    @Test func theFirstModelIsNotShared() {
        final class Storage {}
        struct Watched {
            var storage = Storage()
            mutating func isShared() -> Bool { !isKnownUniquelyReferenced(&storage) }
        }
        let property = equivalent(Watched(), 0,
            afterAnySequenceOf: {
                operation("isShared") { $0.isShared() } and: { _ in } ensuring: { _, _, isShared in !isShared }
            },
            observing: {})
        #expect(examine(property, seed: 1).evidence.first == "∀ fails for snapshot; isShared()")
    }
}

/// Generated arguments of a combination, `by:`, weights in `oneOf`, and sets.
@Suite struct ConvenienceTests {
    @Test func combinationsTakeArguments() {
        func property(limit: Int) -> Property {
            equivalent(1, 1,
                afterAnySequenceOf: {
                    operation("add") { $0 += 1 } and: { $0 += 1 }
                    combination("mix", .int(in: 0...6)) { $0 = ($0 + $1 * $2) % 100 } and: { $0 = ($0 + $1 * min($2, limit)) % 100 }
                    combination("mix2", .int(in: 0...6), .bool) { $2 > 4 && $3 ? $0 : $1 } and: { $2 > 4 && $3 ? $0 : $1 }
                    combination("rule", .int(in: 0...6)) { $0 += $1 - $1; return $2 } and: { _, _, _ in } ensuring: { $0 == $2 && $3 <= 6 }
                },
                observing: {
                    query("value") { $0 } and: { $0 }
                })
        }
        #expect(examine(property(limit: 6), seed: 1).passes)
        #expect(examine(property(limit: 5), seed: 1).evidence.first == "∀ fails for mix(itself, 6)")
    }

    @Test func queriesWithTheirOwnComparison() {
        func property(_ name: String, tolerance: Int) -> Property {
            equivalent([Int](), [Int](),
                afterAnySequenceOf: {
                    operation("append", .int(in: 0...5)) { $0.append($1) } and: { $0.append($1) }
                },
                observing: {
                    query("ends", by: ==) { ($0.first, $0.last) } and: { ($0.first, $0.last) }
                    query("pairs", by: { $0.elementsEqual($1, by: ==) }) { $0.map { ($0, $0) } } and: { $0.map { ($0, $0) } }
                    if name == "size" { query("size", by: { abs($0 - $1) <= tolerance }) { $0.count } and: { $0.count + 1 } }
                    if name == "at" {
                        query("at", .int(in: 0...5), by: { abs($0 - $1) <= tolerance }) { $1 } and: { $1 + 1 }
                    }
                    if name == "from" {
                        query("from", from: { $0 }, by: { abs($0 - $1) <= tolerance }) { $1 } and: { $1 + 1 }
                    }
                })
        }
        for name in ["size", "at", "from"] { #expect(examine(property(name, tolerance: 1), seed: 1).passes) }
        #expect(examine(property("size", tolerance: 0), seed: 1).evidence
            == ["∀ fails for no steps", "  size differs", "    left:  0", "    right: 1"])
        #expect(examine(property("at", tolerance: 0), seed: 1).evidence.first == "∀ fails for at(0)")
        #expect(examine(property("from", tolerance: 0), seed: 1).evidence.first == "∀ fails for append(0); from(0)")
    }

    @Test func weightedAlternatives() {
        let letters: Gen<String> = .oneOf((3, .element(of: ["a"])), (1, .element(of: ["b"])))
        let tally = Tally()
        #expect(examine(forAll(letters) { tally.counts[$0, default: 0] += 1; return true }, seed: 1, cases: 10_000).passes)
        let ratio = Double(tally.counts["a"]!) / Double(tally.counts["b"]!)
        #expect(2.7 < ratio && ratio < 3.3, "\(ratio)")
        #expect(examine(forAll(letters) { _ in false }, seed: 1).evidence.first == "∀ fails for \"a\"")
        tally.counts = [:]
        _ = examine(forAll(letters) { tally.counts[$0, default: 0] += 1; return true }, exhaustively: Bound(length: 1, values: 1))
        #expect(tally.counts == ["a": 1, "b": 1])
    }

    @Test func sets() {
        let digits = Gen.set(of: .int(in: 0...9), count: 2...5)
        #expect(examine(forAll(digits) { (2...5).contains($0.count) }, seed: 1).passes)
        #expect(examine(exists(digits) { $0.count == 5 }, seed: 1).passes)
        for seed in 0..<10 {
            #expect(examine(forAll(digits) { !$0.contains(7) }, seed: UInt64(seed)).evidence.first == "∀ fails for [0, 7]")
        }
        // There are only two values, so no set of three.
        let impossible = forAll(Gen.set(of: .bool, count: 3...3)) { _ in true }
        #expect(!examine(impossible, seed: 1).passes)
        #expect(!examine(impossible, exhaustively: Bound(length: 5, values: 5)).passes)

        var seen: Set<Set<Int>> = []
        let small = Gen.set(of: .int(in: 0...2), count: 0...3)
        let report = examine(forAll(small) { seen.insert($0); return true }, exhaustively: Bound(length: 3, values: 3))
        #expect(seen.count == 8)
        #expect("\(report.outcome)".contains("proved"), "\(report)")
    }

    /// Sets and dictionaries have another order in every process.
    @Test func reportsHaveAFixedOrder() {
        #expect(describe(Set([10, 9, 2])) == "[2, 9, 10]")
        #expect(describe(Set(["b", "a"])) == "[\"a\", \"b\"]")
        #expect(describe([10: "x", 9: "y"]) == "[9: \"y\", 10: \"x\"]")
        #expect(describe([Int: Int](), Set<Int>()) == "[:], []")
    }
}
