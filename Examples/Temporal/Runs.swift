// The README's temporal examples, run as tests.
import PropertyTemporal
import PropertyTesting
import Testing

struct Server {
    var waiting: [Int] = []
    var served = 0
    mutating func submit() { waiting.append(waiting.count + served) }
    mutating func serve() { if !waiting.isEmpty { served += 1; waiting.removeFirst() } }
}

var servers: Runs<Server> {
    runs(of: Server()) {
        operation("submit") { $0.submit() }
        operation("serve") { $0.serve() }
        closing("serve", times: 100) { $0.serve() }
    }
}

@Test func waitingRequestsAreServed() throws {
    let waiting = atom { (s: Server) in !s.waiting.isEmpty }
    try check(servers ⊨ □(waiting ⇒ ◇(¬waiting)))
}

@Test func requestsAreServedInOrder() throws {
    try check(servers ⊨ □{ $0.waiting == Array($0.served..<$0.served + $0.waiting.count) })
}

enum Event: Equatable { case work(Int), cancelRequested, cancelled }

/// Stands for code that runs by itself.
func runWorker(cancelAfter limit: Int, record: (Event) -> Void) async {
    for item in 0..<limit {
        await Task.yield()
        record(.work(item))
    }
    record(.cancelRequested)
    await Task.yield()
    record(.cancelled)
}

@Test func cancellationIsHandled() async throws {
    var events: [Event] = []
    await runWorker(cancelAfter: 3) { events.append($0) }

    let cancelRequested = atom { $0 == Event.cancelRequested }
    let cancelled = atom { $0 == Event.cancelled }
    try check(trace(events, isComplete: true) ⊨ □(cancelRequested ⇒ ◇cancelled))
}

@Test func servedNeverGoesDown() throws {
    try check(servers ⊨ □(step { before, after in before.served <= after.served }))
}
