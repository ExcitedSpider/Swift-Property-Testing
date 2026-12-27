/// A first-in, first-out queue in a circular buffer, with copy-on-write.
///
/// The example at the top of the README. It is correct unless a bug is planted.
public struct RingQueue {
    /// Two easy mistakes in a type like this.
    public enum Bug: Sendable {
        /// Growing adds room at the end, though the elements may wrap around.
        case growsWithoutUnwrapping
        /// `popFirst` changes the storage, though a copy may share it.
        case popsFromSharedStorage
    }

    private final class Storage {
        var slots: [Int]
        var head = 0
        var count = 0

        init(slots: [Int]) { self.slots = slots }

        var elements: [Int] { (0..<count).map { slots[(head + $0) % slots.count] } }

        func copy() -> Storage {
            let copy = Storage(slots: slots)
            (copy.head, copy.count) = (head, count)
            return copy
        }
    }

    private var storage = Storage(slots: [0, 0, 0, 0])
    private let bug: Bug?

    public init(planting bug: Bug? = nil) { self.bug = bug }

    public var count: Int { storage.count }
    public var elements: [Int] { storage.elements }

    public mutating func append(_ element: Int) {
        makeStorageUnique()
        if storage.count == storage.slots.count { grow() }
        storage.slots[(storage.head + storage.count) % storage.slots.count] = element
        storage.count += 1
    }

    public mutating func popFirst() -> Int? {
        if bug != .popsFromSharedStorage { makeStorageUnique() }
        guard storage.count > 0 else { return nil }
        let first = storage.slots[storage.head]
        storage.head = (storage.head + 1) % storage.slots.count
        storage.count -= 1
        return first
    }

    private func grow() {
        let room = Array(repeating: 0, count: storage.slots.count)
        if bug == .growsWithoutUnwrapping {
            storage.slots += room
        } else {
            storage.slots = storage.elements + room
            storage.head = 0
        }
    }

    private mutating func makeStorageUnique() {
        if !isKnownUniquelyReferenced(&storage) { storage = storage.copy() }
    }
}
