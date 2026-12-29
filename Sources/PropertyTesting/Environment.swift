#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#elseif canImport(ucrt)
import ucrt
#endif

/// The seed, the number of cases and the limit on shrinking for one check. Environment variables win over what the test says, so that
/// tests with a fixed seed can also run longer, or with another one.
struct Settings {
    static let seedVariable = "PROPERTY_TESTING_SEED"
    static let casesVariable = "PROPERTY_TESTING_CASES"
    static let shrinkLimitVariable = "PROPERTY_TESTING_SHRINK_LIMIT"

    var seed: UInt64?
    var cases: Int
    var shrinkLimit: Int
    /// For the report, if the environment changed anything.
    var note: String?

    /// - Parameter value: The value of an environment variable. An empty one counts as not set, as CI systems do.
    init(seed: UInt64?, cases: Int, shrinkLimit: Int, environment value: (String) -> String?) throws {
        func parse<N: FixedWidthInteger>(_ name: String, _ expected: String, atLeast minimum: N) throws -> N? {
            guard let text = value(name), !text.isEmpty else { return nil }
            guard let number = N(text), number >= minimum else {
                throw InvalidSetting(name: name, value: text, expected: expected)
            }
            return number
        }
        let newSeed = try parse(Self.seedVariable, "a number from 0 to \(UInt64.max)", atLeast: UInt64(0))
        let newCases = try parse(Self.casesVariable, "a number above 0", atLeast: 1)
        let newLimit = try parse(Self.shrinkLimitVariable, "a number from 0", atLeast: 0)
        (self.seed, self.cases, self.shrinkLimit) = (newSeed ?? seed, newCases ?? cases, newLimit ?? shrinkLimit)

        var (set, replaced): ([String], [String]) = ([], [])
        if let newSeed {
            set.append("\(Self.seedVariable)=\(newSeed)")
            replaced.append(seed.map { "seed \($0)" } ?? "a random seed")
        }
        if let newCases {
            set.append("\(Self.casesVariable)=\(newCases)")
            replaced.append("\(cases) cases")
        }
        if let newLimit {
            set.append("\(Self.shrinkLimitVariable)=\(newLimit)")
            replaced.append("shrinkLimit \(shrinkLimit)")
        }
        if !set.isEmpty {
            note = "set by the environment: \(set.joined(separator: " ")), instead of \(replaced.joined(separator: " and "))"
        }
    }
}

/// An environment variable has a value that cannot be used. Ignoring it could hide a typing error.
struct InvalidSetting: Error, CustomStringConvertible {
    let name: String
    let value: String
    let expected: String
    var description: String { "InvalidSetting: \(name) is \(value.debugDescription), not \(expected)" }
}

func environmentVariable(_ name: String) -> String? { getenv(name).map { String(cString: $0) } }

/// Prints at once. Output to a file or a pipe, as in CI, would otherwise wait in a buffer.
package func printNow(_ text: String) {
    print(text)
    fflush(nil)
}
