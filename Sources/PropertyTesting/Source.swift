/// Throw this from a generator or a property to reject the current case.
///
/// It restricts the domain of the innermost quantifier: the claim is then only
/// about the values that are not rejected. Reports count the rejected ones.
/// Any other error is a failure.
public struct Discard: Error {
    /// The error that rejects a case.
    public init() {}
}

/// Where generators get their choices. It records each one, and shrinking
/// simplifies the recording and runs the generator on it again.
///
/// A replayed recording may not fit the generator, so replay never fails:
/// - when the recording has run out, every further choice is 0;
/// - a choice above the bound asked for becomes the bound.
///
/// `recording` holds the choices actually returned. Choices left over are dropped.
public struct Source {
    /// A case that needs more choices than this is discarded, so that a
    /// generator that never stops cannot hang the check.
    public static let limit = 10_000

    package private(set) var recording: [UInt64] = []
    /// Where the recording has the elements of sequences and arrays, each with the
    /// choice before it. Shrinking removes and replaces whole elements.
    package private(set) var elements: [Range<Int>] = []
    private var rng: SeededRNG?
    private var replayed: [UInt64] = []
    /// Set only in an exhaustive check.
    private(set) var enumeration: Enumeration?

    package init(rng: SeededRNG) { self.rng = rng }
    package init(replaying choices: [UInt64]) { replayed = choices }
    init(_ enumeration: Enumeration) { self.enumeration = enumeration }

    /// A number in `0...max`, uniform when random. Smaller numbers count as
    /// simpler, so give the simplest alternative 0.
    ///
    /// An exhaustive check tries every alternative, so use `.int` for a number that
    /// can be large.
    public mutating func choose(upTo max: UInt64) throws -> UInt64 {
        try record(max) { $0.upTo(max) }
    }

    /// One of the alternatives, each as likely as its weight. An exhaustive check tries
    /// each once, whatever its weight.
    package mutating func choose(weights: [Int]) throws -> Int {
        Int(try record(UInt64(weights.count - 1)) { rng in
            var rest = rng.below(weights.reduce(0, +))
            return UInt64(weights.firstIndex { weight in
                rest -= weight
                return rest < 0
            }!)
        })
    }

    /// Which of a number of candidates to take that is not known yet. An exhaustive
    /// check tries the first ones.
    mutating func chooseCandidate() throws -> Int {
        let max: UInt64 = 1 << 20 - 1
        return Int(try isExhaustive ? chooseNumber(upTo: max) : choose(upTo: max))
    }

    /// Like `choose`, but half of the random choices are 0.
    mutating func chooseMostlyZero(upTo max: UInt64) throws -> UInt64 {
        try record(max) { $0.below(2) == 0 ? 0 : $0.upTo(max) }
    }

    /// Like `choose`, for a number: an exhaustive check tries only the smallest ones.
    /// A random choice from a large range prefers small numbers of every magnitude,
    /// and sometimes the largest ones.
    mutating func chooseNumber(upTo max: UInt64) throws -> UInt64 {
        if let enumeration, max >= enumeration.values {
            markIncomplete()
            return try record(UInt64(enumeration.values - 1)) { _ in 0 }
        }
        if max < 256 { return try choose(upTo: max) }
        return try record(max) { rng in
            if rng.below(16) == 0 { return max - rng.upTo(min(max, 3)) }
            let width = rng.below(UInt64.bitWidth - max.leadingZeroBitCount + 1)
            let raw = width == 0 ? 0 : rng.next() >> UInt64(64 - width)
            return min(raw, max)
        }
    }

    /// Whether a list of `count` elements gets another one: 1 for yes, with
    /// probability `(outOf - 1) / outOf`.
    mutating func chooseToContinue(after count: Int, outOf: Int) throws -> Bool {
        if let enumeration, count >= enumeration.length {
            self.enumeration?.lengthWasCut = true
            markIncomplete()
            return try record(0) { _ in 0 } == 1
        }
        return try record(1) { $0.below(outOf) == 0 ? 0 : 1 } == 1
    }

    /// The same for a list whose length is in `count`. It always takes one choice, also where the
    /// answer is fixed. Then all elements look alike, and one that is removed from the longest
    /// list leaves the choice that ends it.
    mutating func chooseToContinue(after tried: Int, in count: ClosedRange<Int>) throws -> Bool {
        if tried < count.lowerBound {
            _ = try record(isExhaustive ? 0 : 1) { _ in 1 }
            return true
        }
        if tried == count.upperBound { return try record(0) { _ in 0 } == 1 }
        return try chooseToContinue(after: tried, outOf: 10)
    }

    /// Adds the choices of a nested search, so that replay can repeat them.
    mutating func append(_ other: Source) {
        elements += other.elements.map { $0.lowerBound + recording.count..<$0.upperBound + recording.count }
        recording += other.recording
        // They are not alternatives of this search.
        enumeration?.maxima += other.recording
    }

    var isExhaustive: Bool { enumeration != nil }

    /// Says that the choices from `start` on made one element.
    mutating func markElement(from start: Int) { elements.append(start..<recording.count) }

    /// Says that an exhaustive check does not get to see every case.
    mutating func markIncomplete() { enumeration?.isIncomplete = true }

    private mutating func record(_ max: UInt64, _ random: (inout SeededRNG) -> UInt64) throws -> UInt64 {
        guard recording.count < Self.limit else {
            markIncomplete()
            throw Discard()
        }
        let choice: UInt64
        if var rng {
            choice = random(&rng)
            self.rng = rng
        } else if let enumeration {
            // One more choice would make it too long.
            guard recording.count + 1 < enumeration.shorterThan else { throw TooLong() }
            choice = recording.count < enumeration.path.count ? enumeration.path[recording.count] : 0
            self.enumeration?.maxima.append(max)
        } else {
            choice = recording.count < replayed.count ? min(replayed[recording.count], max) : 0
        }
        recording.append(choice)
        return choice
    }
}
