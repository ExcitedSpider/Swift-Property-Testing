# ``PropertyTesting``

Check that a type behaves exactly like one you trust, and state rules about values.

## Overview

Write what should be true, as a formula. ``check(_:seed:cases:shrinkLimit:shrinkFor:replaying:)`` looks for a counterexample, shrinks it and
throws it as an error, which fails the test:

```swift
@Test func reversingTwiceChangesNothing() throws {
    try check(∀(.array(of: .int), { xs in Array(xs.reversed().reversed()) ≡ xs }))
}
```

To compare a type with a trusted one, use ``equivalent(_:_:maxSteps:afterAnySequenceOf:observing:)``. No sequence of
operations may lead to a result or an observation that differs:

```swift
var behavesLikeArray: Property {
    equivalent(RingQueue(), [Int](),
        afterAnySequenceOf: {
            operation("append", .int) { $0.append($1) } and: { $0.append($1) }
            operation("popFirst") { $0.popFirst() } and: { $0.isEmpty ? nil : $0.removeFirst() }
        },
        observing: {
            query("elements") { $0.elements } and: { $0 }
        })
}
```

Every symbol of logic also has a spelled-out name, such as `forAll` for `∀`. The
[README](https://github.com/ExcitedSpider/Swift-Property-Testing#readme) is the guide: it explains the notation, what a
result means, and pitfalls. This reference lists every declaration.

## Topics

### Checking

- ``check(_:seed:cases:shrinkLimit:shrinkFor:replaying:)``
- ``check(_:exhaustively:)``
- ``check(seed:cases:shrinkLimit:shrinkFor:parallel:_:)``
- ``Bound``
- ``CheckReport``
- ``PropertyFailure``
- ``Verdict``

### Formulas

- ``Property``
- ``Proposition``

### What the cases cover

- ``Proposition/covering(_:_:atLeast:)``
- ``knownIssue(_:when:isIntermittent:_:)``

### Quantifiers

- ``∀(_:)``
- ``∃(_:)``
- ``¬∀(_:)``
- ``¬∃(_:)``
- ``forAll(_:_:)``
- ``forAll(_:_:_:)``
- ``forAll(_:_:_:_:)``
- ``forAll(_:_:_:_:_:)``
- ``forAll(in:_:)``
- ``exists(_:_:)``
- ``exists(in:_:)``

### Connectives

- ``⇒(_:_:)``
- ``∧(_:_:)``
- ``∨(_:_:)``
- ``¬(_:)``
- ``==>(_:_:)``
- ``&&(_:_:)``
- ``||(_:_:)``
- ``!(_:)``

### Relations

- ``≡(_:_:)``
- ``equal(_:_:)``
- ``≤(_:_:)``
- ``≥(_:_:)``
- ``≠(_:_:)``
- ``∈(_:_:)``
- ``∉(_:_:)``

### Equivalence of two models

- ``equivalent(_:_:maxSteps:afterAnySequenceOf:observing:)``
- ``equivalent(_:_:as:maxSteps:afterAnySequenceOf:observing:)``
- ``Step``
- ``Observation``
- ``Steps``

### Operations

- ``operation(_:weight:when:_:and:)``
- ``operation(_:_:weight:when:_:and:)``
- ``operation(_:_:_:weight:when:_:and:)``
- ``operation(_:from:weight:when:_:and:)``
- ``operation(_:from:_:weight:when:_:and:)``

### Operations whose result must satisfy a rule

- ``operation(_:weight:when:_:and:ensuring:)``
- ``operation(_:_:weight:when:_:and:ensuring:)``
- ``operation(_:_:_:weight:when:_:and:ensuring:)``
- ``operation(_:from:weight:when:_:and:ensuring:)``
- ``operation(_:from:_:weight:when:_:and:ensuring:)``

### Combinations of two versions

- ``combination(_:weight:_:and:)``
- ``combination(_:_:weight:_:and:)``
- ``combination(_:_:_:weight:_:and:)``
- ``combination(_:weight:_:and:ensuring:)``
- ``combination(_:_:weight:_:and:ensuring:)``
- ``combination(_:_:_:weight:_:and:ensuring:)``

### Observations

- ``query(_:_:and:)``
- ``query(_:_:_:and:)``
- ``query(_:from:_:and:)``
- ``query(_:by:_:and:)``
- ``query(_:_:by:_:and:)``
- ``query(_:from:by:_:and:)``
- ``comparison(_:_:and:)``
- ``invariant(_:_:)``
- ``abstraction(_:)``

### One closure for both models

If both models have one type or share a protocol, write each step once.

- ``operation(_:weight:when:_:)``
- ``operation(_:_:weight:when:_:)``
- ``operation(_:_:_:weight:when:_:)``
- ``operation(_:from:weight:when:_:)``
- ``operation(_:from:_:weight:when:_:)``
- ``query(_:_:)``
- ``query(_:_:_:)``
- ``query(_:from:_:)``
- ``comparison(_:_:)``

### Generators

- ``Gen``
- ``Source``
- ``Discard``

### Reports

- ``CustomReportStringConvertible``
