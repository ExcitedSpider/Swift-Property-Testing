/// Throws a `PropertyFailure` unless the verdict on `property` passes. If it does, print the result to see
/// how many cases there were, and the shares that `covering` asks for.
///
/// - Parameters:
///   - property: What should be true.
///   - seed: Repeats an earlier run. Random by default, and always in the report.
///   - cases: How many samples each search tries.
///   - shrinkLimit: How many times shrinking may run the property. Raise it if the report says that
///     shrinking stopped at the limit. With 0, the counterexample is reported as it was found.
///   - shrinkFor: How long shrinking may take, if there is a limit. It stops after the run of the property
///     that passes this time. A slower machine may then find a larger counterexample with the same seed.
///   - recording: Repeats only the counterexample with this recording, from a report.
///
/// A trap in the code under test, such as an index out of range, ends the process
/// without a report. To find such a case, pass a fixed `seed`.
///
/// If the check has taken 5 seconds and is still shrinking, it prints the smallest counterexample so far.
///
/// The environment variables `PROPERTY_TESTING_SEED`, `PROPERTY_TESTING_CASES` and `PROPERTY_TESTING_SHRINK_LIMIT`
/// win over `seed`, `cases` and `shrinkLimit`, except with `replaying`.
@discardableResult
public func check(
    _ property: some Proposition, seed: UInt64? = nil, cases: Int = 1_000, shrinkLimit: Int = 20_000,
    shrinkFor: Duration? = nil, replaying recording: [UInt64]? = nil
) throws -> CheckReport {
    // A recording is one case, which nothing else should change.
    let settings = try Settings(seed: seed, cases: cases, shrinkLimit: shrinkLimit) {
        recording == nil ? environmentVariable($0) : nil
    }
    var report = examine(
        property, seed: settings.seed, cases: settings.cases, shrinkLimit: settings.shrinkLimit, shrinkFor: shrinkFor,
        replaying: recording)
    if let note = settings.note { report.notes.insert(note, at: 0) }
    if !report.passes { throw PropertyFailure(report: report) }
    return CheckReport(report: report)
}

/// Tries every case up to `bound`, and throws a `PropertyFailure` unless all pass.
/// It says nothing about cases beyond the bound.
///
/// The counterexample in the report is the simplest one: no shorter sequence within
/// the bound fails.
@discardableResult
public func check(_ property: some Proposition, exhaustively bound: Bound) throws -> CheckReport {
    let report = examine(property, exhaustively: bound)
    if !report.passes { throw PropertyFailure(report: report) }
    return CheckReport(report: report)
}

/// What a check that passed found. Its description has the verdict, the number of cases and discards, the
/// shares that `covering` asks for, and the cases skipped by `knownIssue`.
public struct CheckReport: CustomStringConvertible {
    package let report: Report
    public var description: String { report.description }
}

/// What a failed check throws. Its description is the report: the verdict, the shrunk counterexample and how
/// to repeat it.
public struct PropertyFailure: Error, CustomStringConvertible {
    package let report: Report
    public var description: String { report.description }
}

package struct Report: CustomStringConvertible {
    package enum Outcome {
        case settled(Verdict)
        case threw(any Error)
        /// The verdict would pass, but part of the formula was never exercised.
        case vacuous
        /// The verdict would pass, but these requirements of operations were never met.
        case neverEnabled([String])
        /// The verdict would pass, but these known issues did not appear.
        case missingIssues([String])
        /// The verdict would pass, but there were too few cases of these classes.
        case tooFew([String])
        case gaveUp
        /// An exhaustive check needed too many cases. It covered every one with
        /// sequences up to `length`, if any.
        case cutShort(length: Int?)
    }

    package internal(set) var outcome: Outcome
    package internal(set) var evidence: [String] = []
    package let seed: UInt64
    /// Set for an exhaustive check, which has no use for a seed.
    package internal(set) var bound: Bound?
    package internal(set) var cases = 0
    package internal(set) var discards = 0
    /// The refuter's choices for a counterexample. Empty if it made none.
    package internal(set) var recording: [UInt64] = []
    package internal(set) var notes: [String] = []

    package var passes: Bool {
        if case .settled(let verdict) = outcome { verdict.passes } else { false }
    }

    package var headline: String {
        switch outcome {
        case .settled(.proved): "proved"
        case .settled(.notRefuted): "passed: no counterexample found"
        case .settled(.notProved): "inconclusive: no witness found, which does not show that none exists"
        case .settled(.refuted): "refuted"
        case .threw(let error): "threw \(error)"
        case .vacuous: "vacuous: the left side of a ==> never held, or a forAll never had an element"
        case .neverEnabled(let names): "vacuous: \(names.joined(separator: "; "))"
        case .missingIssues(let absences): "known issue \(absences.joined(separator: "; "))"
        case .tooFew(let shares): "too few cases: \(shares.joined(separator: "; "))"
        case .gaveUp: "gave up: too many samples were discarded"
        case .cutShort(nil): "incomplete: stopped before every case was tried"
        case .cutShort(let length?):
            "incomplete: stopped before every case was tried. Up to length \(length), there is no counterexample"
        }
    }

    package var description: String {
        var lines = [headline] + evidence.flatMap { Self.indented("  " + $0) }
        let search = bound.map { "every case up to length \($0.length) with \($0.values) value\($0.values == 1 ? "" : "s")" } ?? "seed \(seed)"
        lines.append("  \(search), \(cases) cases, \(discards) discards")
        lines += notes.map { "  " + $0 }
        if !recording.isEmpty { lines.append("  replaying: \(recording)") }
        return lines.joined(separator: "\n")
    }

    /// The lines of a text, all with the indentation of the first one.
    private static func indented(_ text: String) -> [String] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let indentation = String(repeating: " ", count: text.prefix { $0 == " " }.count + 2)
        return [String(lines[0])] + lines.dropFirst().map { $0.isEmpty ? "" : indentation + $0 }
    }
}

/// Evaluates a property, and shrinks the counterexample if there is one. If that is slow, `announce` gets the
/// smallest counterexample so far, once: shrinking can take an hour, and a check that says nothing looks stuck.
package func examine(
    _ property: some Proposition, seed: UInt64? = nil, cases: Int = 1_000, shrinkLimit: Int = 20_000,
    shrinkFor: Duration? = nil, replaying recording: [UInt64]? = nil,
    announceAfter patience: Duration = .seconds(5), announce: (String) -> Void = printNow
) -> Report {
    precondition(cases > 0, "a check without cases would pass vacuously")
    precondition(shrinkLimit >= 0, "shrinkLimit cannot be negative")
    precondition(shrinkFor.map { $0 >= .zero } ?? true, "shrinkFor cannot be negative")
    let start = ContinuousClock.now
    let formula = property.asProperty.formula
    let seed = seed ?? .random(in: .min ... .max)
    let evaluator = recording.map(Evaluator.init(replaying:)) ?? Evaluator(seed: seed, cases: cases)
    return examine(
        formula, evaluator, seed: seed, shrinkLimit: shrinkLimit, shrinkFor: shrinkFor, replaying: recording,
        startedAt: start, announceAfter: patience, announce: announce, afterSearch: {})
}

/// Shrinks the counterexample if there is one, after calling `afterSearch`.
func examine(
    _ formula: Formula, _ evaluator: Evaluator, seed: UInt64, shrinkLimit: Int, shrinkFor: Duration?,
    replaying recording: [UInt64]?, startedAt start: ContinuousClock.Instant, announceAfter patience: Duration,
    announce: (String) -> Void, afterSearch: () throws -> Void
) rethrows -> Report {
    var report = Report(outcome: .gaveUp, seed: seed)

    let failure = report.evaluate(formula, evaluator, isReplay: recording != nil)
    report.cases = evaluator.cases
    report.discards = evaluator.discards
    try afterSearch()

    guard let failure else { return report }
    report.recording = failure.recording
    guard recording == nil, !failure.recording.isEmpty else { return report }
    guard var smallest = replay(formula, failure.recording) else {
        report.recording = []
        report.notes.append("not shrunk: it depends on the search for a witness, so only the seed repeats it")
        return report
    }

    func use(_ failure: Failure) {
        report.outcome = failure.outcome
        report.evidence = failure.evidence
        report.recording = failure.recording
    }
    let deadline = shrinkFor.map { ContinuousClock.now + $0 }
    var hasAnnounced = false
    let shrunk = shrink(smallest.source, limit: shrinkLimit, isTimeUp: { deadline.map { .now >= $0 } ?? false }) { candidate in
        if !hasAnnounced, .now - start >= patience {
            hasAnnounced = true
            use(smallest)
            announce("Found a counterexample and still shrinking it. The smallest so far:\n\(report)")
        }
        guard let found = replay(formula, candidate) else { return nil }
        if isSimpler(found.source, than: smallest.source) { smallest = found }
        return found.source
    }
    use(smallest)
    report.notes.append(
        "shrunk from \(failure.recording.count) to \(smallest.recording.count) choices in \(shrunk.runs) runs"
            + (shrunk.stoppedBy.map { " (stopped at \($0), may not be minimal)" } ?? ""))
    if failure.headline != smallest.headline {
        report.notes.append("before shrinking, it \(failure.headline)")
    }
    return report
}

/// Evaluates a property on every case up to `bound`. It starts with short sequences,
/// so that a counterexample has as few elements as possible.
package func examine(_ property: some Proposition, exhaustively bound: Bound) -> Report {
    let formula = property.asProperty.formula
    var remaining = bound.cases
    var length = 0
    while true {
        let evaluator = Evaluator(bound: bound, length: length, remaining: remaining)
        var report = Report(outcome: .gaveUp, seed: 0)
        report.bound = Bound(length: length, values: bound.values, cases: bound.cases)
        let failure = report.evaluate(formula, evaluator, isReplay: false)
        remaining = evaluator.remaining
        report.cases = evaluator.cases
        report.discards = evaluator.discards
        if let failure {
            report.notes.append(
                evaluator.mayHaveSimpler
                    ? "there may be a simpler one: the search was cut short" : "no simpler case within these limits fails")
            if replay(formula, failure.recording) != nil { report.recording = failure.recording }
            return report
        }
        if case .cutShort = report.outcome {
            report.outcome = .cutShort(length: length == 0 ? nil : length - 1)
            return report
        }
        if length == bound.length || !evaluator.lengthWasCut { return report }
        length += 1
    }
}

extension Report {
    /// Sets the outcome and the evidence. Returns the counterexample if there is one.
    fileprivate mutating func evaluate(_ formula: Formula, _ evaluator: Evaluator, isReplay: Bool) -> Failure? {
        let failure = judge(formula, evaluator, isReplay: isReplay)
        // After a counterexample, the shares would be those of a search that stopped early.
        if failure == nil { notes += evaluator.shares.map(\.text) }
        notes += evaluator.knownIssueCounts.filter { $0.skipped > 0 }.map {
            "skipped \($0.skipped) case\($0.skipped == 1 ? "" : "s") with known issue \($0.name)"
        }
        return failure
    }

    private mutating func judge(_ formula: Formula, _ evaluator: Evaluator, isReplay: Bool) -> Failure? {
        do {
            let finding = try evaluator.evaluate(formula)
            outcome = .settled(finding.verdict)
            evidence = finding.evidence()
            if finding.verdict == .refuted {
                return Failure(outcome: outcome, evidence: evidence, source: evaluator.refuter)
            }
            if finding.verdict.passes, !isReplay {
                if evaluator.hasUnexercisedPart { outcome = .vacuous }
                else if !evaluator.neverEnabled.isEmpty { outcome = .neverEnabled(evaluator.neverEnabled) }
                else {
                    let absences = evaluator.knownIssueCounts.compactMap(\.absence)
                    let missing = evaluator.shares.filter { !$0.isEnough }.map(\.text)
                    if !absences.isEmpty { outcome = .missingIssues(absences) }
                    else if !missing.isEmpty { outcome = .tooFew(missing) }
                }
            }
        } catch let thrown as Thrown {
            outcome = .threw(thrown.error)
            evidence = thrown.evidence
            return Failure(outcome: outcome, evidence: evidence, source: evaluator.refuter)
        } catch is Discard {
            // Only a replay, or a Discard outside every quantifier, gets here.
            outcome = isReplay ? .settled(.notRefuted) : .gaveUp
        } catch is CutShort {
            outcome = .cutShort(length: nil)
        } catch {
            outcome = .gaveUp
        }
        return nil
    }
}

private struct Failure {
    let outcome: Report.Outcome
    let evidence: [String]
    /// With the refuter's choices.
    let source: Source

    var recording: [UInt64] { source.recording }
    var headline: String { if case .threw(let error) = outcome { "threw \(error)" } else { "was refuted" } }
}

/// The failure that a recording leads to, if any.
private func replay(_ formula: Formula, _ recording: [UInt64]) -> Failure? {
    let evaluator = Evaluator(replaying: recording)
    do {
        let finding = try evaluator.evaluate(formula)
        guard finding.verdict == .refuted else { return nil }
        return Failure(outcome: .settled(.refuted), evidence: finding.evidence(), source: evaluator.refuter)
    } catch let thrown as Thrown {
        return Failure(outcome: .threw(thrown.error), evidence: thrown.evidence, source: evaluator.refuter)
    } catch {
        return nil
    }
}
