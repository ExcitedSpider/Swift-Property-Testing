// What the braces of `equivalent` contain, spelled out for each number of arguments.

// MARK: - Operations: change both models, and compare what they return

// `Step` explains `when`, `weight`, `from` and `ensuring`.

/// Does the same to both models. See ``Step``.
public func operation<A, B>(
    _ name: String, weight: Int = 1, when condition: ((B) throws -> Bool)? = nil,
    _ a: @escaping (inout A) throws -> Void, and b: @escaping (inout B) throws -> Void
) -> Step<A, B> {
    .act(name, .none(), weight: weight, when: condition.map { holds in { b, _ in try holds(b) } }) { left, right, _ in
        try a(&left)
        try b(&right)
        return Outcome()
    }
}
/// Does the same to both models. Compares the results. See ``Step``.
public func operation<A, B, R: Equatable>(
    _ name: String, weight: Int = 1, when condition: ((B) throws -> Bool)? = nil,
    _ a: @escaping (inout A) throws -> R, and b: @escaping (inout B) throws -> R
) -> Step<A, B> {
    .act(
        name, .none(), weight: weight, when: condition.map { holds in { b, _ in try holds(b) } }, comparesResults: true
    ) { left, right, _ in
        Outcome(Difference(try a(&left), try b(&right)))
    }
}
/// Does the same to both models. The result must satisfy `rule`. See ``Step``.
public func operation<A, B, R>(
    _ name: String, weight: Int = 1, when condition: ((B) throws -> Bool)? = nil,
    _ a: @escaping (inout A) throws -> R, and b: @escaping (inout B) throws -> Void,
    ensuring rule: @escaping (_ before: B, _ after: B, _ result: R) throws -> some Proposition
) -> Step<A, B> {
    .act(
        name, .none(), weight: weight, when: condition.map { holds in { b, _ in try holds(b) } }, comparesResults: true, hasRule: true
    ) { left, right, _ in
        let before = right
        let result = try a(&left)
        try b(&right)
        return try Outcome(
            rule: rule(before, right, result).asProperty, [("before", before), ("after", right), ("result", result)])
    }
}
/// Does the same to both models, with a generated argument. See ``Step``.
public func operation<A, B, K>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((B, K) throws -> Bool)? = nil,
    _ a: @escaping (inout A, K) throws -> Void, and b: @escaping (inout B, K) throws -> Void
) -> Step<A, B> {
    .act(name, .generated(k), weight: weight, when: condition) { left, right, k in
        try a(&left, k)
        try b(&right, k)
        return Outcome()
    }
}
/// Does the same to both models, with a generated argument. Compares the results. See ``Step``.
public func operation<A, B, K, R: Equatable>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((B, K) throws -> Bool)? = nil,
    _ a: @escaping (inout A, K) throws -> R, and b: @escaping (inout B, K) throws -> R
) -> Step<A, B> {
    .act(name, .generated(k), weight: weight, when: condition, comparesResults: true) { left, right, k in
        Outcome(Difference(try a(&left, k), try b(&right, k)))
    }
}
/// Does the same to both models, with a generated argument. The result must satisfy `rule`. See ``Step``.
public func operation<A, B, K, R>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((B, K) throws -> Bool)? = nil,
    _ a: @escaping (inout A, K) throws -> R, and b: @escaping (inout B, K) throws -> Void,
    ensuring rule: @escaping (_ before: B, _ after: B, _ result: R) throws -> some Proposition
) -> Step<A, B> {
    .act(
        name, .generated(k), weight: weight, when: condition, comparesResults: true, hasRule: true
    ) { left, right, k in
        let before = right
        let result = try a(&left, k)
        try b(&right, k)
        return try Outcome(
            rule: rule(before, right, result).asProperty, [("before", before), ("after", right), ("result", result)])
    }
}
/// Does the same to both models, with two generated arguments. See ``Step``.
public func operation<A, B, K, V>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((B, K, V) throws -> Bool)? = nil,
    _ a: @escaping (inout A, K, V) throws -> Void, and b: @escaping (inout B, K, V) throws -> Void
) -> Step<A, B> {
    .act(
        name, .generated(k, v), weight: weight, when: condition.map { holds in { try holds($0, $1.0, $1.1) } }
    ) { left, right, k in
        try a(&left, k.0, k.1)
        try b(&right, k.0, k.1)
        return Outcome()
    }
}
/// Does the same to both models, with two generated arguments. Compares the results. See ``Step``.
public func operation<A, B, K, V, R: Equatable>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((B, K, V) throws -> Bool)? = nil,
    _ a: @escaping (inout A, K, V) throws -> R, and b: @escaping (inout B, K, V) throws -> R
) -> Step<A, B> {
    .act(
        name, .generated(k, v), weight: weight, when: condition.map { holds in { try holds($0, $1.0, $1.1) } }, comparesResults: true
    ) { left, right, k in
        Outcome(Difference(try a(&left, k.0, k.1), try b(&right, k.0, k.1)))
    }
}
/// Does the same to both models, with two generated arguments. The result must satisfy `rule`. See ``Step``.
public func operation<A, B, K, V, R>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((B, K, V) throws -> Bool)? = nil,
    _ a: @escaping (inout A, K, V) throws -> R, and b: @escaping (inout B, K, V) throws -> Void,
    ensuring rule: @escaping (_ before: B, _ after: B, _ result: R) throws -> some Proposition
) -> Step<A, B> {
    .act(
        name, .generated(k, v), weight: weight, when: condition.map { holds in { try holds($0, $1.0, $1.1) } }, comparesResults: true, hasRule: true
    ) { left, right, k in
        let before = right
        let result = try a(&left, k.0, k.1)
        try b(&right, k.0, k.1)
        return try Outcome(
            rule: rule(before, right, result).asProperty, [("before", before), ("after", right), ("result", result)])
    }
}
/// Does the same to both models, with an argument picked from the state. See ``Step``.
public func operation<A, B, C: Sequence>(
    _ name: String, from candidates: @escaping (B) throws -> C,
    weight: Int = 1, when condition: ((B, C.Element) throws -> Bool)? = nil,
    _ a: @escaping (inout A, C.Element) throws -> Void, and b: @escaping (inout B, C.Element) throws -> Void
) -> Step<A, B> {
    .act(name, .picked(candidates), weight: weight, when: condition) { left, right, k in
        try a(&left, k)
        try b(&right, k)
        return Outcome()
    }
}
/// Does the same to both models, with an argument picked from the state. Compares the results. See ``Step``.
public func operation<A, B, C: Sequence, R: Equatable>(
    _ name: String, from candidates: @escaping (B) throws -> C,
    weight: Int = 1, when condition: ((B, C.Element) throws -> Bool)? = nil,
    _ a: @escaping (inout A, C.Element) throws -> R, and b: @escaping (inout B, C.Element) throws -> R
) -> Step<A, B> {
    .act(name, .picked(candidates), weight: weight, when: condition, comparesResults: true) { left, right, k in
        Outcome(Difference(try a(&left, k), try b(&right, k)))
    }
}
/// Does the same to both models, with an argument picked from the state. The result must satisfy `rule`. See ``Step``.
public func operation<A, B, C: Sequence, R>(
    _ name: String, from candidates: @escaping (B) throws -> C,
    weight: Int = 1, when condition: ((B, C.Element) throws -> Bool)? = nil,
    _ a: @escaping (inout A, C.Element) throws -> R, and b: @escaping (inout B, C.Element) throws -> Void,
    ensuring rule: @escaping (_ before: B, _ after: B, _ result: R) throws -> some Proposition
) -> Step<A, B> {
    .act(
        name, .picked(candidates), weight: weight, when: condition, comparesResults: true, hasRule: true
    ) { left, right, k in
        let before = right
        let result = try a(&left, k)
        try b(&right, k)
        return try Outcome(
            rule: rule(before, right, result).asProperty, [("before", before), ("after", right), ("result", result)])
    }
}
/// Does the same to both models, with an argument picked from the state and a generated one. See ``Step``.
public func operation<A, B, C: Sequence, V>(
    _ name: String, from candidates: @escaping (B) throws -> C, _ v: Gen<V>,
    weight: Int = 1, when condition: ((B, C.Element, V) throws -> Bool)? = nil,
    _ a: @escaping (inout A, C.Element, V) throws -> Void, and b: @escaping (inout B, C.Element, V) throws -> Void
) -> Step<A, B> {
    .act(
        name, .picked(candidates, v), weight: weight, when: condition.map { holds in { try holds($0, $1.0, $1.1) } }
    ) { left, right, k in
        try a(&left, k.0, k.1)
        try b(&right, k.0, k.1)
        return Outcome()
    }
}
/// Does the same to both models, with an argument picked from the state and a generated one. Compares the results.
/// See ``Step``.
public func operation<A, B, C: Sequence, V, R: Equatable>(
    _ name: String, from candidates: @escaping (B) throws -> C, _ v: Gen<V>,
    weight: Int = 1, when condition: ((B, C.Element, V) throws -> Bool)? = nil,
    _ a: @escaping (inout A, C.Element, V) throws -> R, and b: @escaping (inout B, C.Element, V) throws -> R
) -> Step<A, B> {
    .act(
        name, .picked(candidates, v), weight: weight, when: condition.map { holds in { try holds($0, $1.0, $1.1) } }, comparesResults: true
    ) { left, right, k in
        Outcome(Difference(try a(&left, k.0, k.1), try b(&right, k.0, k.1)))
    }
}
/// Does the same to both models, with an argument picked from the state and a generated one. The result must satisfy
/// `rule`. See ``Step``.
public func operation<A, B, C: Sequence, V, R>(
    _ name: String, from candidates: @escaping (B) throws -> C, _ v: Gen<V>,
    weight: Int = 1, when condition: ((B, C.Element, V) throws -> Bool)? = nil,
    _ a: @escaping (inout A, C.Element, V) throws -> R, and b: @escaping (inout B, C.Element, V) throws -> Void,
    ensuring rule: @escaping (_ before: B, _ after: B, _ result: R) throws -> some Proposition
) -> Step<A, B> {
    .act(
        name, .picked(candidates, v), weight: weight, when: condition.map { holds in { try holds($0, $1.0, $1.1) } }, comparesResults: true, hasRule: true
    ) { left, right, k in
        let before = right
        let result = try a(&left, k.0, k.1)
        try b(&right, k.0, k.1)
        return try Outcome(
            rule: rule(before, right, result).asProperty, [("before", before), ("after", right), ("result", result)])
    }
}

// MARK: - Combinations: operations on two values of each model

/// An operation on two values of each model, such as a merge. See ``Step``.
public func combination<A, B>(
    _ name: String, weight: Int = 1,
    _ a: @escaping (inout A, A) throws -> Void, and b: @escaping (inout B, B) throws -> Void
) -> Step<A, B> {
    .combine(name, .none(), weight: weight) { left, right, other, _ in
        try a(&left, other.a)
        try b(&right, other.b)
        return Outcome()
    }
}
/// An operation on two values of each model. Compares the results. See ``Step``.
public func combination<A, B, R: Equatable>(
    _ name: String, weight: Int = 1,
    _ a: @escaping (inout A, A) throws -> R, and b: @escaping (inout B, B) throws -> R
) -> Step<A, B> {
    .combine(name, .none(), weight: weight, comparesResults: true) { left, right, other, _ in
        Outcome(Difference(try a(&left, other.a), try b(&right, other.b)))
    }
}
/// An operation on two values of each model. The result must satisfy `rule`. See ``Step``.
public func combination<A, B, R>(
    _ name: String, weight: Int = 1,
    _ a: @escaping (inout A, A) throws -> R, and b: @escaping (inout B, B) throws -> Void,
    ensuring rule: @escaping (_ before: B, _ other: B, _ after: B, _ result: R) throws -> some Proposition
) -> Step<A, B> {
    .combine(name, .none(), weight: weight, comparesResults: true, hasRule: true) { left, right, other, _ in
        let before = right
        let result = try a(&left, other.a)
        try b(&right, other.b)
        return try Outcome(
            rule: rule(before, other.b, right, result).asProperty,
            [("before", before), ("other", other.b), ("after", right), ("result", result)])
    }
}
/// An operation on two values of each model, with a generated argument. See ``Step``.
public func combination<A, B, K>(
    _ name: String, _ k: Gen<K>, weight: Int = 1,
    _ a: @escaping (inout A, A, K) throws -> Void, and b: @escaping (inout B, B, K) throws -> Void
) -> Step<A, B> {
    .combine(name, .generated(k), weight: weight) { left, right, other, k in
        try a(&left, other.a, k)
        try b(&right, other.b, k)
        return Outcome()
    }
}
/// An operation on two values of each model, with a generated argument. Compares the results. See ``Step``.
public func combination<A, B, K, R: Equatable>(
    _ name: String, _ k: Gen<K>, weight: Int = 1,
    _ a: @escaping (inout A, A, K) throws -> R, and b: @escaping (inout B, B, K) throws -> R
) -> Step<A, B> {
    .combine(name, .generated(k), weight: weight, comparesResults: true) { left, right, other, k in
        Outcome(Difference(try a(&left, other.a, k), try b(&right, other.b, k)))
    }
}
/// An operation on two values of each model, with a generated argument. The result must satisfy `rule`. See ``Step``.
public func combination<A, B, K, R>(
    _ name: String, _ k: Gen<K>, weight: Int = 1,
    _ a: @escaping (inout A, A, K) throws -> R, and b: @escaping (inout B, B, K) throws -> Void,
    ensuring rule: @escaping (_ before: B, _ other: B, _ after: B, _ result: R) throws -> some Proposition
) -> Step<A, B> {
    .combine(name, .generated(k), weight: weight, comparesResults: true, hasRule: true) { left, right, other, k in
        let before = right
        let result = try a(&left, other.a, k)
        try b(&right, other.b, k)
        return try Outcome(
            rule: rule(before, other.b, right, result).asProperty,
            [("before", before), ("other", other.b), ("after", right), ("result", result)])
    }
}
/// An operation on two values of each model, with two generated arguments. See ``Step``.
public func combination<A, B, K, V>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1,
    _ a: @escaping (inout A, A, K, V) throws -> Void, and b: @escaping (inout B, B, K, V) throws -> Void
) -> Step<A, B> {
    .combine(name, .generated(k, v), weight: weight) { left, right, other, k in
        try a(&left, other.a, k.0, k.1)
        try b(&right, other.b, k.0, k.1)
        return Outcome()
    }
}
/// An operation on two values of each model, with two generated arguments. Compares the results. See ``Step``.
public func combination<A, B, K, V, R: Equatable>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1,
    _ a: @escaping (inout A, A, K, V) throws -> R, and b: @escaping (inout B, B, K, V) throws -> R
) -> Step<A, B> {
    .combine(name, .generated(k, v), weight: weight, comparesResults: true) { left, right, other, k in
        Outcome(Difference(try a(&left, other.a, k.0, k.1), try b(&right, other.b, k.0, k.1)))
    }
}
/// An operation on two values of each model, with two generated arguments. The result must satisfy `rule`. See
/// ``Step``.
public func combination<A, B, K, V, R>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1,
    _ a: @escaping (inout A, A, K, V) throws -> R, and b: @escaping (inout B, B, K, V) throws -> Void,
    ensuring rule: @escaping (_ before: B, _ other: B, _ after: B, _ result: R) throws -> some Proposition
) -> Step<A, B> {
    .combine(name, .generated(k, v), weight: weight, comparesResults: true, hasRule: true) { left, right, other, k in
        let before = right
        let result = try a(&left, other.a, k.0, k.1)
        try b(&right, other.b, k.0, k.1)
        return try Outcome(
            rule: rule(before, other.b, right, result).asProperty,
            [("before", before), ("other", other.b), ("after", right), ("result", result)])
    }
}

// MARK: - Observations: compare without changing anything

/// Compared after every step, on the current values and on every snapshot.
///
/// For results that are not `Equatable`, there is a variant with `by`, which says when two
/// of them count as equal. For a tuple, `by: ==` will do.
public func query<A, B, R: Equatable>(
    _ name: String, _ a: @escaping (A) throws -> R, and b: @escaping (B) throws -> R
) -> Observation<A, B> { query(name, by: ==, a, and: b) }
/// Compared after every step, on the current values and on every snapshot. `areEqual` says when two results count as
/// equal.
public func query<A, B, R>(
    _ name: String, by areEqual: @escaping (R, R) throws -> Bool,
    _ a: @escaping (A) throws -> R, and b: @escaping (B) throws -> R
) -> Observation<A, B> {
    Observation(kind: .always(name) { try Difference(a($0), b($1), by: areEqual) })
}
/// Compared at random points of the sequence, on the current values, with a generated argument.
public func query<A, B, K, R: Equatable>(
    _ name: String, _ k: Gen<K>, _ a: @escaping (A, K) throws -> R, and b: @escaping (B, K) throws -> R
) -> Observation<A, B> { query(name, k, by: ==, a, and: b) }
/// Compared at random points of the sequence, on the current values, with a generated argument. `areEqual` says when
/// two results count as equal.
public func query<A, B, K, R>(
    _ name: String, _ k: Gen<K>, by areEqual: @escaping (R, R) throws -> Bool,
    _ a: @escaping (A, K) throws -> R, and b: @escaping (B, K) throws -> R
) -> Observation<A, B> {
    Observation(kind: .drawn(.act(name, .generated(k)) { try Outcome(Difference(a($0, $2), b($1, $2), by: areEqual)) }))
}
/// Compared at random points of the sequence, on the current values, with an argument picked from the state.
public func query<A, B, C: Sequence, R: Equatable>(
    _ name: String, from candidates: @escaping (B) throws -> C,
    _ a: @escaping (A, C.Element) throws -> R, and b: @escaping (B, C.Element) throws -> R
) -> Observation<A, B> { query(name, from: candidates, by: ==, a, and: b) }
/// Compared at random points of the sequence, on the current values, with an argument picked from the state.
/// `areEqual` says when two results count as equal.
public func query<A, B, C: Sequence, R>(
    _ name: String, from candidates: @escaping (B) throws -> C, by areEqual: @escaping (R, R) throws -> Bool,
    _ a: @escaping (A, C.Element) throws -> R, and b: @escaping (B, C.Element) throws -> R
) -> Observation<A, B> {
    Observation(kind: .drawn(.act(name, .picked(candidates)) { try Outcome(Difference(a($0, $2), b($1, $2), by: areEqual)) }))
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
/// Must hold for the first model after every step: `check` throws if it does not.
public func invariant<A, B>(_ name: String, _ check: @escaping (A) throws -> Void) -> Observation<A, B> {
    Observation(kind: .always(name) { a, _ in try check(a); return nil })
}

// MARK: - The same steps for both models, when they have one type or share a protocol

/// Runs one closure on both models. See ``Step``.
public func operation<P>(
    _ name: String, weight: Int = 1, when condition: ((P) throws -> Bool)? = nil,
    _ both: @escaping (inout P) throws -> Void
) -> Step<P, P> { operation(name, weight: weight, when: condition, both, and: both) }
/// Runs one closure on both models. Compares the results. See ``Step``.
public func operation<P, R: Equatable>(
    _ name: String, weight: Int = 1, when condition: ((P) throws -> Bool)? = nil,
    _ both: @escaping (inout P) throws -> R
) -> Step<P, P> { operation(name, weight: weight, when: condition, both, and: both) }
/// Runs one closure on both models, with a generated argument. See ``Step``.
public func operation<P, K>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((P, K) throws -> Bool)? = nil,
    _ both: @escaping (inout P, K) throws -> Void
) -> Step<P, P> { operation(name, k, weight: weight, when: condition, both, and: both) }
/// Runs one closure on both models, with a generated argument. Compares the results. See ``Step``.
public func operation<P, K, R: Equatable>(
    _ name: String, _ k: Gen<K>, weight: Int = 1, when condition: ((P, K) throws -> Bool)? = nil,
    _ both: @escaping (inout P, K) throws -> R
) -> Step<P, P> { operation(name, k, weight: weight, when: condition, both, and: both) }
/// Runs one closure on both models, with two generated arguments. See ``Step``.
public func operation<P, K, V>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((P, K, V) throws -> Bool)? = nil,
    _ both: @escaping (inout P, K, V) throws -> Void
) -> Step<P, P> { operation(name, k, v, weight: weight, when: condition, both, and: both) }
/// Runs one closure on both models, with two generated arguments. Compares the results. See ``Step``.
public func operation<P, K, V, R: Equatable>(
    _ name: String, _ k: Gen<K>, _ v: Gen<V>, weight: Int = 1, when condition: ((P, K, V) throws -> Bool)? = nil,
    _ both: @escaping (inout P, K, V) throws -> R
) -> Step<P, P> { operation(name, k, v, weight: weight, when: condition, both, and: both) }
/// Runs one closure on both models, with an argument picked from the state. See ``Step``.
public func operation<P, C: Sequence>(
    _ name: String, from candidates: @escaping (P) throws -> C, weight: Int = 1,
    when condition: ((P, C.Element) throws -> Bool)? = nil,
    _ both: @escaping (inout P, C.Element) throws -> Void
) -> Step<P, P> { operation(name, from: candidates, weight: weight, when: condition, both, and: both) }
/// Runs one closure on both models, with an argument picked from the state. Compares the results. See ``Step``.
public func operation<P, C: Sequence, R: Equatable>(
    _ name: String, from candidates: @escaping (P) throws -> C, weight: Int = 1,
    when condition: ((P, C.Element) throws -> Bool)? = nil,
    _ both: @escaping (inout P, C.Element) throws -> R
) -> Step<P, P> { operation(name, from: candidates, weight: weight, when: condition, both, and: both) }
/// Runs one closure on both models, with an argument picked from the state and a generated one. See ``Step``.
public func operation<P, C: Sequence, V>(
    _ name: String, from candidates: @escaping (P) throws -> C, _ v: Gen<V>, weight: Int = 1,
    when condition: ((P, C.Element, V) throws -> Bool)? = nil,
    _ both: @escaping (inout P, C.Element, V) throws -> Void
) -> Step<P, P> { operation(name, from: candidates, v, weight: weight, when: condition, both, and: both) }
/// Runs one closure on both models, with an argument picked from the state and a generated one. Compares the results.
/// See ``Step``.
public func operation<P, C: Sequence, V, R: Equatable>(
    _ name: String, from candidates: @escaping (P) throws -> C, _ v: Gen<V>, weight: Int = 1,
    when condition: ((P, C.Element, V) throws -> Bool)? = nil,
    _ both: @escaping (inout P, C.Element, V) throws -> R
) -> Step<P, P> { operation(name, from: candidates, v, weight: weight, when: condition, both, and: both) }
/// Compared after every step, on the current values and on every snapshot. Runs one closure on both models.
public func query<P, R: Equatable>(_ name: String, _ both: @escaping (P) throws -> R) -> Observation<P, P> {
    query(name, both, and: both)
}
/// Compared at random points of the sequence, on the current values, with a generated argument. Runs one closure on
/// both models.
public func query<P, K, R: Equatable>(
    _ name: String, _ k: Gen<K>, _ both: @escaping (P, K) throws -> R
) -> Observation<P, P> { query(name, k, both, and: both) }
/// Compared at random points of the sequence, on the current values, with an argument picked from the state. Runs one
/// closure on both models.
public func query<P, C: Sequence, R: Equatable>(
    _ name: String, from candidates: @escaping (P) throws -> C, _ both: @escaping (P, C.Element) throws -> R
) -> Observation<P, P> { query(name, from: candidates, both, and: both) }
/// Compares two values of each model with each other, as `==` does. Runs one closure on both models.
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
