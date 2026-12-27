/// The cases that an exhaustive check tries: all of them, within these limits.
public struct Bound: Sendable {
    /// The longest sequence of steps, and the longest array.
    public let length: Int
    /// How many values `.int` and `.int(in:)` take, the simplest first: 0, -1, 1, …
    /// Other choices, such as those of `element(of:)`, are never limited.
    public let values: Int
    /// The check fails when it needs more cases than this.
    public let cases: Int

    /// Every case with sequences up to `length`, and `values` values for each number.
    public init(length: Int, values: Int, cases: Int = 1_000_000) {
        precondition(length >= 0 && values > 0 && cases > 0)
        (self.length, self.values, self.cases) = (length, values, cases)
    }
}

/// Goes through every sequence of choices, like an odometer: a source makes the
/// choices of `path`, and then 0. The next path raises the last choice that can be.
struct Enumeration {
    var path: [UInt64] = []
    var length: Int
    var values: Int
    /// Only recordings shorter than this are of interest.
    var shorterThan = Int.max

    /// The largest alternative of each choice made.
    var maxima: [UInt64] = []
    /// Whether a sequence could have been longer than `length`.
    var lengthWasCut = false
    /// Whether anything was left out, so that these are not all the cases.
    var isIncomplete = false

    func next(after recording: [UInt64]) -> [UInt64]? {
        guard let last = recording.indices.last(where: { recording[$0] < maxima[$0] }) else { return nil }
        return recording[..<last] + [recording[last] + 1]
    }
}

/// An exhaustive search needs a recording that is too long to be of interest.
struct TooLong: Error {}

/// An exhaustive search needs more cases than allowed.
struct CutShort: Error {}
