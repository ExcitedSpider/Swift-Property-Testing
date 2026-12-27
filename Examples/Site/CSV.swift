// The website's first example: what a property test is, next to unit tests.
import PropertyTesting
import Testing

/// Splits a line of CSV into its fields. A quoted field may contain commas, and "" in
/// it stands for one quote.
func parseCSV(_ line: String) -> [String] {
    var fields = [""]
    var isQuoted = false
    var rest = Array(line)[...]
    while let character = rest.popFirst() {
        switch character {
        case "\"" where isQuoted && rest.first == "\"":
            rest.removeFirst()
            fields[fields.count - 1].append("\"")
        case "\"": isQuoted.toggle()
        case "," where !isQuoted: fields.append("")
        default: fields[fields.count - 1].append(character)
        }
    }
    return fields
}

let text = Gen.array(of: .element(of: ["a", " ", ",", "\""])).map { $0.joined() }
let rows = Gen.array(of: text, count: 1...5)

/// The first version. Its unit tests pass, and the property fails.
@Suite struct FirstCSV {
    func csvLine(_ fields: [String]) -> String {
        fields.map { $0.contains(",") ? "\"\($0)\"" : $0 }.joined(separator: ",")
    }

    @Test func joinsFields() {
        #expect(csvLine(["Oslo", "Norway"]) == "Oslo,Norway")
    }

    @Test func quotesCommas() {
        #expect(csvLine(["Oslo, Norway", "5"]) == "\"Oslo, Norway\",5")
    }

    // Not a test, since it fails. SiteTests compares its report with the website's.
    func readsBackWhatItWrote(seed: UInt64) throws {
        try check(forAll(rows) { row in
            equal(parseCSV(csvLine(row)), row)
        }, seed: seed)
    }
}

@Suite struct FixedCSV {
    func csvLine(_ fields: [String]) -> String {
        fields.map { field in
            guard field.contains(where: { $0 == "," || $0 == "\"" }) else { return field }
            return "\"" + field.split(separator: "\"", omittingEmptySubsequences: false).joined(separator: "\"\"") + "\""
        }.joined(separator: ",")
    }

    @Test func readsBackWhatItWrote() throws {
        try check(forAll(rows) { row in
            equal(parseCSV(csvLine(row)), row)
        })
    }

    /// The same, in symbols.
    @Test func readsBackWhatItWroteInSymbols() throws {
        try check(∀(rows, { row in parseCSV(csvLine(row)) ≡ row }))
    }
}
