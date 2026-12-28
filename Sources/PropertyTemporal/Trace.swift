// Recorded runs, and conditions on two consecutive states.

import PropertyTesting

/// One run that was recorded elsewhere. Build it with ``trace(_:isComplete:)``.
public struct Trace<S> {
    let states: [S]
    let isComplete: Bool

    /// The trace satisfies `p`, judged from its first state.
    public func satisfy(_ p: Temporal<S>) -> Property {
        // The right side of ∧ is evaluated by `check`, not here, so its errors end the check.
        Property(.and(.truth(true) { [] }) {
            guard !states.isEmpty else { throw EmptyTrace() }
            return try p.formula(Suffix(states: states[...], isComplete: isComplete))
        })
    }
}

/// A formula is judged in the first state, and a trace has none.
struct EmptyTrace: Error, CustomStringConvertible {
    var description: String { "EmptyTrace: there is no state to judge the formula in" }
}

/// A run that you recorded: its states, or its events, in order. An empty one fails the check.
///
/// - Parameters:
///   - states: They must have a value type, or a state could have changed after it was recorded.
///   - isComplete: Whether the run was over after the last state. If so, `◇p` is refuted
///     when p has not held by then. If not, it is inconclusive, which also fails a check
///     but is not shrunk.
public func trace<C: Sequence>(_ states: C, isComplete: Bool = false) -> Trace<C.Element> {
    precondition(!(C.Element.self is AnyObject.Type), "trace needs a value type, not a class")
    return Trace(states: Array(states), isComplete: isComplete)
}

/// `trace(states) ⊨ p`: the recorded run satisfies `p`.
public func ⊨ <S>(trace: Trace<S>, p: Temporal<S>) -> Property { trace.satisfy(p) }

// MARK: - Steps

/// A condition on a state and the one after it. Build it with ``step(_:)``.
///
/// The last state has none after it, so this is not a formula that holds in a state. Only
/// □ and ◇ take it, and they range over the steps instead of the states.
public struct Step<S> {
    let holds: (S, S) throws -> Bool
}

/// A condition on a state and the one after it, for □ or ◇:
/// `□(step { before, after in before <= after })`.
public func step<S>(_ holds: @escaping (_ before: S, _ after: S) throws -> Bool) -> Step<S> { Step(holds: holds) }

/// □(step p): from here on, p holds for every step. If no run has a step, the check is vacuous.
public func always<S>(_ p: Step<S>) -> Temporal<S> {
    Temporal { run in .finite(.forAll, steps(run, "□", p)) }
}
/// ◇(step p): from here on, p holds for some step.
public func eventually<S>(_ p: Step<S>) -> Temporal<S> {
    Temporal { run in
        var domain = steps(run, "◇", p)
        domain.context = { lastStates(of: run) }
        return .finite(.exists, domain)
    }
}
/// □(step p): p holds for every step from here on, like `always(p)`.
public prefix func □ <S>(_ p: Step<S>) -> Temporal<S> { always(p) }
/// ◇(step p): p holds for some step from here on, like `eventually(p)`.
public prefix func ◇ <S>(_ p: Step<S>) -> Temporal<S> { eventually(p) }

private func steps<S>(_ run: Suffix<S>, _ symbol: String, _ p: Step<S>) -> Domain {
    Domain(
        count: run.states.count - 1,
        instances: AnySequence(run.states.indices.dropLast().lazy.map { index in
            let (before, after) = (run.states[index], run.states[index + 1])
            return Instance(
                values: { "states \(index) and \(index + 1): \(describe(before)), then \(describe(after))" },
                body: { .truth(try p.holds(before, after)) { [] } })
        }),
        isComplete: run.isComplete, symbol: symbol)
}
