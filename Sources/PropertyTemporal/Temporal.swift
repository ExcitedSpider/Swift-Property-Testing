// Linear temporal logic over the states of a finite run.
//
// `atom`, □ (`always`), ◇ (`eventually`), ○ (`next`) and `until` build a formula
// about a run, and `⊨` (`satisfy`) turns it into a property of all runs.

import PropertyTesting

prefix operator □
prefix operator ◇
prefix operator ○
infix operator ⊨ : ImplicationPrecedence

/// A run, seen from one of its states on.
struct Suffix<S> {
    let states: ArraySlice<S>
    /// True if nothing happens after the last state. If not, what the rest of the
    /// run would settle stays open.
    let isComplete: Bool

    func from(_ index: Int) -> Suffix { Suffix(states: states[index...], isComplete: isComplete) }
}

/// A formula about a run of states `S`, as judged from one state of it.
public struct Temporal<S> {
    let formula: (Suffix<S>) throws -> Formula
}

/// An atomic proposition: a condition on the state where the formula is judged.
/// Name it, as in `let waiting = atom { (s: Server) in !s.waiting.isEmpty }`.
public func atom<S>(_ holds: @escaping (S) throws -> Bool) -> Temporal<S> {
    Temporal { run in
        let state = run.states.first!
        return .truth(try holds(state)) { [] }
    }
}

/// □p: from here on, p holds in every state. On an unfinished run it can be
/// refuted but not proved.
public func always<S>(_ p: Temporal<S>) -> Temporal<S> {
    Temporal { run in .finite(.forAll, states(run, "□", isComplete: run.isComplete, p)) }
}

/// ◇p: from here on, p holds in some state. On an unfinished run it can be proved
/// but not refuted.
public func eventually<S>(_ p: Temporal<S>) -> Temporal<S> {
    Temporal { run in
        var domain = states(run, "◇", isComplete: run.isComplete, p)
        domain.context = { lastStates(of: run) }
        return .finite(.exists, domain)
    }
}

/// ○p: there is a next state, and p holds there. False in the last state of a
/// complete run.
public func next<S>(_ p: Temporal<S>) -> Temporal<S> {
    Temporal { run in
        if run.states.count > 1 { return try p.formula(run.from(run.states.startIndex + 1)) }
        return run.isComplete ? .truth(false) { ["○ is judged in the last state"] } : .open(.notProved)
    }
}

extension Temporal {
    /// p until q: q holds in some state, and p in every one before it.
    public func until(_ q: Temporal<S>) -> Temporal<S> {
        Temporal { run in
            let instances = run.states.indices.lazy.map { index in
                Instance(values: { "state \(index)" }, body: {
                    let before = Suffix(states: run.states[..<index], isComplete: true)
                    var earlier = Domain(
                        count: before.states.count,
                        instances: AnySequence(before.states.indices.lazy.map { earlier in
                            Instance(values: { "state \(earlier)" }, body: { try self.formula(run.from(earlier)) })
                        }))
                    earlier.mustBeExercised = false
                    return .and(try q.formula(run.from(index))) { .finite(.forAll, earlier) }
                })
            }
            var domain = Domain(count: run.states.count, instances: AnySequence(instances), symbol: "until")
            domain.context = { lastStates(of: run) }
            let reached = Formula.finite(.exists, domain)
            if run.isComplete { return reached }
            // q may still come, but only if p has held so far.
            return .or(reached) {
                .and(.finite(.forAll, states(run, "until", isComplete: true, self))) {
                    .open(.notProved, context: { lastStates(of: run) })
                }
            }
        }
    }
}

private func states<S>(_ run: Suffix<S>, _ symbol: String, isComplete: Bool, _ p: Temporal<S>) -> Domain {
    Domain(
        count: run.states.count,
        instances: AnySequence(run.states.indices.lazy.map { index in
            Instance(values: { "state \(index): \(describe(run.states[index]))" }, body: { try p.formula(run.from(index)) })
        }),
        isComplete: isComplete, symbol: symbol)
}

/// The end of a run for a report, with equal neighbours on one line. It shows what kept
/// changing, or that nothing did.
private func lastStates<S>(of run: Suffix<S>) -> [String] {
    let shown = 4
    var groups: [(first: Int, last: Int, text: String)] = []
    for index in run.states.indices.reversed() {
        let text = describe(run.states[index])
        if let group = groups.last, group.text == text {
            groups[groups.count - 1].first = index
        } else if groups.count < shown {
            groups.append((index, index, text))
        } else {
            break
        }
    }
    return groups.reversed().map { first, last, text in
        (first == last ? "state \(first)" : "states \(first) to \(last)") + ": \(text)"
    }
}

// MARK: - Notation

/// □p: p holds from here on, like `always(p)`.
public prefix func □ <S>(_ p: Temporal<S>) -> Temporal<S> { always(p) }
/// □p: p holds from here on, like `always(p)`.
public prefix func □ <S>(_ p: @escaping (S) throws -> Bool) -> Temporal<S> { always(atom(p)) }
/// ◇p: p holds here or later, like `eventually(p)`.
public prefix func ◇ <S>(_ p: Temporal<S>) -> Temporal<S> { eventually(p) }
/// ◇p: p holds here or later, like `eventually(p)`.
public prefix func ◇ <S>(_ p: @escaping (S) throws -> Bool) -> Temporal<S> { eventually(atom(p)) }
/// ○p: there is a next state, and p holds there, like `next(p)`.
public prefix func ○ <S>(_ p: Temporal<S>) -> Temporal<S> { next(p) }
/// ○p: there is a next state, and p holds there, like `next(p)`.
public prefix func ○ <S>(_ p: @escaping (S) throws -> Bool) -> Temporal<S> { next(atom(p)) }

/// Not p.
public prefix func ¬ <S>(_ p: Temporal<S>) -> Temporal<S> { Temporal { .not(try p.formula($0)) } }
/// Not p, like `¬p`.
public prefix func ! <S>(_ p: Temporal<S>) -> Temporal<S> { ¬p }
/// p and q.
public func ∧ <S>(p: Temporal<S>, q: Temporal<S>) -> Temporal<S> {
    Temporal { run in .and(try p.formula(run)) { try q.formula(run) } }
}
/// p and q, like `p ∧ q`.
public func && <S>(p: Temporal<S>, q: Temporal<S>) -> Temporal<S> { p ∧ q }
/// p or q.
public func ∨ <S>(p: Temporal<S>, q: Temporal<S>) -> Temporal<S> {
    Temporal { run in .or(try p.formula(run)) { try q.formula(run) } }
}
/// p or q, like `p ∨ q`.
public func || <S>(p: Temporal<S>, q: Temporal<S>) -> Temporal<S> { p ∨ q }
/// p implies q.
public func ⇒ <S>(p: Temporal<S>, q: Temporal<S>) -> Temporal<S> {
    Temporal { run in .implies(try p.formula(run)) { try q.formula(run) } }
}
/// p implies q, like `p ⇒ q`.
public func ==> <S>(p: Temporal<S>, q: Temporal<S>) -> Temporal<S> { p ⇒ q }

// MARK: - Runs

/// All runs of a system: any sequence of its operations, from its initial state.
public struct Runs<S> {
    let draw: (inout Source) throws -> (log: StepLog, states: () throws -> [S])
    let isComplete: Bool

    /// Every run satisfies `p`, judged from the initial state.
    public func satisfy(_ p: Temporal<S>) -> Property {
        Property(.sampled(.forAll) { source in
            let run = try draw(&source)
            return Instance(values: { run.log.description }, body: {
                let states = try run.states()
                return run.log.conditions(try p.formula(Suffix(states: states[...], isComplete: isComplete)))
            })
        })
    }
}

/// `runs ⊨ p`: every run satisfies `p`.
public func ⊨ <S>(runs: Runs<S>, p: Temporal<S>) -> Property { runs.satisfy(p) }

/// An operation to repeat at the end of every run, such as serving what is left.
/// With one, a run counts as complete: `◇p` is refuted if p has not held by then.
/// It stops early in a state where `condition` does not hold.
public func closing<S>(
    _ name: String, times: Int, when condition: ((S) throws -> Bool)? = nil, _ run: @escaping (inout S) throws -> Void
) -> Action<S> {
    precondition(times > 0)
    return Action(name: name, closingTimes: times) { _ in
        Move(description: { "closing: \(name)() × \(times)" }, permission: { Permission(condition: try condition?($0)) }, run: run)
    }
}

/// The runs of a system. The state is copied after every step, so it must be a
/// value type, or one state would change with the next.
///
/// Without a `closing` step, a run is only the beginning of a longer one, and
/// `◇p` stays inconclusive when p has not held yet.
public func runs<S>(
    of initial: @escaping @autoclosure () -> S, maxSteps: Int = 100, @Steps<Action<S>> _ steps: () -> [Action<S>]
) -> Runs<S> {
    let all = steps()
    let actions = all.filter { $0.closingTimes == 0 }
    let endings = all.filter { $0.closingTimes > 0 }
    precondition(!(type(of: initial() as Any) is AnyObject.Type), "runs needs a value type, not a class")
    let weights = actions.map(\.weight)
    return Runs(draw: { source in
        guard !actions.isEmpty else { throw NothingToDo() }
        let moves = try drawSequence(upTo: maxSteps, from: &source) { source in
            let index = try source.choose(weights: weights)
            return (index: index, move: try actions[index].draw(&source))
        }
        let last = try endings.enumerated().map { (index: actions.count + $0, move: try $1.draw(&source)) }
        let log = StepLog((moves + last).map(\.move.description))
        return (log, {
            var state = initial()
            var states = [state]
            for (position, (index, move)) in (moves + last).enumerated() {
                let ending = position < moves.count ? nil : endings[position - moves.count]
                let name = ending?.name ?? actions[index].name
                for _ in 0..<(ending?.closingTimes ?? 1) {
                    guard log.allows(position, operation: index, name, try move.permission(state)) else { break }
                    try move.run(&state)
                    states.append(state)
                }
            }
            return states
        })
    }, isComplete: !endings.isEmpty)
}
