/// Something with a truth value: a `Bool` or a `Property`.
public protocol Proposition {
    /// This claim as a formula.
    var asProperty: Property { get }
}

extension Bool: Proposition {
    public var asProperty: Property { Property(.truth(self, { [] })) }
}

/// A formula. It is evaluated by `check`, not when it is built.
public struct Property: Proposition {
    package let formula: Formula
    package init(_ formula: Formula) { self.formula = formula }
    public var asProperty: Property { self }
}

package indirect enum Formula {
    /// `evidence` explains the value in a report.
    case truth(Bool, _ evidence: () -> [String])
    case not(Formula)
    case and(Formula, () throws -> Formula)
    case or(Formula, () throws -> Formula)
    case implies(Formula, () throws -> Formula)
    case sampled(Quantifier, (inout Source) throws -> Instance)
    case finite(Quantifier, Domain)
    /// Not known either way: what lies after the end of an unfinished run.
    case open(Verdict, context: () -> [String] = { [] })
    /// Has the truth value of the formula, and says which requirements of its steps
    /// were ever met.
    case conditions([Requirement: Bool], Formula)
}

/// Something that must be true at least once in a check, or an operation was never
/// really tested.
package struct Requirement: Hashable {
    enum Kind: Hashable {
        /// `when` held.
        case condition
        /// `from` gave a value.
        case candidate
        /// The left side of a ⇒ in the rule held. There can be several, told apart by
        /// their place in the formula.
        case premise(UInt64)
    }
    /// The operation's place among those of `equivalent` or `runs`, since names need
    /// not be unique.
    let index: Int
    let name: String
    let kind: Kind
}

package enum Quantifier { case forAll, exists }

/// The elements a finite quantifier tries, with the quantifier's body for each.
package struct Domain {
    package let count: Int
    package let instances: AnySequence<Instance>
    /// False if there may be more elements than these, as in an unfinished run.
    package var isComplete = true
    /// Whether the check is vacuous if a ∀ over this never has an element.
    package var mustBeExercised = true
    /// How reports write the quantifier, if not as ∀ or ∃.
    package var symbol: String?
    /// Lines for a report when no element settled the quantifier, such as the end of the run.
    package var context: () -> [String] = { [] }

    package init(count: Int, instances: AnySequence<Instance>, isComplete: Bool = true, symbol: String? = nil) {
        self.count = count
        self.instances = instances
        self.isComplete = isComplete
        self.symbol = symbol
    }
}

/// A quantifier's body with values for its variables.
package struct Instance {
    /// Called only for a report, since describing every case would be slow.
    package let values: () -> String
    package let body: () throws -> Formula

    package init(values: @escaping () -> String, body: @escaping () throws -> Formula) {
        self.values = values
        self.body = body
    }
}

package func describe(_ values: Any...) -> String {
    // Quote strings, or an empty one would be invisible.
    values.map { ($0 as? String)?.debugDescription ?? describeUnordered($0) ?? String(describing: $0) }
        .joined(separator: ", ")
}

/// A set or dictionary in a fixed order, since its own differs between processes.
private func describeUnordered(_ value: Any) -> String? {
    let mirror = Mirror(reflecting: value)
    guard mirror.displayStyle == .set || mirror.displayStyle == .dictionary else { return nil }
    if let empty = value as? any Collection, empty.isEmpty { return String(describing: value) }
    let elements = mirror.children.map { child -> (key: Any, text: String) in
        // The elements of a dictionary are pairs.
        let parts = mirror.displayStyle == .set ? [child.value] : Mirror(reflecting: child.value).children.map(\.value)
        return (parts[0], parts.map { String(reflecting: $0) }.joined(separator: ": "))
    }
    let sorted = elements.sorted { a, b in
        if let key = a.key as? any Comparable, let isLess = isLess(key, b.key) { return isLess }
        return a.text < b.text
    }
    return "[" + sorted.map(\.text).joined(separator: ", ") + "]"
}

private func isLess<T: Comparable>(_ a: T, _ b: Any) -> Bool? { (b as? T).map { a < $0 } }

private func finite<S: Collection>(
    _ quantifier: Quantifier, _ domain: S, _ body: @escaping (S.Element) throws -> some Proposition
) -> Property {
    Property(.finite(quantifier, Domain(count: domain.count, instances: AnySequence(domain.lazy.map { element in
        Instance(values: { describe(element) }, body: { try body(element).asProperty.formula })
    }))))
}

// MARK: - Quantifiers

/// For every value of a generator. Samples it.
public func forAll<A>(_ a: Gen<A>, _ body: @escaping (A) throws -> some Proposition) -> Property {
    Property(.sampled(.forAll) { source in
        let a = try a.run(&source)
        return Instance(values: { describe(a) }, body: { try body(a).asProperty.formula })
    })
}

/// For all values of several generators, sampled together.
public func forAll<A, B>(
    _ a: Gen<A>, _ b: Gen<B>, _ body: @escaping (A, B) throws -> some Proposition
) -> Property {
    Property(.sampled(.forAll) { source in
        let (a, b) = (try a.run(&source), try b.run(&source))
        return Instance(values: { describe(a, b) }, body: { try body(a, b).asProperty.formula })
    })
}

/// For all values of several generators, sampled together.
public func forAll<A, B, C>(
    _ a: Gen<A>, _ b: Gen<B>, _ c: Gen<C>, _ body: @escaping (A, B, C) throws -> some Proposition
) -> Property {
    Property(.sampled(.forAll) { source in
        let (a, b, c) = (try a.run(&source), try b.run(&source), try c.run(&source))
        return Instance(values: { describe(a, b, c) }, body: { try body(a, b, c).asProperty.formula })
    })
}

/// For all values of several generators, sampled together.
public func forAll<A, B, C, D>(
    _ a: Gen<A>, _ b: Gen<B>, _ c: Gen<C>, _ d: Gen<D>,
    _ body: @escaping (A, B, C, D) throws -> some Proposition
) -> Property {
    Property(.sampled(.forAll) { source in
        let (a, b, c, d) = (try a.run(&source), try b.run(&source), try c.run(&source), try d.run(&source))
        return Instance(values: { describe(a, b, c, d) }, body: { try body(a, b, c, d).asProperty.formula })
    })
}

/// For every element of a finite domain. Tries them all, in order.
public func forAll<S: Collection>(
    in domain: S, _ body: @escaping (S.Element) throws -> some Proposition
) -> Property { finite(.forAll, domain, body) }

/// For some value of a generator. Samples it.
public func exists<A>(_ a: Gen<A>, _ body: @escaping (A) throws -> some Proposition) -> Property {
    Property(.sampled(.exists) { source in
        let a = try a.run(&source)
        return Instance(values: { describe(a) }, body: { try body(a).asProperty.formula })
    })
}

/// For some element of a finite domain. Tries them all, in order.
public func exists<S: Collection>(
    in domain: S, _ body: @escaping (S.Element) throws -> some Proposition
) -> Property { finite(.exists, domain, body) }

// MARK: - Connectives

precedencegroup ImplicationPrecedence {
    lowerThan: LogicalDisjunctionPrecedence
    higherThan: TernaryPrecedence
    associativity: right
}
infix operator ==> : ImplicationPrecedence

/// p implies q.
///
/// `q` is not evaluated when `p` is refuted, so it may rely on `p`.
/// A sampled case where `p` is refuted counts as discarded, unless it is a
/// counterexample to the whole claim, as it is for `!(p ==> q)`.
public func ==> (p: some Proposition, q: @escaping @autoclosure () throws -> some Proposition) -> Property {
    Property(.implies(p.asProperty.formula) { try q().asProperty.formula })
}

/// Not p.
public prefix func ! (p: Property) -> Property { Property(.not(p.formula)) }

/// p and q. `q` is not evaluated when `p` is refuted.
public func && (p: Property, q: @escaping @autoclosure () throws -> some Proposition) -> Property {
    Property(.and(p.formula) { try q().asProperty.formula })
}
/// p and q. `q` is not evaluated when `p` is refuted.
public func && (p: Bool, q: @escaping @autoclosure () throws -> Property) -> Property {
    Property(.and(p.asProperty.formula) { try q().formula })
}
/// p or q. `q` is not evaluated when `p` is proved.
public func || (p: Property, q: @escaping @autoclosure () throws -> some Proposition) -> Property {
    Property(.or(p.formula) { try q().asProperty.formula })
}
/// p or q. `q` is not evaluated when `p` is proved.
public func || (p: Bool, q: @escaping @autoclosure () throws -> Property) -> Property {
    Property(.or(p.asProperty.formula) { try q().formula })
}

/// Equality that reports both sides. `==` gives only a `Bool`.
public func equal<T: Equatable>(_ a: T, _ b: T) -> Property {
    let isEqual = a == b
    return Property(.truth(isEqual) {
        isEqual ? ["≡ both are \(describe(a))"] : ["≡ left:  \(describe(a))", "  right: \(describe(b))"]
    })
}
