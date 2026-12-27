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
    let draw: (inout Source) throws -> Move<S>
    /// How often to repeat it at the end of each run. 0 for an ordinary action.
    var closingTimes = 0
}

/// When `condition` is given, a step in a state where it does not hold is skipped:
/// the run goes on from the same state, and does not count it twice.
public func operation<S>(
    _ name: String, when condition: ((S) throws -> Bool)? = nil, _ run: @escaping (inout S) throws -> Void
) -> Action<S> {
    Action(name: name) { _ in Move(description: { "\(name)()" }, condition: { try condition?($0) }, run: run) }
}
public func operation<S, K>(
    _ name: String, _ k: Gen<K>, when condition: ((S, K) throws -> Bool)? = nil,
    _ run: @escaping (inout S, K) throws -> Void
) -> Action<S> {
    Action(name: name) { source in
        let k = try k.run(&source)
        return Move(description: { "\(name)(\(describe(k)))" }, condition: { try condition?($0, k) }) { try run(&$0, k) }
    }
}
public func operation<S, K, V>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, when condition: ((S, K, V) throws -> Bool)? = nil,
    _ run: @escaping (inout S, K, V) throws -> Void
) -> Action<S> {
    Action(name: name) { source in
        let (k, v) = (try k.run(&source), try v.run(&source))
        return Move(description: { "\(name)(\(describe(k, v)))" }, condition: { try condition?($0, k, v) }) {
            try run(&$0, k, v)
        }
    }
}
