// The notation of logic. Each symbol means the same as the spelled-out name
// next to it, which can be used instead.
//
// A quantifier takes its domain and its body in one pair of brackets, as in
// `∀(1..<7, { a in a > 0 })`. Swift counts ∀ as an operator, so it cannot be
// called with a trailing closure. A `Gen` is sampled, a collection is covered.

infix operator ⇒ : ImplicationPrecedence
infix operator ∧ : LogicalConjunctionPrecedence
infix operator ∨ : LogicalDisjunctionPrecedence
infix operator ≡ : ComparisonPrecedence
infix operator ≤ : ComparisonPrecedence
infix operator ≥ : ComparisonPrecedence
infix operator ≠ : ComparisonPrecedence
infix operator ∈ : ComparisonPrecedence
infix operator ∉ : ComparisonPrecedence
prefix operator ¬
prefix operator ∀
prefix operator ∃
// Swift reads adjacent symbols as one operator, so these need their own names.
prefix operator ¬∀
prefix operator ¬∃

// MARK: - Quantifiers: forAll, exists

/// For all values of the generators, like `forAll`.
public prefix func ∀ <A>(_ q: (Gen<A>, (A) throws -> some Proposition)) -> Property { forAll(q.0, q.1) }
/// For all values of the generators, like `forAll`.
public prefix func ∀ <A, B>(_ q: (Gen<A>, Gen<B>, (A, B) throws -> some Proposition)) -> Property {
    forAll(q.0, q.1, q.2)
}
/// For all values of the generators, like `forAll`.
public prefix func ∀ <A, B, C>(_ q: (Gen<A>, Gen<B>, Gen<C>, (A, B, C) throws -> some Proposition)) -> Property {
    forAll(q.0, q.1, q.2, q.3)
}
/// For all values of the generators, like `forAll`.
public prefix func ∀ <A, B, C, D>(
    _ q: (Gen<A>, Gen<B>, Gen<C>, Gen<D>, (A, B, C, D) throws -> some Proposition)
) -> Property { forAll(q.0, q.1, q.2, q.3, q.4) }
/// For all elements of a collection, like `forAll(in:_:)`.
public prefix func ∀ <S: Collection>(_ q: (S, (S.Element) throws -> some Proposition)) -> Property {
    forAll(in: q.0, q.1)
}

/// There is a value of the generator, like `exists`.
public prefix func ∃ <A>(_ q: (Gen<A>, (A) throws -> some Proposition)) -> Property { exists(q.0, q.1) }
/// There is an element of a collection, like `exists(in:_:)`.
public prefix func ∃ <S: Collection>(_ q: (S, (S.Element) throws -> some Proposition)) -> Property {
    exists(in: q.0, q.1)
}

/// Not for all: `!forAll(…)`.
public prefix func ¬∀ <A>(_ q: (Gen<A>, (A) throws -> some Proposition)) -> Property { !forAll(q.0, q.1) }
/// Not for all: `!forAll(…)`.
public prefix func ¬∀ <S: Collection>(_ q: (S, (S.Element) throws -> some Proposition)) -> Property {
    !forAll(in: q.0, q.1)
}
/// There is none: `!exists(…)`.
public prefix func ¬∃ <A>(_ q: (Gen<A>, (A) throws -> some Proposition)) -> Property { !exists(q.0, q.1) }
/// There is none: `!exists(…)`.
public prefix func ¬∃ <S: Collection>(_ q: (S, (S.Element) throws -> some Proposition)) -> Property {
    !exists(in: q.0, q.1)
}

// MARK: - Connectives: ==>, &&, ||, !

/// p implies q, like `p ==> q`.
public func ⇒ (p: some Proposition, q: @escaping @autoclosure () throws -> some Proposition) -> Property {
    p ==> (try q())
}

/// p and q, like `p && q`.
public func ∧ (p: Bool, q: @autoclosure () throws -> Bool) rethrows -> Bool { try p && q() }
/// p and q, like `p && q`.
public func ∧ (p: Property, q: @escaping @autoclosure () throws -> some Proposition) -> Property { p && (try q()) }
/// p and q, like `p && q`.
public func ∧ (p: Bool, q: @escaping @autoclosure () throws -> Property) -> Property { p && (try q()) }

/// p or q, like `p || q`.
public func ∨ (p: Bool, q: @autoclosure () throws -> Bool) rethrows -> Bool { try p || q() }
/// p or q, like `p || q`.
public func ∨ (p: Property, q: @escaping @autoclosure () throws -> some Proposition) -> Property { p || (try q()) }
/// p or q, like `p || q`.
public func ∨ (p: Bool, q: @escaping @autoclosure () throws -> Property) -> Property { p || (try q()) }

/// Not p, like `!p`.
public prefix func ¬ (p: Bool) -> Bool { !p }
/// Not p, like `!p`.
public prefix func ¬ (p: Property) -> Property { !p }

// MARK: - Relations: equal, <=, >=, !=, contains

/// Equality that reports both sides, like `equal(a, b)`. `==` gives only a `Bool`.
public func ≡ <T: Equatable>(a: T, b: T) -> Property { equal(a, b) }
/// Like `a <= b`.
public func ≤ <T: Comparable>(a: T, b: T) -> Bool { a <= b }
/// Like `a >= b`.
public func ≥ <T: Comparable>(a: T, b: T) -> Bool { a >= b }
/// Like `a != b`.
public func ≠ <T: Equatable>(a: T, b: T) -> Bool { a != b }
/// a is an element of s, like `s.contains(a)`.
public func ∈ <S: Sequence>(a: S.Element, s: S) -> Bool where S.Element: Equatable { s.contains(a) }
/// a is not an element of s, like `!s.contains(a)`.
public func ∉ <S: Sequence>(a: S.Element, s: S) -> Bool where S.Element: Equatable { !s.contains(a) }
