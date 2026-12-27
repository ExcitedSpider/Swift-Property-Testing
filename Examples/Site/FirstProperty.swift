import PropertyTesting
import Testing

@Test func removingDuplicatesTwiceChangesNothing() throws {
    try check(forAll(Gen.array(of: .int(in: 0...9))) { xs in
        let once = withoutDuplicates(xs)
        return equal(withoutDuplicates(once), once)
    })
}

private func withoutDuplicates(_ xs: [Int]) -> [Int] {
    var seen: Set<Int> = []
    return xs.filter { seen.insert($0).inserted }
}
