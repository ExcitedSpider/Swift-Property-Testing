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
