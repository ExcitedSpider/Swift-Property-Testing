// The website's queue: ordinary unit tests that miss two bugs, and the property that
// finds both. SiteTests plants the bugs and compares the reports with the website's.
import PropertyTesting
import RingQueue
import Testing

private let bugs: [RingQueue.Bug?] = [nil, .growsWithoutUnwrapping, .popsFromSharedStorage]

/// These pass with either bug.
@Suite struct UnitTests {
    @Test(arguments: bugs) func keepsOrderWhileGrowing(bug: RingQueue.Bug?) {
        var queue = RingQueue(planting: bug)
        for i in 1...100 { queue.append(i) }
        #expect(queue.count == 100)
        for i in 1...100 { #expect(queue.popFirst() == i) }
    }

    @Test(arguments: bugs) func wrapsAround(bug: RingQueue.Bug?) {
        var queue = RingQueue(planting: bug)
        queue.append(0)
        for i in 1...100 {
            queue.append(i)
            #expect(queue.popFirst() == i - 1)
        }
        #expect(queue.elements == [100])
    }

    @Test(arguments: bugs) func popsNilWhenEmpty(bug: RingQueue.Bug?) {
        var queue = RingQueue(planting: bug)
        #expect(queue.popFirst() == nil)
    }

    @Test(arguments: bugs) func copiesAreIndependent(bug: RingQueue.Bug?) {
        var queue = RingQueue(planting: bug)
        queue.append(1)
        var copy = queue
        copy.append(2)
        #expect(queue.elements == [1])
        #expect(copy.elements == [1, 2])
    }
}

var behavesLikeArray: Property {
    equivalent(RingQueue(), [Int](),
        afterAnySequenceOf: {
            operation("append", .int) { $0.append($1) } and: { $0.append($1) }
            operation("popFirst") { $0.popFirst() } and: { $0.isEmpty ? nil : $0.removeFirst() }
        },
        observing: {
            query("elements") { $0.elements } and: { $0 }
        })
}

@Test func queueBehavesLikeArray() throws {
    try check(behavesLikeArray)
}

@Test func queueBehavesLikeArrayOnEveryShortSequence() throws {
    try check(behavesLikeArray, exhaustively: Bound(length: 7, values: 2))
}
