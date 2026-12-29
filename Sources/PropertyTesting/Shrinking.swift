/// Shorter recordings first, then lexicographically smaller.
func isSimpler(_ a: [UInt64], than b: [UInt64]) -> Bool {
    a.count != b.count ? a.count < b.count : a.lexicographicallyPrecedes(b)
}

/// The shrinking order: fewer steps and array elements first, then the simpler
/// recording. It is well-founded, so a chain of strictly simpler cases is finite.
func isSimpler(_ a: Source, than b: Source) -> Bool {
    a.elements.count != b.elements.count ? a.elements.count < b.elements.count : isSimpler(a.recording, than: b.recording)
}

struct Shrunk {
    var source: Source
    var recording: [UInt64] { source.recording }
    var runs = 0
    /// The setting that ended shrinking early, if one did.
    var stoppedBy: String?
}

/// Smaller numbers worth trying, smallest first: 0, each set bit cleared, and
/// steps that halve the distance to `value`, ending at `value - 1`.
func simplerValues(than value: UInt64) -> [UInt64] {
    var result: Set<UInt64> = []
    for shift in 0..<64 {
        let bit = UInt64(1) << UInt64(shift)
        if value & bit != 0 { result.insert(value & ~bit) }
        let step = value >> UInt64(shift)
        if step > 0 { result.insert(value - step) }
    }
    return result.sorted()
}

/// Smaller numbers to try, smallest first. Each step also comes in an even size,
/// which keeps the sign of an `Int`: that is the lowest bit of its choice.
private func lowerings(of value: UInt64) -> [UInt64] {
    var result: Set<UInt64> = []
    for lower in simplerValues(than: value) {
        let evenStep = (value - lower) & ~1
        result.insert(lower)
        if evenStep > 0 { result.insert(value - evenStep) }
    }
    return result.sorted()
}

/// Elements to try in the place of others: of every kind in the recording, with
/// arguments of 0 and 1. The kind is taken to be the first choice of an element, after
/// the one that says that there is an element.
private func simpleElements(like source: Source) -> [[UInt64]] {
    var kinds: Set<[UInt64]> = []
    var result: Set<[UInt64]> = []
    for element in source.elements where kinds.count < 32 {
        let choices = Array(source.recording[element])
        let arguments = max(choices.count - 2, 0)
        guard kinds.insert(choices.prefix(2) + [UInt64(arguments)]).inserted else { continue }
        // Up to the last three arguments vary.
        for bits in 0..<(1 << min(arguments, 3)) {
            var simple = choices.prefix(2) + Array(repeating: 0, count: arguments)
            for index in 0..<min(arguments, 3) { simple[simple.count - 1 - index] = UInt64(bits >> index & 1) }
            result.insert(Array(simple))
        }
    }
    return result.sorted { isSimpler($0, than: $1) }
}

/// The same for two recordings that replay alike. Replay reads 0 where a recording has
/// run out, so zeros at the end do not count. Unlike `Hasher`, it does not differ
/// between processes.
private func fingerprint(_ recording: [UInt64]) -> UInt64 {
    let end = recording.lastIndex { $0 != 0 }.map { $0 + 1 } ?? 0
    return recording[..<end].reduce(0) { hash, choice in
        var mixer = SeededRNG(seed: hash ^ choice)
        return mixer.next()
    }
}

/// Simplifies a failing recording until no pass improves it.
///
/// `failing` replays a candidate, and returns the choices actually made if that
/// fails, or nil if not. Those can differ from the candidate, so they are what
/// must be strictly simpler than the best so far. The result is a local minimum,
/// unless `failing` has run `limit` times or the time is up.
func shrink(
    _ start: Source, limit: Int, isTimeUp: () -> Bool = { false }, failing: ([UInt64]) -> Source?
) -> Shrunk {
    var best = Shrunk(source: start)
    let simpleElements = simpleElements(like: start)
    /// What was replayed so far. It need not be replayed again: `best` only gets simpler,
    /// so what was rejected once would be rejected now. Storing the recordings
    /// themselves could take a gigabyte. If two had the same fingerprint, one would
    /// not be tried.
    var tried: Set<UInt64> = []

    /// `hasFewerElements` is for a candidate that can be simpler although it is longer.
    func attempt(_ candidate: [UInt64], hasFewerElements: Bool = false) -> Bool {
        guard best.stoppedBy == nil, hasFewerElements || isSimpler(candidate, than: best.recording) else { return false }
        let fingerprint = fingerprint(candidate)
        guard !tried.contains(fingerprint) else { return false }
        best.stoppedBy = best.runs >= limit ? "shrinkLimit" : isTimeUp() ? "shrinkFor" : nil
        guard best.stoppedBy == nil else { return false }
        tried.insert(fingerprint)
        best.runs += 1
        guard let actual = failing(candidate), isSimpler(actual, than: best.source) else { return false }
        best.source = actual
        return true
    }

    /// Block lengths: large ones by halving, then every small one, since an array
    /// element can take any number of choices.
    func blockLengths() -> [Int] {
        var lengths: [Int] = []
        var length = best.recording.count
        while length > 8 {
            lengths.append(length)
            length /= 2
        }
        return lengths + (1...8).reversed()
    }

    /// Removes whole elements, the largest first: a definition or a loop with all it has inside.
    /// This comes first, since it takes one run for each element.
    func deleteElements() -> Bool {
        var improved = false
        var largest = Int.max
        while let length = best.source.elements.map(\.count).filter({ $0 < largest }).max(), length > 0 {
            var end = Int.max
            // From the last one. `elements` changes when one is removed.
            while let start = best.source.elements.filter({ $0.count == length && $0.lowerBound < end })
                .map(\.lowerBound).max() {
                var candidate = best.recording
                candidate.removeSubrange(start..<start + length)
                if attempt(candidate) { improved = true }
                end = start
            }
            largest = length
        }
        return improved
    }

    /// Removes an element and lowers later numbers by 1, all that are equal or one of them: for
    /// numbers that say which element is meant, and that count on from the one that is gone.
    func deleteElementAndLower() -> Bool {
        for element in best.source.elements.sorted(by: { ($0.count, $0.lowerBound) > ($1.count, $1.lowerBound) }) {
            var shorter = best.recording
            shorter.removeSubrange(element)
            let later = shorter.indices.filter { $0 >= element.lowerBound && shorter[$0] > 0 }
            for value in Set(later.map { shorter[$0] }).sorted() {
                var candidate = shorter
                for index in later where shorter[index] == value { candidate[index] -= 1 }
                if attempt(candidate) { return true }
            }
            for index in later {
                var candidate = shorter
                candidate[index] -= 1
                if attempt(candidate) { return true }
            }
        }
        return false
    }

    func deleteBlocks() -> Bool {
        var improved = false
        for length in blockLengths() {
            var start = best.recording.count - length
            while start >= 0 {
                var candidate = best.recording
                candidate.removeSubrange(start..<start + length)
                if attempt(candidate) { improved = true }
                start = min(start - 1, best.recording.count - length)
            }
        }
        return improved
    }

    /// Lowers a number everywhere it occurs, or in one place. The first is needed
    /// when values must stay equal, such as a key used twice. It goes through the whole
    /// recording before blocks are deleted again, since that takes many more runs.
    func lowerValues() -> Bool {
        var improved = false
        // Sorted, since a Set's order differs between processes.
        for value in Set(best.recording).sorted(by: >) {
            for lower in lowerings(of: value) {
                if attempt(best.recording.map { $0 == value ? lower : $0 }) {
                    improved = true
                    break
                }
            }
        }
        var index = 0
        while index < best.recording.count {
            for lower in lowerings(of: best.recording[index]) {
                var candidate = best.recording
                candidate[index] = lower
                if attempt(candidate) {
                    improved = true
                    break
                }
            }
            index += 1
        }
        return improved
    }

    /// Lowers one number and every occurrence of another by the same amount, which
    /// keeps their distance: for keys that must be neighbours, for example.
    func lowerTogether() -> Bool {
        for index in best.recording.indices where best.recording[index] > 0 {
            let value = best.recording[index]
            for other in Set(best.recording).sorted(by: >) where other != value && other > 0 {
                for amount in [min(value, other), 2, 1] where amount <= min(value, other) {
                    var candidate = best.recording.map { $0 == other ? $0 - amount : $0 }
                    candidate[index] = value - amount
                    if attempt(candidate) { return true }
                }
            }
        }
        return false
    }

    /// Lowers equal numbers together when others are equal only by accident, such as
    /// a flag: all from some place on, or just two. It also tries to raise a later
    /// number by 1, which keeps two values distinct that must differ.
    func lowerSomeEqual() -> Bool {
        for first in best.recording.indices where best.recording[first] > 0 {
            let value = best.recording[first]
            let equal = best.recording.indices.filter { $0 >= first && best.recording[$0] == value }
            for group in [equal] + equal.dropFirst().map({ [first, $0] }) {
                for lower in Set([0, value / 2, value - 1]).sorted() {
                    var candidate = best.recording
                    for index in group { candidate[index] = lower }
                    if attempt(candidate) { return true }
                    for raised in candidate.indices where raised > first && candidate[raised] < .max {
                        if group.contains(raised) { continue }
                        candidate[raised] += 1
                        if attempt(candidate) { return true }
                        candidate[raised] -= 1
                    }
                }
            }
        }
        return false
    }

    /// Deletes a block and raises another number by 1, which may make up for it.
    func deleteAndRaise() -> Bool {
        for length in (1...4).reversed() {
            for start in stride(from: 0, through: best.recording.count - length, by: 1) {
                var candidate = best.recording
                candidate.removeSubrange(start..<start + length)
                for raised in candidate.indices where candidate[raised] < .max {
                    candidate[raised] += 1
                    if attempt(candidate) { return true }
                    candidate[raised] -= 1
                }
            }
        }
        return false
    }

    /// Lowers a number and deletes a later block: for a length chosen up front.
    func lowerAndDelete() -> Bool {
        for index in best.recording.indices where best.recording[index] > 0 {
            for length in 1...4 {
                for start in stride(from: index + 1, through: best.recording.count - length, by: 1) {
                    var candidate = best.recording
                    candidate[index] -= 1
                    candidate.removeSubrange(start..<start + length)
                    if attempt(candidate) { return true }
                }
            }
        }
        return false
    }

    /// Lowers a number to 0 and raises a later one, by the same amount so that a
    /// total can end up in one place, or by 1 so that two values can stay distinct.
    func moveAmounts() -> Bool {
        for index in best.recording.indices where best.recording[index] > 0 {
            for later in best.recording.indices where later > index && later <= index + 8 {
                for amount in [best.recording[index], 1] {
                    let (sum, overflow) = best.recording[later].addingReportingOverflow(amount)
                    if overflow { continue }
                    var candidate = best.recording
                    candidate[index] = 0
                    candidate[later] = sum
                    if attempt(candidate) { return true }
                    // Without the element, if the choice before it is an array's flag.
                    if index > 0 {
                        candidate.removeSubrange(index - 1...index)
                        if attempt(candidate) { return true }
                    }
                }
            }
        }
        return false
    }

    /// Exchanges two neighbouring blocks of the same length, to sort elements.
    func reorder() -> Bool {
        for length in 1...4 {
            for start in stride(from: 0, through: best.recording.count - 2 * length, by: 1) {
                let middle = start + length
                var candidate = best.recording
                candidate.replaceSubrange(
                    start..<middle + length,
                    with: best.recording[middle..<middle + length] + best.recording[start..<middle])
                if attempt(candidate) { return true }
            }
        }
        return false
    }

    /// Two elements that do not overlap, in order. The last ones come first.
    func pairsOfElements() -> [(Range<Int>, Range<Int>)] {
        let elements = best.source.elements.sorted { ($0.lowerBound, $0.upperBound) > ($1.lowerBound, $1.upperBound) }
        return elements.indices.flatMap { index in
            elements[(index + 1)...].filter { $0.upperBound <= elements[index].lowerBound }.map { ($0, elements[index]) }
        }
    }

    /// Removes two elements that need not be neighbours, such as a lock and its unlock.
    func deleteTwoElements() -> Bool {
        for (first, second) in pairsOfElements() {
            var candidate = best.recording
            candidate.removeSubrange(second)
            candidate.removeSubrange(first)
            if attempt(candidate) { return true }
        }
        return false
    }

    /// Puts one simple element in the place of two, when no part of the sequence is
    /// too much, but another sequence does the same in fewer steps.
    func replaceTwoElements() -> Bool {
        for (first, second) in pairsOfElements() {
            for element in simpleElements {
                for kept in [second, first] {
                    var candidate = best.recording
                    candidate.replaceSubrange(second, with: kept == second ? element : [])
                    candidate.replaceSubrange(first, with: kept == first ? element : [])
                    if attempt(candidate, hasFewerElements: true) { return true }
                }
            }
        }
        return false
    }

    while best.stoppedBy == nil,
        deleteElements() || deleteBlocks() || lowerValues() || deleteElementAndLower() || lowerTogether()
            || lowerAndDelete() || moveAmounts() || reorder() || lowerSomeEqual() || deleteAndRaise()
            || deleteTwoElements() || replaceTwoElements()
    {}
    return best
}
