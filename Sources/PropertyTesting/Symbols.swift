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

public prefix func ∀ <A>(_ q: (Gen<A>, (A) throws -> some Proposition)) -> Property { forAll(q.0, q.1) }
public prefix func ∀ <A, B>(_ q: (Gen<A>, Gen<B>, (A, B) throws -> some Proposition)) -> Property {
    forAll(q.0, q.1, q.2)
}
public prefix func ∀ <A, B, C>(_ q: (Gen<A>, Gen<B>, Gen<C>, (A, B, C) throws -> some Proposition)) -> Property {
    forAll(q.0, q.1, q.2, q.3)
}
public prefix func ∀ <A, B, C, D>(
    _ q: (Gen<A>, Gen<B>, Gen<C>, Gen<D>, (A, B, C, D) throws -> some Proposition)
) -> Property { forAll(q.0, q.1, q.2, q.3, q.4) }
public prefix func ∀ <S: Collection>(_ q: (S, (S.Element) throws -> some Proposition)) -> Property {
    forAll(in: q.0, q.1)
}

public prefix func ∃ <A>(_ q: (Gen<A>, (A) throws -> some Proposition)) -> Property { exists(q.0, q.1) }
public prefix func ∃ <S: Collection>(_ q: (S, (S.Element) throws -> some Proposition)) -> Property {
    exists(in: q.0, q.1)
}

public prefix func ¬∀ <A>(_ q: (Gen<A>, (A) throws -> some Proposition)) -> Property { !forAll(q.0, q.1) }
public prefix func ¬∀ <S: Collection>(_ q: (S, (S.Element) throws -> some Proposition)) -> Property {
    !forAll(in: q.0, q.1)
}
public prefix func ¬∃ <A>(_ q: (Gen<A>, (A) throws -> some Proposition)) -> Property { !exists(q.0, q.1) }
public prefix func ¬∃ <S: Collection>(_ q: (S, (S.Element) throws -> some Proposition)) -> Property {
    !exists(in: q.0, q.1)
}

// MARK: - Connectives: ==>, &&, ||, !

public func ⇒ (p: some Proposition, q: @escaping @autoclosure () throws -> some Proposition) -> Property {
    p ==> (try q())
}

public func ∧ (p: Bool, q: @autoclosure () throws -> Bool) rethrows -> Bool { try p && q() }
public func ∧ (p: Property, q: @escaping @autoclosure () throws -> some Proposition) -> Property { p && (try q()) }
public func ∧ (p: Bool, q: @escaping @autoclosure () throws -> Property) -> Property { p && (try q()) }

public func ∨ (p: Bool, q: @autoclosure () throws -> Bool) rethrows -> Bool { try p || q() }
public func ∨ (p: Property, q: @escaping @autoclosure () throws -> some Proposition) -> Property { p || (try q()) }
public func ∨ (p: Bool, q: @escaping @autoclosure () throws -> Property) -> Property { p || (try q()) }

public prefix func ¬ (p: Bool) -> Bool { !p }
public prefix func ¬ (p: Property) -> Property { !p }

// MARK: - Relations: equal, <=, >=, !=, contains

/// Equality that reports both sides, like `equal(a, b)`. `==` gives only a `Bool`.
public func ≡ <T: Equatable>(a: T, b: T) -> Property { equal(a, b) }
public func ≤ <T: Comparable>(a: T, b: T) -> Bool { a <= b }
public func ≥ <T: Comparable>(a: T, b: T) -> Bool { a >= b }
public func ≠ <T: Equatable>(a: T, b: T) -> Bool { a != b }
public func ∈ <S: Sequence>(a: S.Element, s: S) -> Bool where S.Element: Equatable { s.contains(a) }
public func ∉ <S: Sequence>(a: S.Element, s: S) -> Bool where S.Element: Equatable { !s.contains(a) }
