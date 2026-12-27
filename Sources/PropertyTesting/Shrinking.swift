/// The shrinking order: shorter recordings first, then lexicographically smaller.
/// It is well-founded, so a chain of strictly smaller recordings is finite.
func isSimpler(_ a: [UInt64], than b: [UInt64]) -> Bool {
    a.count != b.count ? a.count < b.count : a.lexicographicallyPrecedes(b)
}

struct ShrunkRecording {
    var recording: [UInt64]
    var runs = 0
    var ranOutOfBudget = false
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

/// Simplifies a failing recording until no pass improves it.
///
/// `failing` replays a candidate, and returns the choices actually made if that
/// fails, or nil if not. Those can differ from the candidate, so they are what
/// must be strictly simpler than the best so far. The result is a local minimum.
func shrink(_ start: [UInt64], budget: Int, failing: ([UInt64]) -> [UInt64]?) -> ShrunkRecording {
    var best = ShrunkRecording(recording: start)

    func attempt(_ candidate: [UInt64]) -> Bool {
        guard isSimpler(candidate, than: best.recording) else { return false }
        guard best.runs < budget else {
            best.ranOutOfBudget = true
            return false
        }
        best.runs += 1
        guard let actual = failing(candidate), isSimpler(actual, than: best.recording) else { return false }
        best.recording = actual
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
    /// when values must stay equal, such as a key used twice.
    func lowerValues() -> Bool {
        // Sorted, since a Set's order differs between processes.
        for value in Set(best.recording).sorted(by: >) {
            for lower in lowerings(of: value) {
                if attempt(best.recording.map { $0 == value ? lower : $0 }) { return true }
            }
        }
        for index in best.recording.indices {
            for lower in lowerings(of: best.recording[index]) {
                var candidate = best.recording
                candidate[index] = lower
                if attempt(candidate) { return true }
            }
        }
        return false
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

    while !best.ranOutOfBudget,
        deleteBlocks() || lowerValues() || lowerTogether() || lowerAndDelete() || moveAmounts() || reorder()
            || lowerSomeEqual() || deleteAndRaise()
    {}
    return best
}
