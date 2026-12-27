// The website's temporal example: search as you type, with responses that overtake
// each other.
import PropertyTemporal
import PropertyTesting
import Testing

let queries = Gen.element(of: ["s", "sw", "swift"])

/// The first version shows whatever arrives.
@Suite struct FirstSearch {
    struct SearchScreen {
        var typed = ""
        var shown = ""
        var pending: [String] = []

        mutating func type(_ query: String) {
            typed = query
            pending.append(query)
        }
        mutating func receive(_ index: Int) {
            shown = pending.remove(at: index)
        }
    }

    @Test func showsTheResultsOfAQuery() {
        var screen = SearchScreen()
        screen.type("swift")
        screen.receive(0)
        #expect(screen.shown == "swift")
    }

    @Test func showsTheResultsOfTheSecondQuery() {
        var screen = SearchScreen()
        screen.type("s")
        screen.type("sw")
        screen.receive(0)
        screen.receive(0)
        #expect(screen.shown == "sw")
    }

    var searches: Runs<SearchScreen> {
        runs(of: SearchScreen()) {
            operation("type", queries) { $0.type($1) }
            operation("receive", .int(in: 0...2), when: { $0.pending.indices.contains($1) }) { $0.receive($1) }
            closing("receive", times: 100, when: { !$0.pending.isEmpty }) { $0.receive(0) }
        }
    }

    func settlesOnWhatWasTyped(seed: UInt64) throws {
        let upToDate = atom { (screen: SearchScreen) in
            screen.shown == screen.typed
        }
        try check(searches.satisfy(eventually(always(upToDate))), seed: seed)
    }
}

@Suite struct FixedSearch {
    struct SearchScreen {
        var typed = ""
        var shown = ""
        var pending: [String] = []

        mutating func type(_ query: String) {
            typed = query
            pending.append(query)
        }
        mutating func receive(_ index: Int) {
            let query = pending.remove(at: index)
            if query == typed { shown = query }
        }
    }

    var searches: Runs<SearchScreen> {
        runs(of: SearchScreen()) {
            operation("type", queries) { $0.type($1) }
            operation("receive", .int(in: 0...2), when: { $0.pending.indices.contains($1) }) { $0.receive($1) }
            closing("receive", times: 100, when: { !$0.pending.isEmpty }) { $0.receive(0) }
        }
    }

    @Test func settlesOnWhatWasTyped() throws {
        let upToDate = atom { (screen: SearchScreen) in
            screen.shown == screen.typed
        }
        try check(searches.satisfy(eventually(always(upToDate))))
    }

    /// The same, in symbols.
    @Test func settlesOnWhatWasTypedInSymbols() throws {
        let upToDate = atom { (screen: SearchScreen) in
            screen.shown == screen.typed
        }
        try check(searches ⊨ ◇(□upToDate))
    }
}
