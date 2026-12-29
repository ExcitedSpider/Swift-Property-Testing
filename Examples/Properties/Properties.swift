// Every example in the README, run as tests.
import PropertyTesting
import Testing

let lists = Gen.array(of: .int)
// Few keys, so that they collide. Two draws from `.int` are almost never equal.
let keys = Gen.int(in: 0...9)
let dictionaries = Gen.array(of: keys).map { keys in
    Dictionary(keys.map { ($0, $0) }, uniquingKeysWith: { $1 })
}

func mergeSort(_ xs: [Int]) -> [Int] {
    guard xs.count > 1 else { return xs }
    var left = mergeSort(Array(xs[..<(xs.count / 2)]))[...]
    var right = mergeSort(Array(xs[(xs.count / 2)...]))[...]
    var merged: [Int] = []
    while let l = left.first, let r = right.first {
        merged.append(l <= r ? left.removeFirst() : right.removeFirst())
    }
    return merged + left + right
}

@Test func mergeSortBehavesLikeSorted() throws {
    try check(forAll(Gen.array(of: .int)) { xs in equal(mergeSort(xs), xs.sorted()) })
}

@Test func readOverWrite() throws {
    try check(∀(dictionaries, keys, keys, .int, { d, k, j, v in
        var updated = d
        updated[k] = v
        return updated[j] ≡ (j == k ? v : d[j])
    }))
}

@Test func halvingIsMonotone() throws {
    try check(∀(.int, .int, { x, y in x ≤ y ⇒ x / 2 ≤ y / 2 }))
}

@Test func orderIsTransitive() throws {
    try check(∀(keys, keys, keys, { x, y, z in x ≤ y ⇒ y ≤ z ⇒ x ≤ z }))
}

@Test func everyNonzeroResidueHasAnInverse() throws {
    try check(∀(1..<7, { a in ∃(1..<7, { b in a * b % 7 == 1 }) }))
}

@Test func noSquareIsTwoModuloFive() throws {
    try check(¬∃(0..<5, { x in x * x % 5 == 2 }))
}

@Test func nonemptyListsHaveALeastElement() throws {
    try check(∀(lists, { xs in
        ¬xs.isEmpty ⇒ ∃(xs, { m in ∀(xs, { x in m ≤ x }) ∧ m ∈ xs })
    }))
}

/// The same, with the spelled-out names.
@Test func nonemptyListsHaveALeastElementSpelledOut() throws {
    try check(forAll(lists) { xs in
        !xs.isEmpty ==> exists(in: xs) { m in
            forAll(in: xs) { x in m <= x } && xs.contains(m)
        }
    })
}

/// An even number, or the text of one.
let evenOrText: Gen<String> = .oneOf(
    Gen.int(in: 0...50).map { "\($0 * 2)" },
    Gen { source in
        let digits = try source.choose(upTo: 9)
        return "even: \(digits * 2)"
    })

@Test func customGenerator() throws {
    try check(∀(evenOrText, { text in
        text.last.map { "02468".contains($0) } ?? false
    }))
}

@Test func reversingTwiceChangesNothing() throws {
    try check(∀(lists, { xs in Array(xs.reversed().reversed()) ≡ xs }), exhaustively: Bound(length: 4, values: 5))
}

@Test func readOverWriteMeetsEqualKeys() throws {
    let report = try check(∀(dictionaries, keys, keys, .int, { d, k, j, v in
        var updated = d
        updated[k] = v
        return (updated[j] ≡ (j == k ? v : d[j]))
            .covering("same key", j == k, atLeast: 0.05)
            .covering("new key", d[k] == nil)
    }))
    print(report)
}

/// Stores a number as a `Double`, which has 53 bits for its digits.
func storedAndRead(_ x: Int) -> Int? { Int(exactly: Double(x)) }

@Test func storingKeepsTheNumber() throws {
    try check(∀(.int, { x in
        knownIssue("#12: large numbers are rounded", when: x.magnitude > 1 << 53) {
            storedAndRead(x) ≡ x
        }
    }))
}

/// Each step depends on the ones before it: no register goes above 3.
private let programs = Gen.steps(from: [0, 0], count: 1...8) { registers, source -> String? in
    let register = Int(try source.choose(upTo: 1))
    guard registers[register] < 3 else { return nil }
    registers[register] += 1
    return "increment \(register)"
}

@Test func registersCountTheIncrements() throws {
    try check(∀(programs, { run in run.steps.count ≡ run.state.reduce(0, +) }))
}

/// Each function has some work, and calls earlier functions.
private struct Function { let work: Int, calls: [Int] }

private let functions = Gen.steps(from: 0, count: 1...6) { index, source -> Function? in
    let work = Int(try source.choose(upTo: 9))
    // How far back each called function is.
    let back = try Gen.array(of: .int(in: 1...5), count: 0...2).run(&source)
    defer { index += 1 }
    return Function(work: work, calls: back.map { index - $0 }.filter { $0 >= 0 })
}

/// The functions, and the ones that the main program calls.
private let callingPrograms = Gen { source in
    let functions = try functions.run(&source).steps
    let calls = Gen.array(of: .element(of: functions.indices.reversed()), count: 1...4)
    return (functions: functions, main: try calls.run(&source))
}

@Test func functionsCallEarlierOnes() throws {
    try check(∀(callingPrograms, { program in
        program.functions.enumerated().allSatisfy { index, function in function.calls.allSatisfy { $0 < index } }
            && program.main.allSatisfy(program.functions.indices.contains)
    }))
}
