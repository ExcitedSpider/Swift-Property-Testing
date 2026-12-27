@testable import PatriciaTree

/// Bugs that can be switched on in `FaultyMap`, one at a time.
enum Fault: String, CaseIterable, Sendable {
    case lookupIgnoresKey, truncatesKey, weightIgnoresRight, lowestBitBranches
    case insertIgnoresPrefix, insertMutatesShared, equalityIgnoresRight
    case mergeSkipsHeavy, mergeOverclaimsLeft, mergeSwapsOperands

    /// Task-local, so tests with different faults can run in parallel.
    @TaskLocal static var planted: Fault?

    static func isPlanted(_ fault: Fault) -> Bool { planted == fault }
}

// A copy of PatriciaMap.swift, changed only where `Fault.isPlanted` appears and
// by making a branch's children mutable. With no fault planted it must behave
// like the original, and a test checks that it passes the same property.

/// A persistent big-endian Patricia tree. An update shares every untouched
/// subtree with the map it started from, so old states stay cheap to retain.
///
/// The shape depends only on the key set, so equality and merging walk two
/// trees in step and skip the subtrees they share. Iteration is in ascending
/// key order.
internal struct FaultyMap<Key: PatriciaKey, Value: PatriciaValue> {
    fileprivate typealias Node = FaultyNode<Key, Value>
    fileprivate var root: Node?

    internal init() {}

    internal init<S: Sequence>(_ entries: S) where S.Element == (key: Key, value: Value) {
        for (key, value) in entries { self[key] = value }
    }

    fileprivate init(root: Node?) { self.root = root }

    internal var isEmpty: Bool { root == nil }
    internal var count: Int { root?.count ?? 0 }
    internal var containsMarkedValue: Bool { root?.isMarked ?? false }

    internal subscript(key: Key) -> Value? {
        get { root?.leaf(for: key.patriciaBits)?.value }
        set {
            let bits = Fault.isPlanted(.truncatesKey)
                ? UInt64(UInt32(truncatingIfNeeded: key.patriciaBits)) : key.patriciaBits
            if let newValue {
                let leaf = Node.leaf(FaultyLeaf(bits: bits, key: key, value: newValue))
                root = root?.inserting(leaf, bits: bits) ?? leaf
            } else {
                root = root?.removing(bits)
            }
        }
    }

    internal func forEachMarkedValue(_ body: (Value) -> Void) {
        root?.forEachMarkedValue(body)
    }

    internal func filter(_ isIncluded: ((key: Key, value: Value)) throws -> Bool) rethrows -> Self {
        Self(root: try root?.filtered(isIncluded))
    }

    internal func mapValues(_ transform: (Value) throws -> Value) rethrows -> Self {
        Self(root: try root?.mapped(transform))
    }

    internal var keys: some Sequence<Key> { lazy.map(\.key) }
    internal var values: some Sequence<Value> { lazy.map(\.value) }
    internal var dictionary: [Key: Value] {
        Dictionary(uniqueKeysWithValues: map { ($0.key, $0.value) })
    }
}

extension FaultyMap: Equatable {
    internal static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs.root, rhs.root) {
        case (nil, nil): true
        case let (left?, right?): left.hasSameContents(as: right)
        default: false
        }
    }
}

extension FaultyMap: Sequence {
    internal struct Iterator: IteratorProtocol {
        fileprivate var pending: [FaultyNode<Key, Value>]

        internal mutating func next() -> (key: Key, value: Value)? {
            guard var node = pending.popLast() else { return nil }
            while true {
                switch node {
                case let .leaf(leaf):
                    return (leaf.key, leaf.value)
                case let .branch(branch):
                    pending.append(branch.right)
                    node = branch.left
                }
            }
        }
    }

    internal func makeIterator() -> Iterator {
        Iterator(pending: root.map { [$0] } ?? [])
    }

    internal var underestimatedCount: Int { count }
}

/// The result of combining two maps key by key.
internal struct FaultyMerge<Key: PatriciaKey, Value: PatriciaValue> {
    internal let map: FaultyMap<Key, Value>
    /// Every entry of the result is known to equal that operand's, and the
    /// operand has no other entry. False means unknown.
    internal let sameAsLeft: Bool
    internal let sameAsRight: Bool
}

extension FaultyMap {
    /// Keeps the keys bound in both maps and combines their values. Shared
    /// subtrees no heavier than `idempotentWeight` are kept without a visit.
    /// A subtree whose entries all equal one operand's is that operand's own.
    internal func merging(
        _ other: Self, idempotentWeight: Int,
        _ combine: (Value, Value) -> (value: Value, sameAsLeft: Bool, sameAsRight: Bool)
    ) -> FaultyMerge<Key, Value> {
        guard let left = root, let right = other.root else {
            return FaultyMerge(map: Self(), sameAsLeft: isEmpty, sameAsRight: other.isEmpty)
        }
        let merged = left.merged(right, idempotentWeight, combine)
        return FaultyMerge(map: Self(root: merged.node),
            sameAsLeft: merged.sameAsLeft, sameAsRight: merged.sameAsRight)
    }
}

private final class FaultyLeaf<Key: PatriciaKey, Value: PatriciaValue>: Sendable {
    let bits: UInt64
    let key: Key
    let value: Value

    init(bits: UInt64, key: Key, value: Value) {
        self.bits = bits
        self.key = key
        self.value = value
    }
}

private final class FaultyBranch<Key: PatriciaKey, Value: PatriciaValue>: @unchecked Sendable {
    /// The bits above `mask`, shared by every key below this branch.
    let prefix: UInt64
    /// The single bit that separates `left` (clear) from `right` (set).
    let mask: UInt64
    var left: FaultyNode<Key, Value>
    var right: FaultyNode<Key, Value>
    let count: Int
    let weight: Int
    let isMarked: Bool

    init(prefix: UInt64, mask: UInt64, left: FaultyNode<Key, Value>, right: FaultyNode<Key, Value>) {
        self.prefix = prefix
        self.mask = mask
        self.left = left
        self.right = right
        count = left.count + right.count
        weight = Fault.isPlanted(.weightIgnoresRight) ? left.weight : Swift.max(left.weight, right.weight)
        isMarked = left.isMarked || right.isMarked
    }

    func covers(_ bits: UInt64) -> Bool { bits & ~(mask | (mask &- 1)) == prefix }
}

fileprivate enum FaultyNode<Key: PatriciaKey, Value: PatriciaValue> {
    case leaf(FaultyLeaf<Key, Value>)
    case branch(FaultyBranch<Key, Value>)

    typealias Merged = (node: Self?, sameAsLeft: Bool, sameAsRight: Bool)

    var count: Int {
        switch self {
        case .leaf: 1
        case let .branch(branch): branch.count
        }
    }

    var weight: Int {
        switch self {
        case let .leaf(leaf): leaf.value.weight
        case let .branch(branch): branch.weight
        }
    }

    var isMarked: Bool {
        switch self {
        case let .leaf(leaf): leaf.value.isMarked
        case let .branch(branch): branch.isMarked
        }
    }

    /// The bits every key below this node shares, with zeros after them.
    private var prefix: UInt64 {
        switch self {
        case let .leaf(leaf): leaf.bits
        case let .branch(branch): branch.prefix
        }
    }

    func isIdentical(to other: Self) -> Bool {
        switch (self, other) {
        case let (.leaf(left), .leaf(right)): left === right
        case let (.branch(left), .branch(right)): left === right
        default: false
        }
    }

    func leaf(for bits: UInt64) -> FaultyLeaf<Key, Value>? {
        var node = self
        while true {
            switch node {
            case let .leaf(leaf):
                return leaf.bits == bits || Fault.isPlanted(.lookupIgnoresKey) ? leaf : nil
            case let .branch(branch):
                guard branch.covers(bits) else { return nil }
                node = bits & branch.mask == 0 ? branch.left : branch.right
            }
        }
    }

    /// Joins two nodes whose prefixes first differ at some bit.
    private static func joining(_ first: Self, _ firstBits: UInt64, _ second: Self, _ secondBits: UInt64) -> Self {
        let mask = Fault.isPlanted(.lowestBitBranches)
            ? UInt64(1) << UInt64((firstBits ^ secondBits).trailingZeroBitCount)
            : UInt64(1) << (63 - UInt64((firstBits ^ secondBits).leadingZeroBitCount))
        let prefix = firstBits & ~(mask | (mask &- 1))
        return firstBits & mask == 0
            ? .branch(FaultyBranch(prefix: prefix, mask: mask, left: first, right: second))
            : .branch(FaultyBranch(prefix: prefix, mask: mask, left: second, right: first))
    }

    /// The branch over new children, or the surviving child.
    private static func rebuilding(_ branch: FaultyBranch<Key, Value>, left: Self?, right: Self?) -> Self? {
        guard let left else { return right }
        guard let right else { return left }
        if left.isIdentical(to: branch.left), right.isIdentical(to: branch.right) { return .branch(branch) }
        return .branch(FaultyBranch(prefix: branch.prefix, mask: branch.mask, left: left, right: right))
    }

    func inserting(_ leaf: Self, bits: UInt64) -> Self {
        switch self {
        case let .leaf(old):
            return old.bits == bits ? leaf : Self.joining(leaf, bits, self, old.bits)
        case let .branch(branch):
            guard branch.covers(bits) || Fault.isPlanted(.insertIgnoresPrefix) else { return Self.joining(leaf, bits, self, branch.prefix) }
            if Fault.isPlanted(.insertMutatesShared) {
                if bits & branch.mask == 0 {
                    branch.left = branch.left.inserting(leaf, bits: bits)
                } else {
                    branch.right = branch.right.inserting(leaf, bits: bits)
                }
                return .branch(FaultyBranch(prefix: branch.prefix, mask: branch.mask,
                    left: branch.left, right: branch.right))
            }
            return bits & branch.mask == 0
                ? .branch(FaultyBranch(prefix: branch.prefix, mask: branch.mask,
                    left: branch.left.inserting(leaf, bits: bits), right: branch.right))
                : .branch(FaultyBranch(prefix: branch.prefix, mask: branch.mask,
                    left: branch.left, right: branch.right.inserting(leaf, bits: bits)))
        }
    }

    func removing(_ bits: UInt64) -> Self? {
        switch self {
        case let .leaf(leaf):
            return leaf.bits == bits ? nil : self
        case let .branch(branch):
            guard branch.covers(bits) else { return self }
            return bits & branch.mask == 0
                ? Self.rebuilding(branch, left: branch.left.removing(bits), right: branch.right)
                : Self.rebuilding(branch, left: branch.left, right: branch.right.removing(bits))
        }
    }

    func forEachMarkedValue(_ body: (Value) -> Void) {
        guard isMarked else { return }
        switch self {
        case let .leaf(leaf): body(leaf.value)
        case let .branch(branch):
            branch.left.forEachMarkedValue(body)
            branch.right.forEachMarkedValue(body)
        }
    }

    func filtered(_ isIncluded: ((key: Key, value: Value)) throws -> Bool) rethrows -> Self? {
        switch self {
        case let .leaf(leaf):
            return try isIncluded((leaf.key, leaf.value)) ? self : nil
        case let .branch(branch):
            return Self.rebuilding(branch, left: try branch.left.filtered(isIncluded),
                right: try branch.right.filtered(isIncluded))
        }
    }

    func mapped(_ transform: (Value) throws -> Value) rethrows -> Self {
        switch self {
        case let .leaf(leaf):
            return .leaf(FaultyLeaf(bits: leaf.bits, key: leaf.key, value: try transform(leaf.value)))
        case let .branch(branch):
            return .branch(FaultyBranch(prefix: branch.prefix, mask: branch.mask,
                left: try branch.left.mapped(transform), right: try branch.right.mapped(transform)))
        }
    }

    func hasSameContents(as other: Self) -> Bool {
        if isIdentical(to: other) { return true }
        guard count == other.count else { return false }
        switch (self, other) {
        case let (.leaf(left), .leaf(right)):
            return left.bits == right.bits && left.value == right.value
        case let (.branch(left), .branch(right)):
            return left.mask == right.mask && left.prefix == right.prefix
                && left.left.hasSameContents(as: right.left)
                && (Fault.isPlanted(.equalityIgnoresRight) || left.right.hasSameContents(as: right.right))
        default:
            return false
        }
    }

    func merged(
        _ other: Self, _ idempotentWeight: Int,
        _ combine: (Value, Value) -> (value: Value, sameAsLeft: Bool, sameAsRight: Bool)
    ) -> Merged {
        if weight <= idempotentWeight || Fault.isPlanted(.mergeSkipsHeavy), isIdentical(to: other) { return (self, true, true) }
        switch (self, other) {
        case let (.leaf(left), .leaf(right)):
            guard left.bits == right.bits else { return (nil, false, false) }
            let combined = combine(left.value, right.value)
            if combined.sameAsLeft { return (self, true, combined.sameAsRight) }
            if combined.sameAsRight { return (other, false, true) }
            return (.leaf(FaultyLeaf(bits: left.bits, key: left.key, value: combined.value)), false, false)
        case let (.branch(left), .branch(right)) where left.mask == right.mask:
            guard left.prefix == right.prefix else { return (nil, false, false) }
            let low = left.left.merged(right.left, idempotentWeight, combine)
            let high = left.right.merged(right.right, idempotentWeight, combine)
            let sameAsLeft = Fault.isPlanted(.mergeOverclaimsLeft)
                ? low.sameAsLeft || high.sameAsLeft : low.sameAsLeft && high.sameAsLeft
            let sameAsRight = low.sameAsRight && high.sameAsRight
            if sameAsLeft { return (self, true, sameAsRight) }
            if sameAsRight { return (other, false, true) }
            return (Self.rebuilding(left, left: low.node, right: high.node), false, false)
        case let (.branch(left), _) where left.mask > other.branchingBit:
            // The other node fits below one side; that side's sibling is dropped.
            guard left.covers(other.prefix) else { return (nil, false, false) }
            let side = other.prefix & left.mask == 0 ? left.left : left.right
            let merged = side.merged(other, idempotentWeight, combine)
            return (merged.node, false, merged.sameAsRight)
        case let (_, .branch(right)):
            guard right.covers(prefix) else { return (nil, false, false) }
            let side = prefix & right.mask == 0 ? right.left : right.right
            let merged = Fault.isPlanted(.mergeSwapsOperands)
                ? side.merged(self, idempotentWeight, combine) : self.merged(side, idempotentWeight, combine)
            return (merged.node, merged.sameAsLeft, false)
        case (.branch, .leaf):
            preconditionFailure("a branch always outranks a leaf")
        }
    }

    private var branchingBit: UInt64 {
        switch self {
        case .leaf: 0
        case let .branch(branch): branch.mask
        }
    }
}

extension FaultyMap {
    /// Throws unless this is the canonical tree for its keys, with correct cached facts.
    /// It must be in this file to see the private nodes.
    internal func checkInvariants() throws {
        _ = try root?.checkedFacts(above: [])
    }
}

extension FaultyNode {
    fileprivate func checkedFacts(
        above path: [(branch: FaultyBranch<Key, Value>, isRight: Bool)]
    ) throws -> (count: Int, weight: Int, isMarked: Bool) {
        func require(_ condition: Bool, _ message: @autoclosure () -> String) throws {
            if !condition { throw InvariantViolation(description: message()) }
        }
        switch self {
        case let .leaf(leaf):
            try require(leaf.bits == leaf.key.patriciaBits, "leaf bits \(leaf.bits) differ from its key \(leaf.key)")
            for (branch, isRight) in path {
                try require(leaf.bits & ~(branch.mask | (branch.mask - 1)) == branch.prefix
                    && (leaf.bits & branch.mask != 0) == isRight,
                    "key \(leaf.key) is in the wrong subtree of mask \(branch.mask)")
            }
            return (1, leaf.value.weight, leaf.value.isMarked)
        case let .branch(branch):
            try require(branch.mask.nonzeroBitCount == 1, "mask \(branch.mask) is not a single bit")
            try require(branch.prefix & (branch.mask | (branch.mask - 1)) == 0,
                "prefix \(branch.prefix) has bits at or below mask \(branch.mask)")
            if let parent = path.last?.branch {
                try require(branch.mask < parent.mask, "masks do not decrease downwards")
            }
            let left = try branch.left.checkedFacts(above: path + [(branch, false)])
            let right = try branch.right.checkedFacts(above: path + [(branch, true)])
            let facts = (count: left.count + right.count, weight: Swift.max(left.weight, right.weight),
                isMarked: left.isMarked || right.isMarked)
            try require(branch.count == facts.count, "cached count \(branch.count), actual \(facts.count)")
            try require(branch.weight == facts.weight, "cached weight \(branch.weight), actual \(facts.weight)")
            try require(branch.isMarked == facts.isMarked, "cached isMarked \(branch.isMarked) is wrong")
            return facts
        }
    }
}
