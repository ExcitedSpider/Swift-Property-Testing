# ``PropertyTemporal``

State what must hold over time, in every run of a system.

## Overview

``runs(of:maxSteps:_:)`` describes a system by its operations. `⊨` says that every run satisfies a formula of linear
temporal logic, and `check` from `PropertyTesting` tests it:

```swift
var servers: Runs<Server> {
    runs(of: Server()) {
        operation("submit") { $0.submit() }
        operation("serve") { $0.serve() }
        closing("serve", times: 100) { $0.serve() }
    }
}

@Test func waitingRequestsAreServed() throws {
    let waiting = atom { (s: Server) in !s.waiting.isEmpty }
    try check(servers ⊨ □(waiting ⇒ ◇(¬waiting)))
}
```

With a `closing` step, a run is complete, so `◇p` is refuted if p has not held by the end. Without one, a run is the
start of a longer one, and such a `◇p` is inconclusive. The
[README](https://github.com/ExcitedSpider/Swift-Property-Testing#temporal-properties) explains this further.

## Topics

### Runs of a system

- ``runs(of:maxSteps:_:)``
- ``Runs``
- ``⊨(_:_:)``

### Recorded runs

- ``trace(_:isComplete:)``
- ``Trace``

### Operations

- ``Action``
- ``operation(_:weight:when:_:)``
- ``operation(_:_:weight:when:_:)``
- ``operation(_:_:_:weight:when:_:)``
- ``operation(_:from:weight:when:_:)``
- ``operation(_:from:_:weight:when:_:)``
- ``closing(_:times:when:_:)``

### Formulas about time

- ``Temporal``
- ``atom(_:)``
- ``□(_:)``
- ``always(_:)``
- ``◇(_:)``
- ``eventually(_:)``
- ``○(_:)``
- ``next(_:)``
- ``step(_:)``
- ``Step``

### Connectives

- ``⇒(_:_:)``
- ``∧(_:_:)``
- ``∨(_:_:)``
- ``¬(_:)``
- ``==>(_:_:)``
- ``&&(_:_:)``
- ``||(_:_:)``
- ``!(_:)``
