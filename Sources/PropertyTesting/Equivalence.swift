/// Something that changes two models in the same way. Build it with `operation` or
/// `combination`.
public struct Step<A, B> {
    struct Paired {
        /// Called only for a report, since describing every step would be slow.
        let description: () -> String
        /// Whether the second model allows the step, or nil if it has no condition.
        var condition: (B) throws -> Bool? = { _ in nil }
        /// Also gets the snapshots. It must not be given a copy of the current values:
        /// while one exists, copy-on-write never mutates in place.
        let run: (inout A, inout B, [(a: A, b: B)]) throws -> Difference?
    }

    var name = ""
    /// Whether it compares what the two models return.
    var comparesResults = false
    /// How often it is drawn, relative to the others.
    var weight = 1
    /// Also gets the number of snapshots that there will be when it is run.
    let draw: (inout Source, Int) throws -> Paired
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
        case drawn((inout Source) throws -> Step<A, B>.Paired)
    }

    let kind: Kind
}

struct Difference {
    let left: String
    let right: String

    init?<R: Equatable>(_ left: R, _ right: R) {
        if left == right { return nil }
        (self.left, self.right) = (describe(left), describe(right))
    }
}

extension Step {
    fileprivate static func act(
        _ name: String, weight: Int, comparesResults: Bool = false, _ draw: @escaping (inout Source) throws -> (
            arguments: () -> String, condition: (B) throws -> Bool?, run: (inout A, inout B) throws -> Difference?)
    ) -> Step {
        precondition(weight > 0, "the weight of an operation must be at least 1")
        return Step(name: name, comparesResults: comparesResults, weight: weight) { source, _ in
            let (arguments, condition, run) = try draw(&source)
            return Paired(description: { "\(name)(\(arguments()))" }, condition: condition) { a, b, _ in
                try run(&a, &b)
            }
        }
    }
}

// MARK: - Operations: change both models, and compare what they return

/// Does the same to both models. When `condition` is given, a step where it does not
/// hold for the second model, the trusted one, is skipped. A step with `weight: 5` is
/// drawn five times as often as one without.
public func operation<A, B>(
    _ name: String, weight: Int = 1, when condition: ((B) throws -> Bool)? = nil,
    _ a: @escaping (inout A) throws -> Void, and b: @escaping (inout B) throws -> Void
) -> Step<A, B> {
    .act(name, weight: weight) { _ in ({ "" }, { try condition?($0) }, { try a(&$0); try b(&$1); return nil }) }
}
public func operation<A, B, R: Equatable>(
    _ name: String, weight: Int = 1, when condition: ((B) throws -> Bool)? = nil,
    _ a: @escaping (inout A) throws -> R, and b: @escaping (inout B) throws -> R
) -> Step<A, B> {
    .act(name, weight: weight, comparesResults: true) { _ in ({ "" }, { try condition?($0) }, { Difference(try a(&$0), try b(&$1)) }) }
}
public func operation<A, B, K>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((B, K) throws -> Bool)? = nil,
    _ a: @escaping (inout A, K) throws -> Void, and b: @escaping (inout B, K) throws -> Void
) -> Step<A, B> {
    .act(name, weight: weight) { source in
        let k = try k.run(&source)
        return ({ describe(k) }, { try condition?($0, k) }, { try a(&$0, k); try b(&$1, k); return nil })
    }
}
public func operation<A, B, K, R: Equatable>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((B, K) throws -> Bool)? = nil,
    _ a: @escaping (inout A, K) throws -> R, and b: @escaping (inout B, K) throws -> R
) -> Step<A, B> {
    .act(name, weight: weight, comparesResults: true) { source in
        let k = try k.run(&source)
        return ({ describe(k) }, { try condition?($0, k) }, { Difference(try a(&$0, k), try b(&$1, k)) })
    }
}
public func operation<A, B, K, V>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((B, K, V) throws -> Bool)? = nil,
    _ a: @escaping (inout A, K, V) throws -> Void, and b: @escaping (inout B, K, V) throws -> Void
) -> Step<A, B> {
    .act(name, weight: weight) { source in
        let (k, v) = (try k.run(&source), try v.run(&source))
        return ({ describe(k, v) }, { try condition?($0, k, v) }, { try a(&$0, k, v); try b(&$1, k, v); return nil })
    }
}
public func operation<A, B, K, V, R: Equatable>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((B, K, V) throws -> Bool)? = nil,
    _ a: @escaping (inout A, K, V) throws -> R, and b: @escaping (inout B, K, V) throws -> R
) -> Step<A, B> {
    .act(name, weight: weight, comparesResults: true) { source in
        let (k, v) = (try k.run(&source), try v.run(&source))
        return ({ describe(k, v) }, { try condition?($0, k, v) }, { Difference(try a(&$0, k, v), try b(&$1, k, v)) })
    }
}

/// An operation on two values of each model, such as a merge. The second is any of the
/// snapshots, or a copy of the current value if there is none, so the two often share
/// storage. Since the current value can be swapped with any snapshot, two old versions
/// can meet too.
public func combination<A, B, R: Equatable>(
    _ name: String, weight: Int = 1,
    _ a: @escaping (inout A, A) throws -> R, and b: @escaping (inout B, B) throws -> R
) -> Step<A, B> {
    .combine(name, weight: weight, comparesResults: true) { Difference(try a(&$0, $2), try b(&$1, $3)) }
}
public func combination<A, B>(
    _ name: String, weight: Int = 1,
    _ a: @escaping (inout A, A) throws -> Void, and b: @escaping (inout B, B) throws -> Void
) -> Step<A, B> {
    .combine(name, weight: weight, comparesResults: false) { try a(&$0, $2); try b(&$1, $3); return nil }
}

extension Step {
    fileprivate static func combine(
        _ name: String, weight: Int, comparesResults: Bool, _ run: @escaping (inout A, inout B, A, B) throws -> Difference?
    ) -> Step {
        precondition(weight > 0, "the weight of an operation must be at least 1")
        return Step(name: name, comparesResults: comparesResults, weight: weight) { source, count in
            let index = try drawSnapshot(of: count, from: &source)
            return Paired(description: { "\(name)(\(index.map { "snapshot \($0 + 1)" } ?? "itself"))" }) { a, b, snapshots in
                let other = index.map { snapshots[$0] } ?? (a: a, b: b)
                return try run(&a, &b, other.a, other.b)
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

// MARK: - Observations: compare without changing anything

/// Compared after every step, on the current values and on every snapshot.
public func query<A, B, R: Equatable>(
    _ name: String, _ a: @escaping (A) throws -> R, and b: @escaping (B) throws -> R
) -> Observation<A, B> {
    Observation(kind: .always(name) { Difference(try a($0), try b($1)) })
}
/// With arguments, it is made at random points of the sequence, on the current values.
public func query<A, B, K, R: Equatable>(
    _ name: String, _ k: Gen<K>, _ a: @escaping (A, K) throws -> R, and b: @escaping (B, K) throws -> R
) -> Observation<A, B> {
    Observation(kind: .drawn { source in
        let k = try k.run(&source)
        return .init(description: { "\(name)(\(describe(k)))" }) { left, right, _ in
            Difference(try a(left, k), try b(right, k))
        }
    })
}

/// Compares two values of each model with each other, as `==` does. After every step,
/// it is given the current value with itself, and with every snapshot.
public func comparison<A, B, R: Equatable>(
    _ name: String, _ a: @escaping (A, A) throws -> R, and b: @escaping (B, B) throws -> R
) -> Observation<A, B> {
    Observation(kind: .pairwise(name) { Difference(try a($0, $1), try b($2, $3)) })
}

/// The function that maps the first model to the second. It must give the second
/// model's value after every step, which can expose a bad state before a query does.
public func abstraction<A, B: Equatable>(_ function: @escaping (A) throws -> B) -> Observation<A, B> {
    Observation(kind: .always("abstraction") { Difference(try function($0), $1) })
}

/// Must hold for the first model after every step. It can also throw, to say why not.
public func invariant<A, B>(_ name: String, _ holds: @escaping (A) throws -> Bool) -> Observation<A, B> {
    Observation(kind: .always(name) { a, _ in Difference(try holds(a), true) })
}
public func invariant<A, B>(_ name: String, _ check: @escaping (A) throws -> Void) -> Observation<A, B> {
    Observation(kind: .always(name) { a, _ in try check(a); return nil })
}

// MARK: - The same steps for both models, when they have one type or share a protocol

public func operation<P>(
    _ name: String, weight: Int = 1, when condition: ((P) throws -> Bool)? = nil,
    _ both: @escaping (inout P) throws -> Void
) -> Step<P, P> { operation(name, weight: weight, when: condition, both, and: both) }
public func operation<P, R: Equatable>(
    _ name: String, weight: Int = 1, when condition: ((P) throws -> Bool)? = nil,
    _ both: @escaping (inout P) throws -> R
) -> Step<P, P> { operation(name, weight: weight, when: condition, both, and: both) }
public func operation<P, K>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((P, K) throws -> Bool)? = nil,
    _ both: @escaping (inout P, K) throws -> Void
) -> Step<P, P> { operation(name, k, weight: weight, when: condition, both, and: both) }
public func operation<P, K, R: Equatable>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((P, K) throws -> Bool)? = nil,
    _ both: @escaping (inout P, K) throws -> R
) -> Step<P, P> { operation(name, k, weight: weight, when: condition, both, and: both) }
public func operation<P, K, V>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((P, K, V) throws -> Bool)? = nil,
    _ both: @escaping (inout P, K, V) throws -> Void
) -> Step<P, P> { operation(name, k, v, weight: weight, when: condition, both, and: both) }
public func operation<P, K, V, R: Equatable>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((P, K, V) throws -> Bool)? = nil,
    _ both: @escaping (inout P, K, V) throws -> R
) -> Step<P, P> { operation(name, k, v, weight: weight, when: condition, both, and: both) }
public func query<P, R: Equatable>(_ name: String, _ both: @escaping (P) throws -> R) -> Observation<P, P> {
    query(name, both, and: both)
}
public func query<P, K, R: Equatable>(
    _ name: String, _ k: Gen<K>, _ both: @escaping (P, K) throws -> R
) -> Observation<P, P> { query(name, k, both, and: both) }
public func comparison<P, R: Equatable>(
    _ name: String, _ both: @escaping (P, P) throws -> R
) -> Observation<P, P> { comparison(name, both, and: both) }

/// Like `equivalent`, for two models that conform to one protocol: pass it as
/// `(any Store).self`, and write each step once.
public func equivalent<P>(
    _ a: @escaping @autoclosure () -> P, _ b: @escaping @autoclosure () -> P, as _: P.Type, maxSteps: Int = 100,
    @Steps<Step<P, P>> afterAnySequenceOf steps: () -> [Step<P, P>],
    @Steps<Observation<P, P>> observing observations: () -> [Observation<P, P>]
) -> Property { equivalent(a(), b(), maxSteps: maxSteps, afterAnySequenceOf: steps, observing: observations) }

// MARK: - Equivalence

/// `equivalent` has no observations, and none of its steps returns anything.
struct NothingToCompare: Error, CustomStringConvertible {
    var description: String { "NothingToCompare: `equivalent` needs an observation, or a step that returns a result" }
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
        case .drawn(let draw): actions.append(Step { source, _ in try draw(&source) })
        case .always(let name, let compare): afterEveryStep.append((name, compare))
        case .pairwise(let name, let compare): withSnapshots.append((name, compare))
        }
    }
    precondition(maxSteps > 0)
    // By value, since the type may be an existential that holds a class.
    let hasSnapshots = !(type(of: a() as Any) is AnyObject.Type || type(of: b() as Any) is AnyObject.Type)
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
                    ["\(name) differs", "  left:  \(difference.left)", "  right: \(difference.right)"]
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
                    let condition = try paired.condition(right)
                    guard log.allows(position, operation: index, draws[index].name, condition: condition) else { continue }
                    if let difference = try paired.run(&left, &right, snapshots) {
                        return failure(names[position](), difference)
                    }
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
