// The README's examples of equivalence, run as tests.
import PropertyTesting
import Testing

/// A dictionary kept as a sorted array of entries.
struct SortedMap {
    private(set) var entries: [(key: Int, value: Int)] = []

    subscript(key: Int) -> Int? {
        get { entries.first { $0.key == key }?.value }
        set {
            let index = entries.firstIndex { $0.key >= key } ?? entries.count
            if index < entries.count, entries[index].key == key { entries.remove(at: index) }
            if let newValue { entries.insert((key, newValue), at: index) }
        }
    }
    var count: Int { entries.count }
}

@Test func sortedMapBehavesLikeDictionary() throws {
    try check(equivalent(SortedMap(), [Int: Int](),
        afterAnySequenceOf: {
            operation("insert", keys, .int) { $0[$1] = $2 } and: { $0[$1] = $2 }
            operation("delete", keys) { $0[$1] = nil } and: { $0[$1] = nil }
        },
        observing: {
            query("lookup", keys) { $0[$1] } and: { $0[$1] }
            query("count") { $0.count } and: { $0.count }
            invariant("sorted") { map in
                zip(map.entries, map.entries.dropFirst()).allSatisfy { $0.key < $1.key }
            }
        }))
}

@Test func sortedMapBehavesLikeDictionaryWhenItGrows() throws {
    try check(equivalent(SortedMap(), [Int: Int](),
        afterAnySequenceOf: {
            operation("insert", keys, .int, weight: 5) { $0[$1] = $2 } and: { $0[$1] = $2 }
            operation("delete", keys) { $0[$1] = nil } and: { $0[$1] = nil }
        },
        observing: {
            for key in 0...9 {
                query("lookup \(key)") { $0[key] } and: { $0[key] }
            }
        }))
}

@Test func deletingAnyKeyThatIsThere() throws {
    try check(equivalent(SortedMap(), [Int: Int](),
        afterAnySequenceOf: {
            operation("insert", .int, .int) { $0[$1] = $2 } and: { $0[$1] = $2 }
            operation("delete", from: { $0.keys }) { $0[$1] = nil } and: { $0[$1] = nil }
        },
        observing: {
            query("lookup", from: { $0.keys }) { $0[$1] } and: { $0[$1] }
            query("count") { $0.count } and: { $0.count }
        }))
}

extension SortedMap {
    /// Takes over the entries of another map. The result is true only if that changed
    /// nothing, but it can be false then too: it only knows that an empty map is harmless.
    mutating func merge(_ other: SortedMap) -> Bool {
        for (key, value) in other.entries { self[key] = value }
        return other.entries.isEmpty
    }
}

@Test func mergeClaimsNoMoreThanItKnows() throws {
    try check(equivalent(SortedMap(), [Int: Int](),
        afterAnySequenceOf: {
            operation("insert", keys, .int) { $0[$1] = $2 } and: { $0[$1] = $2 }
            combination("merge") {
                $0.merge($1)
            } and: {
                $0.merge($1) { _, new in new }
            } ensuring: { before, other, after, isUnchanged in
                isUnchanged ⇒ after ≡ before
            }
        },
        observing: {
            query("count") { $0.count } and: { $0.count }
        }))
}

protocol IntMap {
    subscript(key: Int) -> Int? { get set }
    var count: Int { get }
}
extension SortedMap: IntMap {}
extension [Int: Int]: IntMap {}

@Test func sortedMapBehavesLikeDictionaryInShort() throws {
    try check(equivalent(SortedMap(), [Int: Int](), as: (any IntMap).self,
        afterAnySequenceOf: {
            operation("insert", keys, .int) { $0[$1] = $2 }
            operation("delete", keys) { $0[$1] = nil }
        },
        observing: {
            query("lookup", keys) { $0[$1] }
            query("count") { $0.count }
        }))
}

/// A queue kept as two stacks.
struct TwoStackQueue {
    private var outgoing: [Int] = []
    private var incoming: [Int] = []

    var elements: [Int] { outgoing.reversed() + incoming }
    mutating func enqueue(_ x: Int) { incoming.append(x) }
    /// Traps if the queue is empty.
    mutating func dequeue() -> Int {
        if outgoing.isEmpty { (outgoing, incoming) = (incoming.reversed(), []) }
        return outgoing.removeLast()
    }
}

@Test func twoStackQueueBehavesLikeArray() throws {
    try check(equivalent(TwoStackQueue(), [Int](),
        afterAnySequenceOf: {
            operation("enqueue", .int) { $0.enqueue($1) } and: { $0.append($1) }
            operation("dequeue", when: { !$0.isEmpty }) { $0.dequeue() } and: { $0.removeFirst() }
        },
        observing: {
            query("elements") { $0.elements } and: { $0 }
        }))
}
