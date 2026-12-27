import PropertyTesting

/// Something that can be done to a system `S`, with its arguments drawn.
struct Move<S> {
    let description: () -> String
    /// Whether the state allows it.
    let permission: (S) throws -> Permission
    let run: (inout S) throws -> Void
}

/// An operation on one system. Build it with `operation` or `closing`.
///
/// - `when`: a condition on the state and the arguments. A step where it does not hold is
///   skipped: the run goes on from the same state, and does not count it twice.
/// - `weight`: how often the operation is drawn, relative to the others. The default is 1.
/// - `from`: gives values for the first argument, from the state just before the step. They
///   are sorted; if they cannot be, give an array in an order that is always the same. If
///   there are none, the step is skipped.
public struct Action<S> {
    let name: String
    /// How often it is drawn, relative to the others.
    let weight: Int
    let draw: (inout Source) throws -> Move<S>
    /// How often to repeat it at the end of each run. 0 for an ordinary action.
    let closingTimes: Int

    init(name: String, weight: Int = 1, closingTimes: Int = 0, draw: @escaping (inout Source) throws -> Move<S>) {
        precondition(weight > 0, "the weight of an operation must be at least 1")
        (self.name, self.weight, self.closingTimes, self.draw) = (name, weight, closingTimes, draw)
    }
}

extension Action {
    init<K>(
        _ name: String, _ argument: Argument<S, K>, weight: Int, when condition: ((S, K) throws -> Bool)?,
        _ run: @escaping (inout S, K) throws -> Void
    ) {
        self.init(name: name, weight: weight) { source in
            let k = try argument.draw(&source)
            return Move(
                description: { "\(name)(\(k.description))" }, permission: { try k.permission(in: $0, when: condition) }
            ) { try run(&$0, k.value!) }
        }
    }
}

/// An operation without arguments. See ``Action``.
public func operation<S>(
    _ name: String, weight: Int = 1, when condition: ((S) throws -> Bool)? = nil, _ run: @escaping (inout S) throws -> Void
) -> Action<S> {
    Action(name, .none(), weight: weight, when: condition.map { holds in { s, _ in try holds(s) } }) { s, _ in try run(&s) }
}
/// An operation, with a generated argument. See ``Action``.
public func operation<S, K>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((S, K) throws -> Bool)? = nil,
    _ run: @escaping (inout S, K) throws -> Void
) -> Action<S> { Action(name, .generated(k), weight: weight, when: condition, run) }
/// An operation, with two generated arguments. See ``Action``.
public func operation<S, K, V>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((S, K, V) throws -> Bool)? = nil,
    _ run: @escaping (inout S, K, V) throws -> Void
) -> Action<S> {
    Action(name, .generated(k, v), weight: weight, when: condition.map { holds in { try holds($0, $1.0, $1.1) } }) {
        try run(&$0, $1.0, $1.1)
    }
}
/// An operation, with an argument picked from the state. See ``Action``.
public func operation<S, C: Sequence>(
    _ name: String, from candidates: @escaping (S) throws -> C, weight: Int = 1,
    when condition: ((S, C.Element) throws -> Bool)? = nil, _ run: @escaping (inout S, C.Element) throws -> Void
) -> Action<S> { Action(name, .picked(candidates), weight: weight, when: condition, run) }
/// An operation, with an argument picked from the state and a generated one. See ``Action``.
public func operation<S, C: Sequence, V>(
    _ name: String, from candidates: @escaping (S) throws -> C, _ v: Gen<V>, weight: Int = 1,
    when condition: ((S, C.Element, V) throws -> Bool)? = nil, _ run: @escaping (inout S, C.Element, V) throws -> Void
) -> Action<S> {
    Action(name, .picked(candidates, v), weight: weight, when: condition.map { holds in { try holds($0, $1.0, $1.1) } }) {
        try run(&$0, $1.0, $1.1)
    }
}
