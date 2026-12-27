// The example at the top of the README: ordinary unit tests that miss two bugs, and
// one property that finds both.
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

/// The property in the README, for a queue with or without a bug.
private func behavesLikeArray(_ queue: RingQueue) -> Property {
    equivalent(queue, [Int](),
        afterAnySequenceOf: {
            operation("append", .int) { $0.append($1) } and: { $0.append($1) }
            operation("popFirst") { $0.popFirst() } and: { $0.isEmpty ? nil : $0.removeFirst() }
        },
        observing: {
            query("elements") { $0.elements } and: { $0 }
        })
}

@Test func queueBehavesLikeArray() throws {
    try check(behavesLikeArray(RingQueue()))
}

/// The report of a failing check, or nil if the check passes.
private func failureReport(planting bug: RingQueue.Bug) -> String? {
    do {
        try check(behavesLikeArray(RingQueue(planting: bug)), seed: 1)
        return nil
    } catch {
        return "\(error)"
    }
}

@Test func findsElementLostWhileGrowing() throws {
    let report = try #require(failureReport(planting: .growsWithoutUnwrapping))
    #expect(report.contains("""
          ∀ fails for append(0); append(0); append(0); append(0); popFirst(); append(-1); append(0)
            elements differs
              left:  [0, 0, 0, 0, 0]
              right: [0, 0, 0, -1, 0]
        """), "\(report)")
}

@Test func findsPopThatChangesACopy() throws {
    let report = try #require(failureReport(planting: .popsFromSharedStorage))
    #expect(report.contains("""
          ∀ fails for append(0); snapshot; popFirst()
            elements of snapshot 1 differs
              left:  []
              right: [0]
        """), "\(report)")
}
