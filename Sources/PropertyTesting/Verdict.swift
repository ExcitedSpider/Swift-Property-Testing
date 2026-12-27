/// What a check established about a proposition.
///
/// The cases form a chain, from false to true. Conjunction is the minimum,
/// disjunction the maximum, and negation reverses the chain.
public enum Verdict: Int, Comparable, CaseIterable, Sendable {
    /// False: there is a counterexample, or a finite domain has no witness.
    case refuted
    /// Not settled: a search found no witness. This is not a pass.
    case notProved
    /// Not settled: a search found no counterexample. This is what a sampled test gives.
    case notRefuted
    /// True: there is a witness, or a finite domain was covered completely.
    case proved

    /// Whether a check with this verdict succeeds.
    public var passes: Bool { self >= .notRefuted }

    /// Whether `a` is closer to false.
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// The verdict on the negation.
    public static prefix func ! (a: Self) -> Self { Self(rawValue: 3 - a.rawValue)! }
    /// The verdict on the conjunction: the lesser one.
    public static func && (a: Self, b: Self) -> Self { min(a, b) }
    /// The verdict on the disjunction: the greater one.
    public static func || (a: Self, b: Self) -> Self { max(a, b) }

    /// The verdict of a universal claim, given those of the instances tried.
    /// Without covering the domain, it can be refuted but not proved.
    public static func forAll(_ instances: some Sequence<Verdict>, coversDomain: Bool) -> Self {
        instances.reduce(coversDomain ? .proved : .notRefuted, min)
    }

    /// The dual: without covering the domain, it can be proved but not refuted.
    public static func exists(_ instances: some Sequence<Verdict>, coversDomain: Bool) -> Self {
        instances.reduce(coversDomain ? .refuted : .notProved, max)
    }
}
