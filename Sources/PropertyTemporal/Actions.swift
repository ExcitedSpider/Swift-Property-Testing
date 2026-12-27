import PropertyTesting

/// Something that can be done to a system `S`, with its arguments drawn.
struct Move<S> {
    let description: () -> String
    /// Whether the state allows it, or nil if it has no condition.
    let condition: (S) throws -> Bool?
    let run: (inout S) throws -> Void
}

/// An operation on one system. Build it with `operation`.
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

/// When `condition` is given, a step in a state where it does not hold is skipped:
/// the run goes on from the same state, and does not count it twice. An operation with
/// `weight: 5` is drawn five times as often as one without.
public func operation<S>(
    _ name: String, weight: Int = 1, when condition: ((S) throws -> Bool)? = nil, _ run: @escaping (inout S) throws -> Void
) -> Action<S> {
    Action(name: name, weight: weight) { _ in Move(description: { "\(name)()" }, condition: { try condition?($0) }, run: run) }
}
public func operation<S, K>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((S, K) throws -> Bool)? = nil,
    _ run: @escaping (inout S, K) throws -> Void
) -> Action<S> {
    Action(name: name, weight: weight) { source in
        let k = try k.run(&source)
        return Move(description: { "\(name)(\(describe(k)))" }, condition: { try condition?($0, k) }) { try run(&$0, k) }
    }
}
public func operation<S, K, V>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((S, K, V) throws -> Bool)? = nil,
    _ run: @escaping (inout S, K, V) throws -> Void
) -> Action<S> {
    Action(name: name, weight: weight) { source in
        let (k, v) = (try k.run(&source), try v.run(&source))
        return Move(description: { "\(name)(\(describe(k, v)))" }, condition: { try condition?($0, k, v) }) {
            try run(&$0, k, v)
        }
    }
}
