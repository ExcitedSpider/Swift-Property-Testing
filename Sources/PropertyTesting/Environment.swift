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

/// The seed and the number of cases for one check. Environment variables win over what the test says, so that
/// tests with a fixed seed can also run longer, or with another one.
struct Settings {
    static let seedVariable = "PROPERTY_TESTING_SEED"
    static let casesVariable = "PROPERTY_TESTING_CASES"

    var seed: UInt64?
    var cases: Int
    /// For the report, if the environment changed anything.
    var note: String?

    /// - Parameter value: The value of an environment variable. An empty one counts as not set, as CI systems do.
    init(seed: UInt64?, cases: Int, environment value: (String) -> String?) throws {
        func parse<N: FixedWidthInteger>(_ name: String, _ expected: String, atLeast minimum: N) throws -> N? {
            guard let text = value(name), !text.isEmpty else { return nil }
            guard let number = N(text), number >= minimum else {
                throw InvalidSetting(name: name, value: text, expected: expected)
            }
            return number
        }
        let newSeed = try parse(Self.seedVariable, "a number from 0 to \(UInt64.max)", atLeast: UInt64(0))
        let newCases = try parse(Self.casesVariable, "a number above 0", atLeast: 1)
        (self.seed, self.cases) = (newSeed ?? seed, newCases ?? cases)

        var (set, replaced): ([String], [String]) = ([], [])
        if let newSeed {
            set.append("\(Self.seedVariable)=\(newSeed)")
            replaced.append(seed.map { "seed \($0)" } ?? "a random seed")
        }
        if let newCases {
            set.append("\(Self.casesVariable)=\(newCases)")
            replaced.append("\(cases) cases")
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
