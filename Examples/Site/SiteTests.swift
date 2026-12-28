// The website and the README show code from the examples, and reports from real runs.
import Foundation
import PropertyTesting
import RingQueue
import Testing

private let package = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

private func read(_ path: String) throws -> String {
    try String(contentsOf: package.appendingPathComponent(path), encoding: .utf8)
}

/// Lines without indentation, comments, blank lines, and what differs for a test that must fail:
/// there it is not marked as a test, and takes a seed.
private func normalized(_ text: String) -> String {
    var text = text
    for part in ["@Test ", "seed: UInt64", ", seed: seed"] { text = text.replacingOccurrences(of: part, with: "") }
    return "\n" + text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("//") }.joined(separator: "\n") + "\n"
}

private func contains(_ text: String, _ part: String) -> Bool { normalized(text).contains(normalized(part)) }

/// The code of every example, by file.
private func sources() throws -> [String] {
    try ["Site", "RingQueue", "RingQueueTests", "Properties", "Temporal"].flatMap { folder in
        try FileManager.default.contentsOfDirectory(atPath: package.appendingPathComponent("Examples/\(folder)").path)
            .filter { $0.hasSuffix(".swift") }
            .map { try read("Examples/\(folder)/\($0)") }
    }
}

private func report(_ check: (UInt64) throws -> Void) throws -> String {
    do {
        try check(1)
    } catch {
        return "\(error)"
    }
    Issue.record("the check should have failed")
    return ""
}

/// The property in RingQueueTests, for a queue with a bug.
private func behavesLikeArray(planting bug: RingQueue.Bug) -> Property {
    equivalent(RingQueue(planting: bug), [Int](),
        afterAnySequenceOf: {
            operation("append", .int) { $0.append($1) } and: { $0.append($1) }
            operation("popFirst") { $0.popFirst() } and: { $0.isEmpty ? nil : $0.removeFirst() }
        },
        observing: {
            query("elements") { $0.elements } and: { $0 }
        })
}

/// The property in Examples/Properties that counts cases with equal keys.
private var readOverWriteMeetsEqualKeys: Property {
    let keys = Gen.int(in: 0...9)
    let dictionaries = Gen.array(of: keys).map { Dictionary($0.map { ($0, $0) }, uniquingKeysWith: { $1 }) }
    return ∀(dictionaries, keys, keys, .int, { d, k, j, v in
        var updated = d
        updated[k] = v
        return (updated[j] ≡ (j == k ? v : d[j]))
            .covering("same key", j == k, atLeast: 0.05)
            .covering("new key", d[k] == nil)
    })
}

private func websiteReports() throws -> [String] {
    try [
        report { try check(behavesLikeArray(planting: .growsWithoutUnwrapping), seed: $0) },
        report { try check(behavesLikeArray(planting: .popsFromSharedStorage), seed: $0) },
        report { _ in
            try check(behavesLikeArray(planting: .growsWithoutUnwrapping), exhaustively: Bound(length: 7, values: 2))
        },
        report(fourLitersAreImpossible),
        report(FirstCSV().readsBackWhatItWrote),
        report(SoftTheme().everyBackgroundHasAReadableTextColor),
        report(FirstSearch().settlesOnWhatWasTyped),
    ]
}

/// The bug needs seven calls, as the website says.
@Test func sixCallsAreTooFewForTheLostElement() throws {
    try check(behavesLikeArray(planting: .growsWithoutUnwrapping), exhaustively: Bound(length: 6, values: 2))
}

/// The code blocks of the website, each with its `data-check` attribute.
private func blocks(ofPage page: String) throws -> [(kind: String, text: String)] {
    try page.components(separatedBy: "<pre").dropFirst().map { part in
        let block = try #require(part.components(separatedBy: "</pre>").first)
        let tag = try #require(block.components(separatedBy: ">").first)
        let kind = try #require(["code", "report", "none"].first { tag.contains("data-check=\"\($0)\"") }, "\(block)")
        let text = block.dropFirst(tag.count + 1)
            .replacingOccurrences(of: "<code>", with: "").replacingOccurrences(of: "</code>", with: "")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
        return (kind, text)
    }
}

/// The fenced blocks of the README in one language.
private func blocks(ofReadme readme: String, in language: String) -> [String] {
    readme.components(separatedBy: "```\(language)\n").dropFirst().compactMap { $0.components(separatedBy: "```").first }
}

@Test func websiteShowsRealCodeAndReports() throws {
    let blocks = try blocks(ofPage: read("docs/index.html"))
    let (sources, reports) = (try sources(), try websiteReports())
    #expect(blocks.filter { $0.kind == "report" }.count == reports.count)
    for (kind, text) in blocks where kind != "none" {
        let origin = kind == "code" ? sources : reports
        #expect(origin.contains { contains($0, text) }, "not in any \(kind):\n\(text)")
    }
}

@Test func readmeShowsRealCodeAndReports() throws {
    let readme = try read("README.md")
    let sources = try sources()
    // The others are fragments, such as a line for Package.swift.
    let tests = blocks(ofReadme: readme, in: "swift").filter { $0.contains("@Test func") }
    #expect(!tests.isEmpty)
    for text in tests { #expect(sources.contains { contains($0, text) }, "not in any example:\n\(text)") }
    let reports = try [
        report { try check(behavesLikeArray(planting: .growsWithoutUnwrapping), seed: $0) },
        check(readOverWriteMeetsEqualKeys, seed: 1).description,
    ]
    let shown = blocks(ofReadme: readme, in: "text")
    #expect(!shown.isEmpty)
    for text in shown { #expect(reports.contains { contains($0, text) }, "not a real report:\n\(text)") }
}
