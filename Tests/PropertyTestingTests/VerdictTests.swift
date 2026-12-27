import PropertyTesting
import Testing

/// Checked on every combination of verdicts, so these are proofs for `Verdict`.
@Suite struct VerdictTests {
    private let all = Verdict.allCases

    @Test func negationIsAnInvolution() {
        for a in all { #expect(!(!a) == a) }
    }

    @Test func deMorgan() {
        for a in all {
            for b in all {
                #expect(!(a && b) == (!a || !b))
                #expect(!(a || b) == (!a && !b))
            }
        }
    }

    @Test(arguments: [true, false])
    func quantifiersAreDual(coversDomain: Bool) {
        for a in all {
            for b in all {
                #expect(!Verdict.forAll([a, b], coversDomain: coversDomain)
                    == Verdict.exists([!a, !b], coversDomain: coversDomain))
            }
        }
    }

    /// The point of the four verdicts: a search that settles nothing never settles
    /// the negation either, and exactly one of a claim and its negation passes.
    @Test func samplingNeverSettlesWhatItCannot() {
        for a in all {
            #expect(Verdict.forAll([a], coversDomain: false) != .proved)
            #expect(Verdict.exists([a], coversDomain: false) != .refuted)
            #expect(a.passes != (!a).passes)
        }
        #expect(!Verdict.exists([.refuted], coversDomain: false).passes)
        #expect(Verdict.forAll([.proved], coversDomain: false) == .notRefuted)
    }
}
