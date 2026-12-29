import Testing

@testable import PropertyTesting

/// Its usual description must not change, for example since something sorts by it.
private struct Guide: Hashable, CustomStringConvertible, CustomReportStringConvertible {
    let target: Int
    var description: String { "sort key" }
    var reportDescription: String { "guide \(target)" }
}

@Suite struct DescribeTests {
    @Test func aTypeCanHaveItsOwnText() {
        let guide = Guide(target: 1)
        #expect(describe(guide) == "guide 1")
        #expect(describe([guide], [[guide]]) == "[guide 1], [[guide 1]]")
        #expect(describe(guide as Guide? as Any) == "Optional(guide 1)")
        #expect(describe(nil as Guide? as Any) == "nil")
        #expect(describe((guide, 2), (left: "a", right: guide)) == "(guide 1, 2), (left: \"a\", right: guide 1)")
        #expect(describe([Guide(target: 2), guide] as Set) == "[guide 1, guide 2]")
        #expect(describe(["a": guide]) == "[\"a\": guide 1]")
        #expect("\(guide)" == "sort key")
    }

    @Test func otherValuesAreDescribedAsBefore() {
        #expect(describe([1, 2], ["a"], (1, 2), 3 as Int? as Any, "", "a\nb") == "[1, 2], [\"a\"], (1, 2), Optional(3), \"\", \"a\\nb\"")
        #expect(describe([2, 1] as Set, [:] as [Int: Int], [1, 2, 3][...]) == "[1, 2], [:], [1, 2, 3]")
    }

    @Test func reportsUseItEverywhere() {
        let guides = Gen.int(in: 0...9).map { Guide(target: $0) }
        let report = examine(∀(guides, .array(of: guides), { a, b in b ≡ b + [a] }), seed: 1)
        #expect(report.evidence == ["∀ fails for guide 0, []", "  ≡ left:  []", "    right: [guide 0]"], "\(report)")
    }

    @Test func aLongMessageKeepsItsLines() {
        let message = "the state before the step does not cover this one:\n    with \"quotes\" and a \\\n\nlast"
        let report = examine(∀([1], { _ in message as String? ≡ nil }), seed: 1)
        #expect(report.description.hasPrefix(#"""
            refuted
              ∀ fails for 1
                ≡ left:  Optional("""
                  the state before the step does not cover this one:
                      with "quotes" and a \\

                  last
                  """)
                  right: nil
            """#), "\(report)")
    }
}

@Suite struct EnvironmentTests {
    private func settings(_ variables: [String: String], seed: UInt64? = 1, cases: Int = 10_000) throws -> Settings {
        try Settings(seed: seed, cases: cases, shrinkLimit: 1_000) { variables[$0] }
    }

    @Test func theEnvironmentWins() throws {
        let both = try settings(["PROPERTY_TESTING_SEED": "4", "PROPERTY_TESTING_CASES": "40000"])
        #expect(both.seed == 4 && both.cases == 40_000)
        #expect(both.note == "set by the environment: PROPERTY_TESTING_SEED=4 PROPERTY_TESTING_CASES=40000, "
            + "instead of seed 1 and 10000 cases")
        let seed = try settings(["PROPERTY_TESTING_SEED": "\(UInt64.max)"], seed: nil)
        #expect(seed.seed == .max && seed.cases == 10_000 && seed.note?.hasSuffix("instead of a random seed") == true)
    }

    @Test func theLimitOnShrinkingCanBeSet() throws {
        let limit = try settings(["PROPERTY_TESTING_SHRINK_LIMIT": "0"])
        #expect(limit.shrinkLimit == 0 && limit.cases == 10_000)
        #expect(limit.note == "set by the environment: PROPERTY_TESTING_SHRINK_LIMIT=0, instead of shrinkLimit 1000")
        #expect(try settings([:]).shrinkLimit == 1_000)
        #expect(throws: InvalidSetting.self) { _ = try settings(["PROPERTY_TESTING_SHRINK_LIMIT": "-1"]) }
    }

    @Test func withoutVariablesNothingChanges() throws {
        for variables in [[:], ["PROPERTY_TESTING_SEED": "", "PROPERTY_TESTING_CASES": ""]] {
            let same = try settings(variables)
            #expect(same.seed == 1 && same.cases == 10_000 && same.note == nil)
        }
    }

    @Test func aWrongValueIsAnError() {
        for (name, value) in [
            ("SEED", "-1"), ("SEED", "x"), ("SEED", "18446744073709551616"), ("CASES", "0"), ("CASES", "10k"), ("CASES", " 5"),
        ] {
            #expect(throws: InvalidSetting.self) { try settings(["PROPERTY_TESTING_" + name: value]) }
        }
    }

    @Test func variablesAreReadFromTheProcess() {
        #expect(environmentVariable("PATH")?.isEmpty == false)
        #expect(environmentVariable("PROPERTY_TESTING_NO_SUCH_NAME") == nil)
    }
}
