import Foundation
import Testing

@testable import PropertyTesting

private struct Broken: Error {}

private protocol Bag {
    init()
    mutating func insert(_ x: Int) -> Bool
    mutating func remove(_ x: Int)
    func contains(_ x: Int) -> Bool
    var count: Int { get }
}

/// The model.
private struct SetBag: Bag {
    var items: Set<Int> = []
    mutating func insert(_ x: Int) -> Bool { items.insert(x).inserted }
    mutating func remove(_ x: Int) { items.remove(x) }
    func contains(_ x: Int) -> Bool { items.contains(x) }
    var count: Int { items.count }
}

/// A sorted array in a class, copied on write unless a bug is planted.
private struct ArrayBag: Bag {
    enum Bug { case none, sharesStorage, sharesWhenRemoving, forgetsOrder, wrongResult, throwsWhenFull }
    final class Storage {
        var items: [Int]
        init(_ items: [Int]) { self.items = items }
    }
    var storage = Storage([])
    var bug = Bug.none
    init() {}
    init(_ bug: Bug) { self.bug = bug }

    private mutating func unshare() {
        if !isKnownUniquelyReferenced(&storage) { storage = Storage(storage.items) }
    }
    mutating func insert(_ x: Int) -> Bool {
        if contains(x) { return bug == .wrongResult }
        if bug != .sharesStorage { unshare() }
        let index = bug == .forgetsOrder ? 0 : storage.items.firstIndex { $0 > x } ?? storage.items.count
        storage.items.insert(x, at: index)
        return true
    }
    mutating func remove(_ x: Int) {
        if bug != .sharesStorage, bug != .sharesWhenRemoving { unshare() }
        storage.items.removeAll { $0 == x }
    }
    func contains(_ x: Int) -> Bool { storage.items.contains(x) }
    var count: Int { storage.items.count }
    func check() throws { if bug == .throwsWhenFull, count == 3 { throw Broken() } }
}

private let items = Gen.int(in: 0...5)

private func bagsAgree(_ bug: ArrayBag.Bug) -> Property {
    equivalent(ArrayBag(bug), SetBag(),
        afterAnySequenceOf: {
            operation("insert", items) { $0.insert($1) } and: { $0.insert($1) }
            operation("remove", items) { $0.remove($1) } and: { $0.remove($1) }
        },
        observing: {
            query("contains", items) { $0.contains($1) } and: { $0.contains($1) }
            query("count") { $0.count } and: { $0.count }
            invariant("sorted") { $0.storage.items == $0.storage.items.sorted() }
            invariant("not full") { try $0.check() }
        })
}

@Suite struct EquivalenceTests {
    @Test func equivalentModelsPass() { #expect(examine(bagsAgree(.none), seed: 1).passes) }

    @Test(arguments: 0..<10)
    func plantedBugsShrink(seed: Int) {
        func shrunk(_ bug: ArrayBag.Bug) -> [String] { examine(bagsAgree(bug), seed: UInt64(seed)).evidence }
        #expect(shrunk(.sharesStorage)
            == ["∀ fails for snapshot; insert(0)", "  count of snapshot 1 differs", "    left:  1", "    right: 0"])
        #expect(shrunk(.sharesWhenRemoving).first == "∀ fails for insert(0); snapshot; remove(0)")
        #expect(shrunk(.forgetsOrder)
            == ["∀ fails for insert(0); insert(1)", "  sorted differs", "    left:  false", "    right: true"])
        #expect(shrunk(.wrongResult)
            == ["∀ fails for insert(0); insert(0)", "  insert(0) differs", "    left:  true", "    right: false"])
        #expect(shrunk(.throwsWhenFull) == ["∀ insert(0); insert(1); insert(2)"])
    }

    /// The short form, for two models that share a protocol.
    @Test func oneSetOfStepsForAProtocol() {
        func agree(_ bug: ArrayBag.Bug) -> Property {
            equivalent(ArrayBag(bug), SetBag(), as: (any Bag).self,
                afterAnySequenceOf: {
                    operation("insert", items) { $0.insert($1) }
                    operation("remove", items) { $0.remove($1) }
                },
                observing: {
                    query("contains", items) { $0.contains($1) }
                    query("count") { $0.count }
                })
        }
        #expect(examine(agree(.none), seed: 1).passes)
        // The copy inside the existential must not hide a missing copy-on-write.
        #expect(examine(agree(.sharesStorage), seed: 1).evidence.first == "∀ fails for snapshot; insert(0)")
    }

    @Test func abstractionFunction() {
        func agree(_ bug: ArrayBag.Bug) -> Property {
            equivalent(ArrayBag(bug), Set<Int>(),
                afterAnySequenceOf: {
                    operation("insert", items) { _ = $0.insert($1) } and: { $0.insert($1) }
                    operation("remove", items) { $0.remove($1) } and: { $0.remove($1) }
                },
                observing: {
                    abstraction { Set($0.storage.items) }
                })
        }
        #expect(examine(agree(.none), seed: 1).passes)
        #expect(examine(agree(.sharesStorage), seed: 1).evidence.first == "∀ fails for snapshot; insert(0)")
    }

    /// The second operand is a snapshot, and shares storage with the first.
    @Test func combinations() {
        func agree(_ union: @escaping (inout ArrayBag, ArrayBag) -> Void) -> Property {
            equivalent(ArrayBag(), SetBag(),
                afterAnySequenceOf: {
                    operation("insert", items) { $0.insert($1) } and: { $0.insert($1) }
                    combination("union", union) { $0.items.formUnion($1.items) }
                },
                observing: {
                    query("count") { $0.count } and: { $0.count }
                })
        }
        #expect(examine(agree { bag, other in for x in other.storage.items { _ = bag.insert(x) } }, seed: 1).passes)
        #expect(examine(agree { _, _ in }, seed: 1).evidence.first
            == "∀ fails for snapshot; insert(0); swap(snapshot 1); union(snapshot 1)")
    }

    /// The bug needs three versions at once: one that is united with two others, which
    /// have equally many elements but not the same ones.
    @Test func combinationsReachEverySnapshot() {
        struct CachingSet {
            var items: Set<Int> = []
            var lastCount: Int?
            mutating func formUnion(_ other: CachingSet) {
                if lastCount == other.items.count { return }
                lastCount = other.items.count
                items.formUnion(other.items)
            }
        }
        let property = equivalent(CachingSet(), Set<Int>(),
            afterAnySequenceOf: {
                operation("insert", items) { $0.items.insert($1) } and: { $0.insert($1) }
                combination("union") { $0.formUnion($1) } and: { $0.formUnion($1) }
            },
            observing: {
                query("items") { $0.items } and: { $0 }
            })
        for seed in 0..<5 {
            let report = examine(property, seed: UInt64(seed), cases: 10_000)
            #expect(report.headline == "refuted")
            #expect((report.evidence.first ?? "").components(separatedBy: "union(").count == 3, "\(report)")
        }
    }

    /// The latest snapshot is the simplest choice, and the numbers are those that a
    /// difference in a snapshot is reported with.
    @Test func snapshotsAreNumbered() {
        let property = equivalent(0, 0,
            afterAnySequenceOf: {
                operation("add") { $0 += 1 } and: { $0 += 1 }
                combination("sum") { $0 += $1 } and: { $0 += $1 }
            },
            observing: {
                query("value") { $0 } and: { $0 == 5 ? 0 : $0 }
            })
        // add, snapshot, add, snapshot, add, then a sum with the latest or the one before.
        let start: [UInt64] = [1, 0, 1, 2, 1, 0, 1, 2, 1, 0]
        #expect(examine(property, replaying: start + [1, 1, 0, 0]).evidence.prefix(2)
            == ["∀ fails for add(); snapshot; add(); snapshot; add(); sum(snapshot 2)", "  value differs"])
        // The sum is 4, and is then exchanged with the 1 in snapshot 1.
        #expect(examine(property, replaying: start + [1, 1, 1, 1, 3, 1, 1, 0, 1, 0, 1, 0, 1, 0]).evidence.first
            == "∀ fails for add(); snapshot; add(); snapshot; add(); sum(snapshot 1); swap(snapshot 1); add(); add(); add(); add()")
    }

    @Test func conditionsAndLoopsInTheBlocks() {
        func agree(_ names: [String], wrong: String, extra: Bool, both: Bool = false) -> Property {
            equivalent(0, 0,
                afterAnySequenceOf: {
                    for name in names {
                        operation(name) { $0 += name == wrong ? 2 : 1 } and: { $0 += 1 }
                    }
                    if extra {
                        operation("extra") { $0 += wrong == "extra" ? 2 : 1 } and: { $0 += 1 }
                    }
                    if both {
                        operation("first") { $0 += 1 } and: { $0 += 1 }
                    } else {
                        operation("second") { $0 += wrong == "second" ? 2 : 1 } and: { $0 += 1 }
                    }
                },
                observing: {
                    if extra { invariant("positive") { $0 >= 0 } }
                    for divisor in 2...3 {
                        query("mod \(divisor)") { $0 % divisor } and: { $0 % divisor }
                    }
                })
        }
        func steps(_ property: Property) -> String? { examine(property, seed: 1).evidence.first }
        #expect(steps(agree(["a", "b"], wrong: "b", extra: false)) == "∀ fails for b()")
        #expect(steps(agree(["a", "b"], wrong: "extra", extra: true)) == "∀ fails for extra()")
        #expect(steps(agree([], wrong: "second", extra: false)) == "∀ fails for second()")
        #expect(examine(agree(["a"], wrong: "extra", extra: false), seed: 1).passes)
        #expect(examine(agree(["a"], wrong: "second", extra: false, both: true), seed: 1).passes)
    }

    /// Blocks that end up empty must not pass.
    @Test func noOperationsFail() {
        let property = equivalent(0, 1,
            afterAnySequenceOf: {
                for name in [String]() { operation(name) { $0 += 1 } and: { $0 += 1 } }
            },
            observing: {
                query("value") { $0 } and: { $0 }
            })
        for claim in [property, ¬property] {
            #expect(examine(claim, seed: 1).headline.hasPrefix("threw NothingToDo"))
            #expect(examine(claim, exhaustively: Bound(length: 3, values: 1)).headline.hasPrefix("threw NothingToDo"))
        }
        let observesNothing = equivalent(0, 0,
            afterAnySequenceOf: {
                operation("add") { $0 += 1 } and: { $0 += 1 }
            },
            observing: {
                if Bool(false) { query("value") { $0 } and: { $0 } }
            })
        #expect(examine(observesNothing, seed: 1).headline.hasPrefix("threw NothingToCompare"))
    }

    /// Weights change how often a step is drawn, but not which sequences there are.
    @Test func weights() {
        final class Tally { var counts: [String: Int] = [:] }
        func property(_ tally: Tally, weight: Int) -> Property {
            equivalent(0, 0,
                afterAnySequenceOf: {
                    operation("common", weight: weight) { _ in tally.counts["common", default: 0] += 1 } and: { _ in }
                    operation("rare") { _ in tally.counts["rare", default: 0] += 1 } and: { _ in }
                },
                observing: {
                    query("value") { $0 } and: { $0 }
                })
        }
        let random = Tally()
        #expect(examine(property(random, weight: 5), seed: 1).passes)
        let ratio = Double(random.counts["common"]!) / Double(random.counts["rare"]!)
        #expect(4.5 < ratio && ratio < 5.5, "\(ratio)")

        let (weighted, plain) = (Tally(), Tally())
        let bound = Bound(length: 3, values: 1)
        let cases = [examine(property(weighted, weight: 5), exhaustively: bound), examine(property(plain, weight: 1), exhaustively: bound)]
        #expect(cases[0].cases == cases[1].cases)
        #expect(weighted.counts == plain.counts)
        #expect(weighted.counts["common"] == weighted.counts["rare"])
    }

    /// Without anything to compare, any two models would pass.
    @Test func nothingToCompareFails() {
        let property = equivalent(0, 0,
            afterAnySequenceOf: {
                operation("add") { $0 += 1 } and: { $0 += 2 }
                combination("sum") { $0 += $1 } and: { $0 -= $1 }
            },
            observing: {})
        for claim in [property, ¬property] {
            #expect(examine(claim, seed: 1).headline.hasPrefix("threw NothingToCompare"))
            #expect(examine(claim, exhaustively: Bound(length: 3, values: 1)).headline.hasPrefix("threw NothingToCompare"))
        }
        // A result is enough, from an operation or a combination.
        let results = equivalent(0, 0,
            afterAnySequenceOf: {
                operation("add") { $0 += 1; return $0 } and: { $0 += 2; return $0 }
            },
            observing: {})
        #expect(examine(results, seed: 1).evidence.first == "∀ fails for add()")
        let combined = equivalent(1, 1,
            afterAnySequenceOf: {
                combination("sum") { $0 += $1; return $0 } and: { $0 -= $1; return $0 }
            },
            observing: {})
        #expect(examine(combined, seed: 1).evidence.first == "∀ fails for sum(itself)")
    }

    /// The current value is compared with itself and with every snapshot.
    @Test func comparisons() {
        func agree(_ isEqual: @escaping (Int, Int) -> Bool) -> Property {
            equivalent(0, 0,
                afterAnySequenceOf: {
                    operation("add") { $0 += 1 } and: { $0 += 1 }
                },
                observing: {
                    comparison("==", isEqual) { $0 == $1 }
                })
        }
        #expect(examine(agree { $0 == $1 }, seed: 1).passes)
        #expect(examine(agree { $0 == $1 && $0 != 2 }, seed: 1).evidence
            == ["∀ fails for add(); add()", "  == with itself differs", "    left:  false", "    right: true"])
        let wrongByTwo = agree { $0 == $1 || $0 == $1 + 2 }
        #expect(examine(wrongByTwo, seed: 1).evidence.prefix(2)
            == ["∀ fails for snapshot; add(); add()", "  == with snapshot 1 differs"])
        // Also with a snapshot that is not the latest one.
        #expect(examine(wrongByTwo, replaying: [1, 1, 1, 0, 1, 1, 1, 0, 0]).evidence.prefix(2)
            == ["∀ fails for snapshot; add(); snapshot; add()", "  == with snapshot 1 differs"])
    }

    /// Without snapshots, copy-on-write code must see unshared storage, or its
    /// in-place path would never be tested.
    @Test func modelsAreNotSharedByTheLibrary() {
        struct Watched {
            var storage = ArrayBag.Storage([])
            mutating func isShared() -> Bool { !isKnownUniquelyReferenced(&storage) }
        }
        let property = equivalent(Watched(), 0,
            afterAnySequenceOf: {
                operation("isShared") { $0.isShared() } and: { _ in false }
            },
            observing: {
                query("nothing") { _ in 0 } and: { $0 }
            })
        // Shared after a snapshot, but not before one.
        #expect(examine(property, seed: 1).evidence.first == "∀ fails for snapshot; isShared()")
    }

    @Test func classesHaveNoSnapshots() {
        final class Counter { var value = 0 }
        let property = equivalent(Counter(), 0,
            afterAnySequenceOf: {
                operation("add", items) { $0.value += $1 } and: { $0 += $1 }
            },
            observing: {
                query("value") { $0.value } and: { $0 }
            })
        #expect(examine(property, seed: 1).passes)
    }
}
