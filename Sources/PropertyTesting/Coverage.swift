// What a check says about its cases: how many belong to a class, and how many showed a
// known issue.

extension Proposition {
    /// This claim, with a count of the cases where `condition` holds.
    ///
    ///     ∀(lists, { xs in
    ///         (sorted(xs) ≡ xs.sorted())
    ///             .covering("has duplicates", Set(xs).count < xs.count, atLeast: 0.2)
    ///     })
    ///
    /// The truth value does not change. The report shows the share, also when the check passes: print
    /// what `check` returns.
    ///
    /// The share is that of the cases which reach the claim and are not discarded. It is the observed one, so it
    /// varies with the seed. Set `atLeast` well below the usual share, or the check fails at random. An
    /// exhaustive check only needs one such case, since its shares say nothing about random ones.
    ///
    /// - Parameters:
    ///   - name: Names the class in the report. It can depend on the case, to show how sizes are spread, for example.
    ///   - condition: Whether this case belongs to the class.
    ///   - share: The check fails if less than this part of the cases belongs to the class, from 0 to 1.
    public func covering(
        _ name: String, _ condition: @autoclosure () throws -> Bool, atLeast share: Double = 0
    ) rethrows -> Property {
        precondition((0...1).contains(share), "atLeast is a part of the cases, from 0 to 1")
        return Property(.covering(
            asProperty.formula, CoverageClass(name: name, minimum: share), isMember: try condition()))
    }
}

/// A claim with a known bug: a case where `claim` fails is skipped if `condition` holds, and the search goes on.
///
///     ∀(programs, { program in
///         knownIssue("#12: equal pointers", when: program.comparesPointers) {
///             try program.lostState() ≡ nil
///         }
///     })
///
/// Any other failure is a counterexample as usual. Another bug that meets the condition is skipped too, so
/// keep the condition narrow. Skipped cases count as discards.
///
/// The check fails if no case showed the issue: it may be fixed, or the sample did not reach it. The report says
/// whether any case met the condition.
///
/// It belongs in the body of a quantifier. It cannot go around `equivalent` or `runs`: use `when` of
/// their operations.
///
/// - Parameters:
///   - name: Names the issue in the report.
///   - condition: Whether a failure of this case is the known one.
///   - isIntermittent: True if the check should also pass when the issue does not appear, for one that is rare.
///   - claim: What should be true. If it throws, it fails.
public func knownIssue(
    _ name: String, when condition: @escaping @autoclosure () throws -> Bool, isIntermittent: Bool = false,
    _ claim: @escaping () throws -> some Proposition
) -> Property {
    Property(.known(KnownIssue(name: name, isIntermittent: isIntermittent, condition: condition)) {
        try claim().asProperty.formula
    })
}

package struct CoverageClass {
    let name: String
    let minimum: Double
}

package struct KnownIssue {
    let name: String
    let isIntermittent: Bool
    let condition: () throws -> Bool
}

/// Counts for the classes at one place of the formula, or for the cases there.
struct Coverage {
    struct Class {
        let order: Int
        var count = 0
        var minimum = 0.0
    }

    let order: Int
    var total = 0
    private(set) var classes: [String: Class] = [:]

    init(order: Int) { self.order = order }

    mutating func note(_ group: CoverageClass, isMember: Bool) {
        total += 1
        var entry = classes[group.name] ?? Class(order: classes.count)
        entry.count += isMember ? 1 : 0
        entry.minimum = max(entry.minimum, group.minimum)
        classes[group.name] = entry
    }

    mutating func add(_ later: Coverage) {
        total += later.total
        for (name, group) in later.classes.sorted(by: { $0.value.order < $1.value.order }) {
            var entry = classes[name] ?? Class(order: classes.count)
            entry.count += group.count
            entry.minimum = max(entry.minimum, group.minimum)
            classes[name] = entry
        }
    }

    /// The classes in the order of their first case, with their shares, and whether each is large enough.
    func lines(isExhaustive: Bool) -> [(text: String, isEnough: Bool)] {
        classes.sorted { $0.value.order < $1.value.order }.map { name, group in
            // Not `minimum * total`, which can be rounded up.
            let isEnough = group.minimum == 0
                || (isExhaustive ? group.count > 0 : Double(group.count) / Double(total) >= group.minimum)
            let required = group.minimum == 0 ? "" : isExhaustive ? " (at least one case required)"
                : " (at least \(Self.number(group.minimum * 100))% required)"
            return ("\(share(of: group.count)) \(name)\(required)", isEnough)
        }
    }

    /// Rounded down, so that a share which is too small never looks large enough.
    private func share(of count: Int) -> String {
        let tenths = count * 1_000 / total
        return tenths == 0 && count > 0 ? "under 0.1%" : "\(tenths / 10).\(tenths % 10)%"
    }

    /// At most four decimals, and none for a whole number.
    private static func number(_ value: Double) -> String {
        let text = "\((value * 10_000).rounded() / 10_000)"
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}

/// Counts for the known issue at one place of the formula.
struct KnownIssueCount {
    let order: Int
    let name: String
    let isIntermittent: Bool
    /// Cases where it was the reason of a failure. They were skipped.
    var skipped = 0
    /// Cases that met its condition, but did not fail.
    var passed = 0

    /// Why the check cannot pass, if the issue should have appeared.
    var absence: String? {
        if skipped > 0 || isIntermittent { return nil }
        return passed > 0
            ? "\(name) did not appear. \(passed) case\(passed == 1 ? "" : "s") met its condition, and none failed, so it may be fixed"
            : "\(name) did not appear. No case met its condition, so this says nothing about it"
    }
}

/// `knownIssue` is not in the body of a quantifier, so there is no case to skip.
struct KnownIssueOutsideQuantifier: Error, CustomStringConvertible {
    let name: String
    var description: String {
        "KnownIssueOutsideQuantifier: `knownIssue(\"\(name)\")` must be in the body of a ∀ or ∃. In `equivalent` and `runs`, use `when`"
    }
}

/// The rule of a step contains `covering`, but what it counts would be lost.
struct CoverageInRule: Error, CustomStringConvertible {
    var description: String { "CoverageInRule: `covering` does not work in `ensuring`" }
}
