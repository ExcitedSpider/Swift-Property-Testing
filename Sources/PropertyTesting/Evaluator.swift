/// What evaluating a formula gave.
struct Finding {
    var verdict: Verdict
    /// True if it rests on a `==>` with a false left side.
    var isVacuous = false
    var evidence: () -> [String] = { [] }
}

/// An error from the code under test. It ends the check whatever the formula
/// around it, so that a negation cannot turn it into a pass.
struct Thrown: Error {
    let error: any Error
    let evidence: [String]
}

/// A quantifier discarded too many samples.
struct GaveUp: Error {}

/// Evaluates a formula as a game. The refuter wants the whole formula false, and
/// the prover wants it true. The refuter picks the values of a ∀, the prover those
/// of an ∃, and a negation swaps them.
///
/// Consecutive quantifiers of one player share a sample: ∀x ∀y tries pairs. When
/// the players alternate, a new search starts for each value of the outer one.
///
/// A sampled search by the prover can never refute anything. So a counterexample
/// is fixed by the refuter's choices alone, and only those are recorded. Replay
/// gives each refuter quantifier one sample, and skips the prover's searches.
///
/// The prover could win a false ∃x ∀y by luck: it tries many x, and one is enough
/// for which the refuter finds no y. So the refuter gets a second, longer search
/// against an x before that counts as a witness.
///
/// An exhaustive check plays the same game, but every search tries every case, and
/// no samples are shared.
final class Evaluator {
    enum Player { case refuter, prover }

    private var tally = Tally()
    private(set) var cases: Int { get { tally.cases } set { tally.cases = newValue } }
    private(set) var discards: Int { get { tally.discards } set { tally.discards = newValue } }
    /// The refuter's source. After a failure, its recording is the counterexample.
    private(set) var refuter: Source
    private var prover = Source(replaying: [])
    /// The player whose sample is being evaluated, if any.
    private var sampling: Player?

    /// The limits of an exhaustive check, with the length for the refuter apart.
    private var exhaustive: (bound: Bound, length: Int)?
    /// Cases that an exhaustive check may still try.
    private(set) var remaining = 0
    /// Whether longer sequences could give the refuter more cases.
    private(set) var lengthWasCut = false
    /// Whether an exhaustive check found a counterexample, but not surely the simplest.
    private(set) var mayHaveSimpler = false

    private let isReplaying: Bool
    /// False for the rule of a step, where nothing could record or shrink a sample.
    private var allowsSampling = true
    private let casesPerSearch: Int
    /// Whether the refuter's next searches are to be longer, to confirm a witness.
    private var isConfirming = false
    /// How much longer.
    private static let confirmation = 10
    private var seeds: SeededRNG
    /// The threads that share the cases of the next search, if any.
    private var team: Team?
    private var teamSearches = 0
    /// The values of the enclosing quantifiers, for reporting a thrown error.
    private var trail: [() -> String] = []

    init(seed: UInt64, cases: Int, team: Team? = nil) {
        self.team = team
        seeds = SeededRNG(seed: seed)
        casesPerSearch = cases
        isReplaying = false
        refuter = Source(replaying: [])
    }

    init(replaying recording: [UInt64]) {
        seeds = SeededRNG(seed: 0)
        casesPerSearch = 1
        isReplaying = true
        refuter = Source(replaying: recording)
    }

    /// Tries every case where the refuter's sequences have at most `length` elements.
    init(bound: Bound, length: Int, remaining: Int) {
        seeds = SeededRNG(seed: 0)
        casesPerSearch = 0
        isReplaying = false
        refuter = Source(replaying: [])
        exhaustive = (bound, length)
        self.remaining = remaining
    }

    /// Some `==>` never had a true left side, or some ∀ never had an element.
    var hasUnexercisedPart: Bool { tally.exercised.values.contains(false) }

    /// What was never met for operations that were drawn.
    var neverEnabled: [String] {
        let missing = tally.conditions.values.flatMap { $0.filter { !$0.value }.map(\.key) }
        func names(_ isIncluded: (Requirement.Kind) -> Bool) -> String? {
            let names = Set(missing.filter { isIncluded($0.kind) }.map(\.name)).sorted()
            return names.isEmpty ? nil : names.joined(separator: ", ")
        }
        return [
            names { $0 == .condition }.map { "the condition of \($0) never held" },
            names { $0 == .candidate }.map { "there was never a value to pick for \($0)" },
            names { if case .premise = $0 { true } else { false } }
                .map { "the left side of a ==> in the rule of \($0) never held" },
        ].compactMap { $0 }
    }

    /// The share of each class that `covering` names.
    var shares: [(text: String, isEnough: Bool)] {
        tally.coverage.values.sorted { $0.order < $1.order }.flatMap { $0.lines(isExhaustive: exhaustive != nil) }
    }

    var knownIssueCounts: [KnownIssueCount] { tally.knownIssues.values.sorted { $0.order < $1.order } }

    func evaluate(_ formula: Formula) throws -> Finding { try evaluate(formula, negated: false, place: 1) }

    private static func child(_ number: UInt64, of place: UInt64) -> UInt64 {
        (place ^ number) &* 0x9E37_79B9_7F4A_7C15 &+ (place >> 32)
    }

    private func evaluate(_ formula: Formula, negated: Bool, place: UInt64) throws -> Finding {
        func child(_ number: UInt64) -> UInt64 { Self.child(number, of: place) }

        switch formula {
        case .truth(let value, let evidence):
            return Finding(verdict: value ? .proved : .refuted, evidence: evidence)

        case .open(let verdict, let context):
            return Finding(verdict: verdict) { ["the run ended before this was settled"] + context().map { "  " + $0 } }

        case .conditions(let held, let inner):
            tally.conditions[place, default: [:]].merge(held) { $0 || $1 }
            return try evaluate(inner, negated: negated, place: child(1))

        case .covering(let inner, let group, let isMember):
            guard allowsSampling else { throw Thrown(error: CoverageInRule(), evidence: []) }
            let finding = try evaluate(inner, negated: negated, place: child(1))
            // A vacuous case does not test the claim.
            if !finding.isVacuous {
                let order = tally.coverage.count
                tally.coverage[place, default: Coverage(order: order)].note(group, isMember: isMember)
            }
            return finding

        case .known(let issue, let claim):
            return try evaluate(issue, claim, negated: negated, place: place)

        case .not(let inner):
            var finding = try evaluate(inner, negated: !negated, place: child(1))
            finding.verdict = !finding.verdict
            return finding

        case .and(let p, let q):
            let left = try evaluate(p, negated: negated, place: child(1))
            if left.verdict == .refuted { return left }
            let right = try evaluate(calling(q), negated: negated, place: child(2))
            if left.verdict != right.verdict { return left.verdict < right.verdict ? left : right }
            return both(left, right)

        case .or(let p, let q):
            let left = try evaluate(p, negated: negated, place: child(1))
            if left.verdict == .proved { return left }
            let right = try evaluate(calling(q), negated: negated, place: child(2))
            if left.verdict != right.verdict { return left.verdict > right.verdict ? left : right }
            return both(left, right)

        case .implies(let p, let q):
            let left = try evaluate(p, negated: !negated, place: child(1))
            tally.exercised[place, default: false] = tally.exercised[place, default: false] || left.verdict != .refuted
            if left.verdict == .refuted { return Finding(verdict: .proved, isVacuous: true, evidence: left.evidence) }
            let right = try evaluate(calling(q), negated: negated, place: child(2))
            return !left.verdict > right.verdict
                ? Finding(verdict: !left.verdict, isVacuous: left.isVacuous, evidence: left.evidence) : right

        case .sampled(let quantifier, let draw):
            guard allowsSampling else { throw SampledRule() }
            let player: Player = (quantifier == .forAll) != negated ? .refuter : .prover
            if let exhaustive {
                let length = player == .refuter ? exhaustive.length : exhaustive.bound.length
                let cases = Enumeration(length: length, values: exhaustive.bound.values)
                return try searchEvery(cases, quantifier, player, draw, negated: negated, place: place)
            }
            if isReplaying, player == .prover { return Finding(verdict: quantifier.unsettled) }
            if isReplaying || sampling == player {
                return try sample(quantifier, player, draw, negated: negated, place: child(1))
            }
            return try search(quantifier, player, draw, negated: negated, place: child(1))

        case .finite(let quantifier, let domain):
            let player: Player = (quantifier == .forAll) != negated ? .refuter : .prover
            // After a move of the other player, a nested quantifier searches afresh.
            let outer = sampling
            if player != sampling { sampling = nil }
            defer { sampling = outer }

            let symbol = domain.symbol ?? quantifier.symbol
            let isComplete = domain.isComplete
            /// A `Discard` restricts the domain to the other elements.
            var rejected = 0
            var result = Finding(verdict: quantifier.verdict([], coversDomain: isComplete)) {
                [symbol + (quantifier == .forAll ? " holds for all " : " holds for none of ")
                    + "\(domain.count - rejected)" + (rejected == 0 ? "" : " that were not rejected")
                    + (isComplete ? "" : ", but the run could go on")]
                    + domain.context().map { "  " + $0 }
            }
            var evaluated = false
            var allVacuous = true
            for instance in domain.instances {
                var finding: Finding
                let counted = tally.coverage
                do {
                    finding = try evaluate(instance, symbol, negated: negated, place: child(1))
                    if needsConfirmation(finding, quantifier, player), finding.verdict != result.verdict {
                        tally.coverage = counted
                        isConfirming = true
                        defer { isConfirming = false }
                        finding = try evaluate(instance, symbol, negated: negated, place: child(1))
                    }
                } catch is Discard {
                    tally.coverage = counted
                    rejected += 1
                    discards += 1
                    continue
                }
                evaluated = true
                allVacuous = allVacuous && finding.isVacuous
                if quantifier.verdict([result.verdict, finding.verdict], coversDomain: isComplete) != result.verdict {
                    result = finding
                    if quantifier.isSettled(by: finding.verdict) { break }
                }
            }
            if player == .refuter, domain.mustBeExercised { tally.exercised[place] = tally.exercised[place, default: false] || evaluated }
            result.isVacuous = evaluated && allVacuous
            return result
        }
    }

    private func evaluate(
        _ issue: KnownIssue, _ claim: () throws -> Formula, negated: Bool, place: UInt64
    ) throws -> Finding {
        guard !trail.isEmpty else { throw Thrown(error: KnownIssueOutsideQuantifier(name: issue.name), evidence: []) }
        if tally.knownIssues[place] == nil {
            tally.knownIssues[place] = KnownIssueCount(
                order: tally.knownIssues.count, name: issue.name, isIntermittent: issue.isIntermittent)
        }

        let result: Result<Finding, any Error>
        do {
            result = .success(try evaluate(calling(claim), negated: negated, place: Self.child(1, of: place)))
        } catch let thrown as Thrown {
            result = .failure(thrown)
        }
        if case .success(let finding) = result, finding.verdict != .refuted {
            if try !finding.isVacuous && catching(issue.condition) { tally.knownIssues[place]!.passed += 1 }
            return finding
        }
        guard try catching(issue.condition) else { return try result.get() }
        tally.knownIssues[place]!.skipped += 1
        throw Discard()
    }

    /// Whether a witness rests on a sampled search of the refuter that found nothing.
    private func needsConfirmation(_ finding: Finding, _ quantifier: Quantifier, _ player: Player) -> Bool {
        player == .prover && !isConfirming && !isReplaying && exhaustive == nil && !finding.isVacuous
            && quantifier.isEnough(finding.verdict) && !quantifier.isSettled(by: finding.verdict)
    }

    /// One sample, drawn from the player's current source.
    private func sample(
        _ quantifier: Quantifier, _ player: Player, _ draw: (inout Source) throws -> Instance,
        negated: Bool, place: UInt64
    ) throws -> Finding {
        let instance = try catching {
            try player == .refuter ? draw(&refuter) : draw(&prover)
        }
        var finding = try evaluate(instance, quantifier.symbol, negated: negated, place: place)
        finding.verdict = quantifier.verdict([finding.verdict], coversDomain: false)
        return finding
    }

    /// Samples until one settles the quantifier or there are enough.
    private func search(
        _ quantifier: Quantifier, _ player: Player, _ draw: (inout Source) throws -> Instance,
        negated: Bool, place: UInt64
    ) throws -> Finding {
        let outer = (refuter: refuter, prover: prover, sampling: sampling, isConfirming: isConfirming)
        let wanted = player == .refuter && isConfirming ? casesPerSearch * Self.confirmation : casesPerSearch
        isConfirming = false
        defer {
            var restored = outer.refuter
            // Also after a search that found nothing: replay draws a sample there
            // too, and the choices after it must stay aligned.
            if player == .refuter { restored.append(refuter) }
            (refuter, prover, sampling, isConfirming) = (restored, outer.prover, outer.sampling, outer.isConfirming)
        }
        let seed = seeds.next()
        let laterSeeds = seeds
        defer { seeds = laterSeeds }

        /// Gives a finding if it is enough to end the search.
        func attempt(_ index: Int) throws -> Finding? {
            let source = Source(rng: SeededRNG(seed: seed, caseIndex: index))
            if player == .refuter { refuter = source } else { (refuter, prover) = (outer.refuter, source) }
            sampling = player
            // The searches inside a case must not depend on the cases before it.
            seeds = SeededRNG(seed: ~seed, caseIndex: index)
            let counted = tally.coverage
            do {
                var finding = try sample(quantifier, player, draw, negated: negated, place: place)
                if needsConfirmation(finding, quantifier, player) {
                    // The same sample again.
                    (refuter, prover) = (outer.refuter, Source(replaying: prover.recording))
                    tally.coverage = counted
                    isConfirming = true
                    defer { isConfirming = false }
                    finding = try sample(quantifier, player, draw, negated: negated, place: place)
                }
                let isEnough = quantifier.isEnough(finding.verdict)
                // A vacuous case must not help a claim to pass, but it can refute
                // one: x with P false is a counterexample to ∀x. !(P ==> Q).
                if finding.isVacuous, !(isEnough && player == .refuter) { throw Discard() }
                return isEnough ? finding : nil
            } catch let discard as Discard {
                tally.coverage = counted
                throw discard
            }
        }
        func nothingFound(_ tried: Int) -> Finding {
            Finding(verdict: quantifier.unsettled) {
                ["\(quantifier.symbol) has no \(quantifier == .forAll ? "counterexample" : "witness") in \(tried) samples"]
            }
        }

        if let team {
            let before = tally
            self.team = nil
            defer { self.team = team }
            teamSearches += 1
            let search = try team.search(teamSearches - 1, place: place, wanted: wanted) { index in
                tally = Tally()
                let outcome: Team.Outcome
                do {
                    outcome = try attempt(index).map {
                        .decided(.found($0.verdict, isVacuous: $0.isVacuous, evidence: $0.evidence()))
                    } ?? .passed
                } catch is Discard {
                    outcome = .discarded
                } catch {
                    outcome = .decided(.threw(error))
                }
                return Team.Case(outcome: outcome, tally: tally, refuter: refuter)
            }
            tally = before
            tally.add(search.tally)
            refuter = search.refuter
            switch search.end! {
            case .exhausted: return nothingFound(search.tried)
            case .gaveUp: throw GaveUp()
            case .decided(.found(let verdict, let isVacuous, let evidence)):
                return Finding(verdict: verdict, isVacuous: isVacuous) { evidence }
            case .decided(.threw(let error)): throw error
            }
        }

        var index = 0
        var tried = 0
        while tried < wanted {
            defer { index += 1 }
            do {
                let finding = try attempt(index)
                tried += 1
                cases += 1
                if let finding { return finding }
            } catch is Discard {
                discards += 1
                if Self.isTooMany(discards: index + 1 - tried, wanted: wanted) { throw GaveUp() }
            } catch {
                cases += 1
                throw error
            }
        }
        return nothingFound(tried)
    }

    static func isTooMany(discards: Int, wanted: Int) -> Bool { discards > wanted * 10 }

    /// Tries every case. The refuter goes on after a counterexample, but only to
    /// simpler ones, so that the one it ends with is the simplest.
    private func searchEvery(
        _ enumeration: Enumeration, _ quantifier: Quantifier, _ player: Player,
        _ draw: (inout Source) throws -> Instance, negated: Bool, place: UInt64
    ) throws -> Finding {
        let outer = (refuter: refuter, prover: prover)
        var enumeration = enumeration
        var isIncomplete = false
        var tried = 0
        var onlyVacuous = false
        /// Over the cases so far, as if there were no others.
        var verdict = quantifier.verdict([], coversDomain: true)
        var decisive: Finding?
        /// The refuter's choices to replay if this search is not what fails.
        var simplest: Source?
        var counterexample: (source: Source, result: Result<Finding, any Error>)?
        defer {
            var restored = outer.refuter
            if player == .refuter, let source = counterexample?.source ?? simplest { restored.append(source) }
            (refuter, prover) = (restored, outer.prover)
        }

        func found(_ result: Result<Finding, any Error>) {
            if let best = counterexample, !isSimpler(refuter.recording, than: best.source.recording) { return }
            counterexample = (refuter, result)
            enumeration.shorterThan = refuter.recording.count
        }

        while true {
            if remaining == 0 {
                guard counterexample != nil else { throw CutShort() }
                mayHaveSimpler = true
                break
            }
            remaining -= 1
            let casesBefore = cases
            let counted = tally.coverage
            if player == .refuter { refuter = Source(enumeration) } else { (refuter, prover) = (outer.refuter, Source(enumeration)) }
            do {
                let instance = try catching { try player == .refuter ? draw(&refuter) : draw(&prover) }
                let finding = try evaluate(instance, quantifier.symbol, negated: negated, place: Self.child(1, of: place))
                if cases == casesBefore { cases += 1 }
                if player == .refuter, quantifier.isSettled(by: finding.verdict) {
                    found(.success(finding))
                } else if finding.isVacuous {
                    tally.coverage = counted
                    discards += 1
                    onlyVacuous = tried == 0
                    // It does not help the prover, who then cannot claim to have tried it.
                    if player == .prover { isIncomplete = true }
                } else {
                    tried += 1
                    onlyVacuous = false
                    if simplest == nil { simplest = refuter }
                    if player == .prover, quantifier.isEnough(finding.verdict) { return finding }
                }
                if !(finding.isVacuous && player == .prover) {
                    let combined = quantifier.verdict([verdict, finding.verdict], coversDomain: true)
                    if combined != verdict { (verdict, decisive) = (combined, finding) }
                }
            } catch is Discard {
                tally.coverage = counted
                discards += 1
            } catch is TooLong {
                tally.coverage = counted
            } catch let error as Thrown where player == .refuter {
                cases += 1
                found(.failure(error))
            } catch is CutShort where counterexample != nil {
                mayHaveSimpler = true
                break
            }
            let source = player == .refuter ? refuter : prover
            isIncomplete = isIncomplete || source.enumeration!.isIncomplete
            if player == .refuter { lengthWasCut = lengthWasCut || source.enumeration!.lengthWasCut }
            guard let next = source.enumeration!.next(after: source.recording) else { break }
            enumeration.path = next
        }
        if player == .refuter { tally.exercised[place] = tally.exercised[place, default: false] || tried > 0 || counterexample != nil }
        if let counterexample { return try counterexample.result.get() }

        let result = quantifier.verdict([verdict], coversDomain: !isIncomplete)
        if var decisive, result == verdict {
            decisive.isVacuous = onlyVacuous
            return decisive
        }
        return Finding(verdict: result, isVacuous: onlyVacuous) {
            ["\(quantifier.symbol) has no \(quantifier == .forAll ? "counterexample" : "witness") in \(tried) cases"
                + (isIncomplete ? ", but there are others" : "")]
        }
    }

    private func evaluate(
        _ instance: Instance, _ symbol: String, negated: Bool, place: UInt64
    ) throws -> Finding {
        trail.append { "\(symbol) \(instance.values())" }
        defer { trail.removeLast() }
        var finding = try evaluate(calling(instance.body), negated: negated, place: place)
        let inner = finding.evidence
        let verdict = finding.verdict
        finding.evidence = {
            let outcome = switch verdict {
            case .proved: "holds for"
            case .refuted: "fails for"
            case .notProved, .notRefuted: "not settled for"
            }
            return ["\(symbol) \(outcome) \(instance.values())"] + inner().map { "  " + $0 }
        }
        return finding
    }

    private func both(_ left: Finding, _ right: Finding) -> Finding {
        Finding(verdict: left.verdict, isVacuous: left.isVacuous && right.isVacuous) {
            left.evidence() + right.evidence()
        }
    }

    private func calling(_ formula: () throws -> Formula) throws -> Formula { try catching(formula) }

    /// Runs code of the user, and marks its errors as such.
    private func catching<R>(_ body: () throws -> R) throws -> R {
        do { return try body() } catch let error where error is Discard || error is TooLong { throw error } catch {
            throw Thrown(error: error, evidence: trail.enumerated().map { depth, line in
                String(repeating: "  ", count: depth) + line()
            })
        }
    }
}

/// The rule of a step contains a quantifier over a generator.
struct SampledRule: Error, CustomStringConvertible {
    var description: String { "SampledRule: a quantifier in `ensuring` needs a collection, not a generator" }
}

extension Evaluator {
    /// Evaluates the rule of a step on its own. Gives the evidence if it fails, and
    /// whether each `==>` in it was exercised, by place.
    static func judge(_ rule: Formula) throws -> (failure: [String]?, premises: [UInt64: Bool]) {
        let evaluator = Evaluator(replaying: [])
        evaluator.allowsSampling = false
        do {
            let finding = try evaluator.evaluate(rule)
            return (finding.verdict.passes ? nil : finding.evidence(), evaluator.tally.exercised)
        } catch let thrown as Thrown {
            throw thrown.error
        }
    }
}

extension Quantifier {
    func verdict(_ instances: [Verdict], coversDomain: Bool) -> Verdict {
        self == .forAll
            ? .forAll(instances, coversDomain: coversDomain) : .exists(instances, coversDomain: coversDomain)
    }

    /// The verdict of a search that found nothing.
    var unsettled: Verdict { verdict([], coversDomain: false) }

    /// No other instance can change the verdict.
    func isSettled(by verdict: Verdict) -> Bool { verdict == (self == .forAll ? .refuted : .proved) }

    /// A search may stop, since the quantifier fails (∀) or passes (∃) from here on.
    func isEnough(_ verdict: Verdict) -> Bool { verdict.passes == (self == .exists) }

    var symbol: String { self == .forAll ? "∀" : "∃" }
}
