/// Something that changes two models in the same way. Build it with `operation` or
/// `combination`.
///
/// Every `operation` takes some of these:
///
/// - `when`: a condition on the state of the second model, the trusted one, and on the
///   arguments. A step where it does not hold is skipped.
/// - `weight`: how often the step is drawn, relative to the others. The default is 1.
/// - `from`: gives values for the first argument, from the state of the trusted model just
///   before the step, such as the keys that are there. They are sorted; if they cannot be,
///   give an array in an order that is always the same. If there are none, the step is skipped.
/// - `ensuring`: a rule that the result of the first model must satisfy. The result is then
///   not compared with anything. The rule gets the states of the trusted model before and
///   after the step, and the result.
///
/// A `combination` is an operation on two values of each model, such as a merge. The second
/// is any of the snapshots, or a copy of the current value if there is none, so the two often
/// share storage. Since the current value can be swapped with any snapshot, two old versions
/// can meet too. Generated arguments come after the second value. It takes `weight` and
/// `ensuring`, whose rule also gets the trusted model of the second value.
public struct Step<A, B> {
    struct Paired {
        /// Called only for a report, since describing every step would be slow.
        let description: () -> String
        /// Whether the second model allows the step.
        var permission: (B) throws -> Permission = { _ in Permission() }
        /// Also gets the snapshots. It must not be given a copy of the current values:
        /// while one exists, copy-on-write never mutates in place.
        let run: (inout A, inout B, [(a: A, b: B)]) throws -> Outcome
    }

    var name = ""
    /// Whether it compares what the two models return, or has a rule for it.
    var comparesResults = false
    /// Whether it has a rule, which needs the state before the step.
    var hasRule = false
    /// How often it is drawn, relative to the others.
    var weight = 1
    /// Also gets the number of snapshots that there will be when it is run.
    let draw: (inout Source, Int) throws -> Paired
}

/// What running a step showed.
struct Outcome {
    var difference: Difference?
    /// Whether the left side of each `==>` in the rule held, by place.
    var premises: [UInt64: Bool] = [:]

    init(_ difference: Difference? = nil) { self.difference = difference }

    /// Judges the rule of a step. `values` are shown if it is broken.
    init(rule: Property, _ values: @autoclosure () -> [(name: String, value: Any)]) throws {
        let (failure, premises) = try Evaluator.judge(rule.formula)
        self.premises = premises
        difference = failure.map { evidence in
            Difference(verb: "breaks its rule", lines: values().map { "\($0.name): \(describe($0.value))" } + evidence)
        }
    }
}

/// A way to look at two models that must not tell them apart. Build it with `query`,
/// `comparison`, `invariant` or `abstraction`. It cannot change the models.
public struct Observation<A, B> {
    enum Kind {
        /// Made after every step, on the current values and on every snapshot.
        case always(String, (A, B) throws -> Difference?)
        /// Made after every step, on the current values with each snapshot.
        case pairwise(String, (A, A, B, B) throws -> Difference?)
        /// Needs arguments, so it is made at random points of the sequence.
        case drawn(Step<A, B>)
    }

    let kind: Kind
}

struct Difference {
    var verb = "differs"
    let lines: [String]

    init(verb: String, lines: [String]) { (self.verb, self.lines) = (verb, lines) }
    init?<R: Equatable>(_ left: R, _ right: R) {
        self.init(left, right, by: ==)
    }
    init?<R>(_ left: R, _ right: R, by areEqual: (R, R) throws -> Bool) rethrows {
        if try areEqual(left, right) { return nil }
        lines = ["left:  \(describe(left))", "right: \(describe(right))"]
    }
}

extension Step {
    /// A step on the current values.
    static func act<K>(
        _ name: String, _ argument: Argument<B, K>, weight: Int = 1, when condition: ((B, K) throws -> Bool)? = nil,
        comparesResults: Bool = false, hasRule: Bool = false, _ run: @escaping (inout A, inout B, K) throws -> Outcome
    ) -> Step {
        precondition(weight > 0, "the weight of an operation must be at least 1")
        return Step(name: name, comparesResults: comparesResults, hasRule: hasRule, weight: weight) { source, _ in
            let k = try argument.draw(&source)
            return Paired(
                description: { "\(name)(\(k.description))" }, permission: { try k.permission(in: $0, when: condition) }
            ) { a, b, _ in try run(&a, &b, k.value!) }
        }
    }

    /// A step on the current values and a snapshot, or a copy of the current ones.
    static func combine<K>(
        _ name: String, _ argument: Argument<B, K>, weight: Int, comparesResults: Bool = false, hasRule: Bool = false,
        _ run: @escaping (inout A, inout B, (a: A, b: B), K) throws -> Outcome
    ) -> Step {
        precondition(weight > 0, "the weight of an operation must be at least 1")
        return Step(name: name, comparesResults: comparesResults, hasRule: hasRule, weight: weight) { source, count in
            let index = try drawSnapshot(of: count, from: &source)
            let k = try argument.draw(&source)
            let other = index.map { "snapshot \($0 + 1)" } ?? "itself"
            return Paired(description: { "\(name)(\(other)\(K.self == Void.self ? "" : ", " + k.description))" }) { a, b, snapshots in
                try run(&a, &b, index.map { snapshots[$0] } ?? (a: a, b: b), k.value!)
            }
        }
    }
}

/// The index of a snapshot, or nil if there is none. The latest is the simplest, and the
/// most likely, since it has the most in common with the current value.
private func drawSnapshot(of count: Int, from source: inout Source) throws -> Int? {
    // Also when there is nothing to choose, so that shrinking can remove a snapshot
    // without changing what the later choices mean.
    let age = Int(try source.chooseMostlyZero(upTo: UInt64(max(count, 1) - 1)))
    return count == 0 ? nil : count - 1 - age
}

// MARK: - Equivalence

/// `equivalent` has no observations, and none of its steps returns anything.
struct NothingToCompare: Error, CustomStringConvertible {
    var description: String { "NothingToCompare: `equivalent` needs an observation, or a step that returns a result" }
}

/// `ensuring` compares the state before a step with the one after it, which are the same
/// object if the second model is a class.
struct RuleNeedsValues: Error, CustomStringConvertible {
    var description: String { "RuleNeedsValues: with `ensuring`, the second model must be a value type, not a class" }
}

private enum Command<A, B> {
    case act(Int, Step<A, B>.Paired), snapshot
    /// Exchanges the current values with the snapshot at an index, if there is one.
    case swap(Int?)
}

/// The two models cannot be told apart: after any sequence of the steps, every
/// observation agrees, and so does everything that the steps returned.
///
/// Snapshots of both are taken, exchanged with the current values, and compared
/// again after later steps, so a copy that is not independent is a failure. They
/// are left out when either model is a class, whose copies are never independent.
public func equivalent<A, B>(
    _ a: @escaping @autoclosure () -> A, _ b: @escaping @autoclosure () -> B, maxSteps: Int = 100,
    @Steps<Step<A, B>> afterAnySequenceOf steps: () -> [Step<A, B>],
    @Steps<Observation<A, B>> observing observations: () -> [Observation<A, B>]
) -> Property {
    let steps = steps()
    // What a sequence is made of: the steps, and the observations with arguments.
    let observations = observations()
    // Errors, since a negation could turn a verdict into a pass.
    if steps.isEmpty { return Property(.and(.truth(true) { [] }) { throw NothingToDo() }) }
    if observations.isEmpty, !steps.contains(where: \.comparesResults) {
        return Property(.and(.truth(true) { [] }) { throw NothingToCompare() })
    }
    var actions = steps
    var afterEveryStep: [(name: String, compare: (A, B) throws -> Difference?)] = []
    var withSnapshots: [(name: String, compare: (A, A, B, B) throws -> Difference?)] = []
    for observation in observations {
        switch observation.kind {
        case .drawn(let step): actions.append(step)
        case .always(let name, let compare): afterEveryStep.append((name, compare))
        case .pairwise(let name, let compare): withSnapshots.append((name, compare))
        }
    }
    precondition(maxSteps > 0)
    // By value, since the type may be an existential that holds a class.
    let modelIsClass = type(of: b() as Any) is AnyObject.Type
    if modelIsClass, steps.contains(where: \.hasRule) {
        return Property(.and(.truth(true) { [] }) { throw RuleNeedsValues() })
    }
    let hasSnapshots = !(type(of: a() as Any) is AnyObject.Type || modelIsClass)
    // Fixed copies, since the closures below outlive this call.
    let (draws, observed, compared) = (actions, afterEveryStep, withSnapshots)
    let weights = draws.map(\.weight) + (hasSnapshots ? [1, 1] : [])

    return Property(.sampled(.forAll) { source in
        var snapshotCount = 0
        let commands: [Command<A, B>] = try drawSequence(upTo: maxSteps, from: &source) { source in
            let choice = try source.choose(weights: weights)
            if choice < draws.count { return .act(choice, try draws[choice].draw(&source, snapshotCount)) }
            if choice > draws.count { return .swap(try drawSnapshot(of: snapshotCount, from: &source)) }
            snapshotCount += 1
            return .snapshot
        }
        let names: [() -> String] = commands.map { command in
            switch command {
            case .act(_, let paired): paired.description
            case .snapshot: { "snapshot" }
            case .swap(let index): { index.map { "swap(snapshot \($0 + 1))" } ?? "swap" }
            }
        }
        let log = StepLog(names)
        return Instance(values: { log.description }, body: {
            var (left, right) = (a(), b())
            var snapshots: [(a: A, b: B)] = []

            func failure(_ name: String, _ difference: Difference) -> Formula {
                log.conditions(.truth(false) {
                    ["\(name) \(difference.verb)"] + difference.lines.map { "  " + $0 }
                })
            }
            /// The first observation that differs.
            func observe() throws -> Formula? {
                for (name, compare) in observed {
                    if let difference = try compare(left, right) { return failure(name, difference) }
                    for (index, old) in snapshots.enumerated() {
                        if let difference = try compare(old.a, old.b) {
                            return failure("\(name) of snapshot \(index + 1)", difference)
                        }
                    }
                }
                for (name, compare) in compared {
                    if let difference = try compare(left, left, right, right) {
                        return failure("\(name) with itself", difference)
                    }
                    for (index, old) in snapshots.enumerated() {
                        if let difference = try compare(left, old.a, right, old.b) {
                            return failure("\(name) with snapshot \(index + 1)", difference)
                        }
                    }
                }
                return nil
            }

            if let failure = try observe() { return failure }
            for (position, command) in commands.enumerated() {
                switch command {
                case .act(let index, let paired):
                    let name = draws[index].name
                    guard log.allows(position, operation: index, name, try paired.permission(right)) else { continue }
                    let outcome = try paired.run(&left, &right, snapshots)
                    log.notePremises(outcome.premises, operation: index, name)
                    if let difference = outcome.difference { return failure(names[position](), difference) }
                case .snapshot:
                    snapshots.append((left, right))
                case .swap(let index):
                    guard let index else { continue }
                    let old = snapshots[index]
                    snapshots[index] = (left, right)
                    (left, right) = old
                }
                if let failure = try observe() { return failure }
            }
            return log.conditions(.truth(true) { [] })
        })
    })
}
