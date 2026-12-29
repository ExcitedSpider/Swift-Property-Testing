# swift-property-testing

**Check that your type behaves exactly like one you trust.**

Your queue should behave like an `Array`, and so should every old copy of it. Say so in one test. The library compares
the two on a thousand random sequences of calls, or on [every short one](#every-case-up-to-a-bound), and shows you the
shortest difference it finds.

**[See the introduction](https://excitedspider.github.io/Swift-Property-Testing/)**, also if you have never used a
property test. This page is the guide. The **[API reference](https://excitedspider.github.io/Swift-Property-Testing/api/documentation/)**
lists every declaration.

## An example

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

@Test func queueBehavesLikeArray() throws {
    try check(behavesLikeArray)
}
```

With a bug planted in how [the queue](Examples/RingQueue/RingQueue.swift) grows, its four unit tests still pass. This
test fails, and the seven calls show why: the buffer is full, wraps around, and then grows without moving the wrapped
elements.

```text
refuted
  ∀ fails for append(0); append(0); append(0); append(0); popFirst(); append(-1); append(0)
    elements differs
      left:  [0, 0, 0, 0, 0]
      right: [0, 0, 0, -1, 0]
```

You can state three kinds of rule:

| Rules about | For example |
| --- | --- |
| [two types that behave the same](#equivalence) | **No sequence of calls** tells your queue apart from an `Array`. |
| [values](#formulas) | On **every** background, **there is** a text color that is readable. |
| [what happens over time](#temporal-properties) | However the responses arrive, the search screen **eventually** shows the results for what was typed. |

They combine. This is a theorem about the puzzle with [two jugs](Examples/Site/Jugs.swift) and a tap: if their sizes
have no common factor, you can measure every amount up to the larger one.

```swift
var coprimeJugsMeasureEverything: Property {
    ∀(1...5, { a in ∀(1...5, { b in
        ¬∃(2...5, { d in a % d == 0 ∧ b % d == 0 }) ⇒
            ∀(0...max(a, b), { goal in
                ¬(jugs(a, b) ⊨ □(¬measured(goal)))
            })
    }) })
}

@Test func theTheoremHolds() throws {
    try check(coprimeJugsMeasureEverything, cases: 100_000)
}
```

The last line of the formula says that not every run always misses the goal, so some run reaches it. For these sizes the
theorem is [proved](#what-a-result-means), not only tested.

It needs Swift 6 and has no third-party dependencies.

> **Status:** this is 0.6.0 ([changes](CHANGELOG.md)). The API may still change before 1.0.

## Adding it to a package

```swift
// In `dependencies` of the package:
.package(url: "https://github.com/ExcitedSpider/Swift-Property-Testing.git", from: "0.6.0")

// In `dependencies` of a test target:
.product(name: "PropertyTesting", package: "Swift-Property-Testing")
```

Add `PropertyTemporal` for temporal logic, and `PropertyExpectations` for `expect`, in the same way.

## Formulas

Write what should be true, as a formula. The library looks for a counterexample and shrinks it.

```swift
@Test func readOverWrite() throws {
    try check(∀(dictionaries, keys, keys, .int, { d, k, j, v in
        var updated = d
        updated[k] = v
        return updated[j] ≡ (j == k ? v : d[j])
    }))
}
```

| Logic | Symbol | Spelled out |
| --- | --- | --- |
| for all | `∀(domain, { x in … })` | `forAll(gen) { x in … }`, `forAll(in: elements) { x in … }` |
| exists | `∃(domain, { x in … })` | `exists(gen) { x in … }`, `exists(in: elements) { x in … }` |
| implies | `p ⇒ q` | `p ==> q` |
| and, or, not | `p ∧ q`, `p ∨ q`, `¬p` | `p && q`, `p \|\| q`, `!p` |
| equal, reporting both sides | `a ≡ b` | `equal(a, b)` |
| relations | `≤` `≥` `≠` `∈` `∉` | `<=` `>=` `!=` `contains` |

The domain is a generator, which is **sampled**, or a collection such as `1..<7`, of which **every element** is tried.
From tightest to loosest: `¬`, relations, `∧`, `∨`, `⇒`. Implication groups to the right.

```swift
@Test func orderIsTransitive() throws {
    try check(∀(keys, keys, keys, { x, y, z in x ≤ y ⇒ y ≤ z ⇒ x ≤ z }))
}

@Test func everyNonzeroResidueHasAnInverse() throws {
    try check(∀(1..<7, { a in ∃(1..<7, { b in a * b % 7 == 1 }) }))
}

@Test func noSquareIsTwoModuloFive() throws {
    try check(¬∃(0..<5, { x in x * x % 5 == 2 }))
}

@Test func nonemptyListsHaveALeastElement() throws {
    try check(∀(lists, { xs in
        ¬xs.isEmpty ⇒ ∃(xs, { m in ∀(xs, { x in m ≤ x }) ∧ m ∈ xs })
    }))
}
```

- **The body goes inside the brackets of `∀`.** Swift counts `∀` as an operator, so `∀(xs) { … }` does not compile.
- **Two prefix symbols need brackets between them,** as in `¬(□p)`. Swift reads `¬□` as one operator. `¬∀` and `¬∃` are defined.
- Reports show values in the order of the closure's parameters. Swift does not reveal their names.

## Equivalence

Two models are equivalent when no sequence of operations leads to a result or an observation that differs. This is one
test, not one per line: the library mixes the operations into random sequences, runs each on both models, and shrinks
a sequence that tells them apart.

```swift
@Test func sortedMapBehavesLikeDictionary() throws {
    try check(equivalent(SortedMap(), [Int: Int](),
        afterAnySequenceOf: {
            operation("insert", keys, .int) { $0[$1] = $2 } and: { $0[$1] = $2 }
            operation("delete", keys) { $0[$1] = nil } and: { $0[$1] = nil }
        },
        observing: {
            query("lookup", keys) { $0[$1] } and: { $0[$1] }
            query("count") { $0.count } and: { $0.count }
            invariant("sorted") { map in
                zip(map.entries, map.entries.dropFirst()).allSatisfy { $0.key < $1.key }
            }
        }))
}
```

**`afterAnySequenceOf`** takes what changes the state:

| Step | Meaning |
| --- | --- |
| `operation("insert", keys, values) {…} and: {…}` | Does the same to both. Results are compared, if there are any. |
| `operation("pop", when: {…}) {…} and: {…}` | Is run only where the condition holds. |
| `operation("delete", from: { $0.keys }) {…} and: {…}` | Picks its argument [from the current state](#arguments-from-the-state). |
| `operation("push") {…} and: {…} ensuring: {…}` | The result must satisfy [a rule](#rules-for-a-result). |
| `operation("insert", keys, values, weight: 5) {…} and: {…}` | Is drawn five times as often as a step without a weight. |
| `combination("merge") {…} and: {…}` | An operation on two versions of each model: the current one and any earlier copy. Can also take generated arguments, and `ensuring`. |

**`observing`** takes what must not differ:

| Observation | Meaning |
| --- | --- |
| `query("count") {…} and: {…}` | Compared after every step. |
| `query("lookup", keys) {…} and: {…}` | With arguments, also `from:` the state: compared at random points of the sequence. |
| `query("first", by: ==) {…} and: {…}` | Compares results that are not `Equatable`, such as tuples, in your own way. |
| `comparison("==") {…} and: {…}` | Compares the current version with itself and with every earlier copy, after every step. |
| `invariant("sorted") {…}` | Must hold for the first model after every step. |
| `abstraction { a in … }` | Maps the first model to the second. Compared after every step. |

A check with nothing to compare fails: give at least one observation, or a step that returns a result.

**Snapshots are automatic.** The library copies both models at random points, goes on with either copy, and compares
the old ones again after later steps. That finds missing copy-on-write. Classes have no snapshots. In a report, `snapshot 1`
is the first copy taken, `swap(snapshot 1)` exchanges it with the current version, and `merge(snapshot 1)` merges it into that.

If both types share a protocol, write each step once:

```swift
@Test func sortedMapBehavesLikeDictionaryInShort() throws {
    try check(equivalent(SortedMap(), [Int: Int](), as: (any IntMap).self,
        afterAnySequenceOf: {
            operation("insert", keys, .int) { $0[$1] = $2 }
            operation("delete", keys) { $0[$1] = nil }
        },
        observing: {
            query("lookup", keys) { $0[$1] }
            query("count") { $0.count }
        }))
}
```

### Weights, `if` and `for`

Both blocks can contain `if`, `if`/`else`, `switch` and `for`. This test inserts more often than it deletes, so that the
maps grow, and looks up every key after every step:

```swift
@Test func sortedMapBehavesLikeDictionaryWhenItGrows() throws {
    try check(equivalent(SortedMap(), [Int: Int](),
        afterAnySequenceOf: {
            operation("insert", keys, .int, weight: 5) { $0[$1] = $2 } and: { $0[$1] = $2 }
            operation("delete", keys) { $0[$1] = nil } and: { $0[$1] = nil }
        },
        observing: {
            for key in 0...9 {
                query("lookup \(key)") { $0[key] } and: { $0[key] }
            }
        }))
}
```

A weight changes only how often a random check draws a step. An exhaustive check tries each sequence once anyway. If no
operation is left, for example since the condition of an `if` is false, the check fails.

### Arguments from the state

A random key from a large range is almost never one that is in the map, so deleting it tests little. `from` picks one of
the values that are there just before the step:

```swift
@Test func deletingAnyKeyThatIsThere() throws {
    try check(equivalent(SortedMap(), [Int: Int](),
        afterAnySequenceOf: {
            operation("insert", .int, .int) { $0[$1] = $2 } and: { $0[$1] = $2 }
            operation("delete", from: { $0.keys }) { $0[$1] = nil } and: { $0[$1] = nil }
        },
        observing: {
            query("lookup", from: { $0.keys }) { $0[$1] } and: { $0[$1] }
            query("count") { $0.count } and: { $0.count }
        }))
}
```

- The closure gets the second model, the trusted one, and gives the values to pick from. A generator for another argument
  can follow: `operation("update", from: { $0.keys }, .int) {…} and: {…}`.
- They are sorted, so that a seed picks the same ones again. If they cannot be sorted, return an array in an order that is
  always the same. Anything else fails the check.
- If there are none, the step is skipped. If there are none in the whole check, the check fails as vacuous.
- An exhaustive check tries as many of them as its bound has `values`, the first ones.

### Rules for a result

Sometimes a result is not simply right or wrong. This `merge` returns true only if nothing changed, but false can also mean
that it does not know. With `ensuring`, the result is not compared, but must satisfy a rule:

```swift
@Test func mergeClaimsNoMoreThanItKnows() throws {
    try check(equivalent(SortedMap(), [Int: Int](),
        afterAnySequenceOf: {
            operation("insert", keys, .int) { $0[$1] = $2 } and: { $0[$1] = $2 }
            combination("merge") {
                $0.merge($1)
            } and: {
                $0.merge($1) { _, new in new }
            } ensuring: { before, other, after, isUnchanged in
                isUnchanged ⇒ after ≡ before
            }
        },
        observing: {
            query("count") { $0.count } and: { $0.count }
        }))
}
```

- `before`, `other` and `after` are values of the second model. A copy of the first one would keep it from ever changing in
  place. For an `operation`, the rule gets `before, after, result`.
- The second closure returns nothing. The second model must be a value type.
- The rule is a `Bool` or a formula. Its quantifiers can range over collections, but not over generators.
- If the left side of a `⇒` in it never holds in the whole check, the check fails as vacuous.
- A report shows the states, the result, and what the formula says about them.

### Conditions

Some calls are not allowed in every state, and in Swift a wrong one usually ends the process. `when` says where an
operation is allowed:

```swift
@Test func twoStackQueueBehavesLikeArray() throws {
    try check(equivalent(TwoStackQueue(), [Int](),
        afterAnySequenceOf: {
            operation("enqueue", .int) { $0.enqueue($1) } and: { $0.append($1) }
            operation("dequeue", when: { !$0.isEmpty }) { $0.dequeue() } and: { $0.removeFirst() }
        },
        observing: {
            query("elements") { $0.elements } and: { $0 }
        }))
}
```

- The condition is judged on the second model, the trusted one, and also gets the arguments: `when: { $0.indices.contains($1) }`.
- Where it does not hold, the step is skipped. It is judged again in every run, so shrinking and replay skip it too.
- If the condition of an operation never holds in the whole check, the check fails as vacuous.
- A query has no condition, since it can return `nil`: `{ $0.last }`.

## Temporal properties

These are in a module of their own, `PropertyTemporal`, so that other tests do not see its names. Add it to the test
target's dependencies in `Package.swift`, next to `PropertyTesting`, and import both:

```swift
import PropertyTemporal
import PropertyTesting
```

If the compiler says `cannot find operator '□' in scope`, the import is missing.

`runs` describes a system by its operations, and `⊨` says that every run satisfies a formula:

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

| Symbol | Spelled out | Holds in a state if |
| --- | --- | --- |
| | `atom { s in … }` | the condition holds for that state |
| `□p` | `always(p)` | p holds from there on |
| `◇p` | `eventually(p)` | p holds there or later |
| `○p` | `next(p)` | there is a next state, and p holds in it |
| | `p.until(q)` | q holds there or later, and p in every state before that |
| `□(step { s, t in … })` | `always(step { … })` | the condition holds for every two consecutive states from there on |
| `◇(step { s, t in … })` | `eventually(step { … })` | the condition holds for some two consecutive states from there on |

`atom` turns a condition on a state into a proposition. Naming it keeps the formula short. The state's type is needed
there, since nothing else in that line tells Swift. For a single use, `□{ … }`, `◇{ … }` and `○{ … }` take a condition directly.

`operation` and `closing` take a `when` here too. A skipped step adds no state to the run, and `closing` stops at the
first state where its condition does not hold.

The state must be a value type, because a run keeps a copy of every state.

**Steps.** `step` compares a state with the one after it:

```swift
@Test func servedNeverGoesDown() throws {
    try check(servers ⊨ □(step { before, after in before.served <= after.served }))
}
```

The last state has none after it, so a `step` is not a formula that holds in a state. Only `□` and `◇` take it. If no run
has two states, `□(step { … })` fails as vacuous.

**Recorded runs.** Code that runs by itself, such as a loop with tasks, cannot be driven by `runs`. Record its states or
events in an array, and check that with `trace`:

```swift
@Test func cancellationIsHandled() async throws {
    var events: [Event] = []
    await runWorker(cancelAfter: 3) { events.append($0) }

    let cancelRequested = atom { $0 == Event.cancelRequested }
    let cancelled = atom { $0 == Event.cancelled }
    try check(trace(events, isComplete: true) ⊨ □(cancelRequested ⇒ ◇cancelled))
}
```

- The result is about this one run. Another run may take another order.
- Say `isComplete: true` if nothing more could happen. Without it, a `◇` that was not met is inconclusive. That fails the
  check too, but inside a ∀ over a generator it is not shrunk.
- An empty trace fails the check, also under `¬`.

**Finite runs.** Whether `◇p` can fail depends on whether the run is over:

- With a `closing` step, repeated at the end of every run, a run is **complete**. The formula has its finite-trace
  meaning (LTLf), so `◇p` is refuted if p has not held by the end. It means "within that many closing steps".
- Without one, a run is **the start of a longer one**. `□p` can be refuted but not proved, and `◇p` proved but not refuted.
  An open `◇p` is inconclusive. On the left of a `⇒`, it is not known to be false, so the `⇒` does not count as vacuous.

A `trace` with `isComplete: true` is complete, and any other is the start of a longer run.

## What a result means

Sampling can refute a ∀ but not prove it, and can prove an ∃ but not refute it. A check therefore has one of four verdicts:

| Verdict | Established by | Test |
| --- | --- | --- |
| `proved` | a witness for ∃, or every element of a finite domain for ∀ | passes |
| `notRefuted` | a sampled ∀ with no counterexample found | passes |
| `notProved` | a sampled ∃ with no witness found | fails as *inconclusive* |
| `refuted` | a counterexample for ∀, or every element of a finite domain for ∃ | fails |

They are ordered `refuted < notProved < notRefuted < proved`. `∧` and ∀ take the minimum, `∨` and ∃ the maximum, and `¬`
reverses the order. So `¬∀(…)` cannot pass just because no counterexample was found, and nesting never claims
more than its parts.

**∃x ∀y is the weak spot of sampling.** The search tries up to 1,000 values of x, and one with no counterexample among the sampled y is
enough, so luck has many chances. Therefore each candidate x must also withstand 10,000 fresh values of y. A false claim can
still pass if its counterexamples are rare. In 200 checks of a claim that is false for every x, it passed 0 times when 1 y in 400
was a counterexample, 3 times at 1 in 1,000, and 199 times at 1 in 2,000. The same goes for ¬∀x ∃y. Give y a
finite domain, or check exhaustively, where you can.

**`Discard()` restricts the domain.** After `throw Discard()`, the innermost quantifier ranges only over the values that were
not rejected, and `proved` or `refuted` is about those. Reports count the rejected ones as discards.

Two things fail the check even under a negation:

- **An error thrown by the code under test.** It is shrunk like a counterexample.
- **Vacuity:** in the whole check, the left side of some `⇒` never held or some ∀ over a collection never had an
  element, the condition of some operation never held, `from` never had a value to pick, or more than 10 samples were
  discarded for each one wanted.

A sampled case where the left side of `⇒` is false is discarded. It never helps a claim to pass, but it can refute one:
any x where P is false is a counterexample to ∀x. ¬(P → Q).

`proved` assumes that the code under test is deterministic. Passing tests are bounded evidence, not proof.

## What the cases cover

A check passes easily if its cases miss what matters. `covering` counts those that belong to a class, and `atLeast` fails
the check if they are too few:

```swift
@Test func readOverWriteMeetsEqualKeys() throws {
    let report = try check(∀(dictionaries, keys, keys, .int, { d, k, j, v in
        var updated = d
        updated[k] = v
        return (updated[j] ≡ (j == k ? v : d[j]))
            .covering("same key", j == k, atLeast: 0.05)
            .covering("new key", d[k] == nil)
    }))
    print(report)
}
```

`check` returns a report. Printing it shows the shares, and how many cases were discarded:

```text
passed: no counterexample found
  ∀ has no counterexample in 1000 samples
  seed 1, 1000 cases, 0 discards
  10.0% same key (at least 5% required)
  49.4% new key
```

- **The share varies with the seed,** so a minimum close to the usual share fails at random. Half of it is safe with 1,000 cases.
- Only cases that reach the claim count. Discarded ones do not, and neither do those where the left side of a `⇒` is false.
- An exhaustive check needs just one such case, whatever `atLeast` says.
- It does not work for the sequences of `equivalent` and `runs`, which have no variable to write a condition on, or in `ensuring`.

### Known issues

A search stops at the first counterexample, so a bug that you already know hides the others. `knownIssue` skips it:

```swift
@Test func storingKeepsTheNumber() throws {
    try check(∀(.int, { x in
        knownIssue("#12: large numbers are rounded", when: x.magnitude > 1 << 53) {
            storedAndRead(x) ≡ x
        }
    }))
}
```

- **A case is skipped if the claim fails and the condition holds.** Any other failure is a counterexample, and shrinking does
  not turn it into the known one. Another bug that meets the condition is skipped too, so keep the condition narrow.
- **If the issue does not appear, the check fails.** The report says whether cases met the condition but none failed, so that
  the bug may be fixed, or whether no case met it. For a rare bug, `isIntermittent: true` lets the check pass.
- Skipped cases count as discards, and the report says how many there were.
- It belongs in the body of a ∀ or ∃. For a step of `equivalent` or `runs`, use `when`.

## Every case up to a bound

`check` normally draws random cases. With `exhaustively`, it tries all of them, up to a limit on the size:

```swift
@Test func reversingTwiceChangesNothing() throws {
    try check(∀(lists, { xs in Array(xs.reversed().reversed()) ≡ xs }), exhaustively: Bound(length: 4, values: 5))
}
```

This works for every property, also with `equivalent` and `⊨`.

- **`length`** limits arrays and the steps of `equivalent` and `runs`.
- **`values`** is how many values `.int` and `.int(in:)` take, the simplest first: 0, -1, 1, -2, …
- Everything else is tried in full: each operation, and each alternative of `element(of:)`, `oneOf` and `bool`.

| Result | Verdict of a ∀ | Test |
| --- | --- | --- |
| No counterexample, and the bound left nothing out | `proved` | passes |
| No counterexample up to the bound, but there are larger cases | `notRefuted` | passes |
| A counterexample. It has the fewest steps or elements possible, and is the simplest of those | `refuted` | fails |
| Stopped at the limit of 1,000,000 cases (`Bound(length:values:cases:)`) | none | fails as *incomplete* |

The number of cases grows fast: 20 different steps give 160,000 sequences of length 4. So use few keys and
values, written out with `element(of:)`. Such a check says nothing about others: a bug that shows only with a key above 2³² cannot be found with `[0, 1]`. Random and exhaustive checks complement each other.

## Generators

`.int`, `.int(in:)`, `.bool`, `.element(of:)`, `.array(of:count:)`, `.set(of:count:)`, `.steps(from:count:_:)` and `.oneOf(…)` are built in, and `map`
and `flatMap` combine them:

```swift
let lists = Gen.array(of: .int)
// Few keys, so that they collide. Two draws from `.int` are almost never equal.
let keys = Gen.int(in: 0...9)
let dictionaries = Gen.array(of: keys).map { keys in
    Dictionary(keys.map { ($0, $0) }, uniquingKeysWith: { $1 })
}
```

**Make values collide where the property needs it.** With a bug in `readOverWrite` that shows only for `j == k`, `keys`
found it in 20 of 20 runs. Drawing the keys from `.int` missed it in 13 of 20.

`oneOf` takes weights, to make some alternatives more common: `.oneOf((3, .int(in: 0...7)), (1, .int))`.

A custom generator draws numbers from a `Source`, with 0 for the simplest choice. An exhaustive check tries every number
up to the one you give, so use `.int` for large ranges. Throw `Discard()` to reject a case.

```swift
Gen { source in
    let digits = try source.choose(upTo: 9)
    return "even: \(digits * 2)"
}
```

`Gen.steps` makes steps that depend on the state so far, such as a program that is built by running it. The closure changes
the state and returns a step, or nil if that step is not possible:

```swift
let programs = Gen.steps(from: [0, 0], count: 1...8) { registers, source -> String? in
    let register = Int(try source.choose(upTo: 1))
    guard registers[register] < 3 else { return nil }
    registers[register] += 1
    return "increment \(register)"
}
```

A value `run` of it has `run.steps`, and `run.state` after the last of them. Prefer it to a loop of your own:
shrinking can then remove and replace whole steps. If the first state is random too, call
`Gen.steps(from: start) { … }.run(&source)` in a generator.

**Definitions, and later parts that refer to them,** such as functions and the program that calls them, shrink well like this:

```swift
/// Each function has some work, and calls earlier functions.
struct Function { let work: Int, calls: [Int] }

let functions = Gen.steps(from: 0, count: 1...6) { index, source -> Function? in
    let work = Int(try source.choose(upTo: 9))
    // How far back each called function is.
    let back = try Gen.array(of: .int(in: 1...5), count: 0...2).run(&source)
    defer { index += 1 }
    return Function(work: work, calls: back.map { index - $0 }.filter { $0 >= 0 })
}

/// The functions, and the ones that the main program calls.
let programs = Gen { source in
    let functions = try functions.run(&source).steps
    let calls = Gen.array(of: .element(of: functions.indices.reversed()), count: 1...4)
    return (functions: functions, main: try calls.run(&source))
}
```

- Make the definitions with `Gen.steps` or `.array`, not with a number of them followed by a loop. After such a number, a
  definition can only be removed together with a change in another place.
- Draw everything that belongs to a definition in its own step, not later.
- Draw the same numbers wherever the definition stands. Here the first function draws calls too, and then drops them.
- Refer to a definition by how far back it is. Then removing an earlier one changes nothing.

The library records these numbers. It shrinks the recording and runs the generator again, so every generator shrinks,
and shrunk values keep the generator's invariants.

## Running

```swift
try check(property)                                  // 1,000 cases, random seed
try check(property, seed: 42, cases: 100_000)        // repeat a run, or run longer
try check(property, shrinkLimit: 200_000)            // shrink for longer, if a report says it stopped early
try check(property, shrinkFor: .seconds(60))         // shrink for a minute at most
try check(property, replaying: [1, 1, 1, 0, 0])      // only the counterexample from a report
try check(property, exhaustively: Bound(length: 4, values: 3))   // every case up to a bound
try check(cases: 200, parallel: 4) { property }      // four cases at a time
```

`check` throws, which ends the test. If it passes, it returns [a report](#what-the-cases-cover) that you can print. `expect`, from `PropertyExpectations`, takes the same arguments, but records an issue at
its line and goes on.

- **Search order.** Neighbouring quantifiers of the same kind share samples: ∀x ∀y tries 1,000 pairs. Alternating
  sampled ones start a new search for each value, so ∀x ∃y can cost 1,000 × 1,000 evaluations, and ∃x ∀y up to 1,000 × 11,000.
- **Shrinking** prefers fewer steps and elements, then shorter recordings, then smaller numbers. It also tries to remove any
  two steps, and to replace two by one. It still stops at a local minimum: with ten bugs
  planted in the Patricia tree, 13 of 10,000 reports had one or two steps more than the fewest possible.
  It runs the property at most 20,000 times. If it needs more, the report says that it stopped at `shrinkLimit`, which you
  can raise. `shrinkFor` also limits the time, but then the same seed can give a larger counterexample on a slower machine.
  When a check has taken 5 seconds and is still shrinking, it prints the smallest counterexample so far.
  An inconclusive result is not shrunk, since it is not a counterexample. An exhaustive check does not need to shrink.
- **A seed** repeats a run only with the same version of the library.

### Longer runs without editing the tests

```sh
PROPERTY_TESTING_SEED=4 PROPERTY_TESTING_CASES=40000 swift test --filter readOverWrite
PROPERTY_TESTING_SHRINK_LIMIT=100 swift test         # for a quick look at a slow test
```

- These variables win over `seed`, `cases` and `shrinkLimit` in the test. The report shows both values, so a failure can be repeated.
- With `replaying`, and in an exhaustive check, they have no effect.
- A value that is not a valid number fails the check. An empty one counts as not set.
- Use `--filter`: the number holds for every search, so a sampled ∀x ∃y can take 40,000 × 40,000 evaluations.

### Slow cases in parallel

If one case takes long, for example since it runs a program, let several threads share the cases:

```swift
try check(cases: 200, parallel: 4) {
    let compiler = try Compiler(directory: temporaryDirectory())   // one for each thread
    return ∀(programs, { program in try compiler.output(of: program) ≡ interpret(program) })
}
```

- **The report is the same** for any number of threads, so a seed from a parallel run also repeats it on one thread. This holds
  if no case depends on those before it.
- The closure makes the property, once on every thread. What it creates is not shared between threads, and need not be
  `Sendable`. What it uses from outside must be.
- It returns before the first case runs. Clean up in a `deinit`, not in a `defer`.
- With 4 threads on 4 cores, cases that each run a program took a quarter of the time. For cases of a few microseconds, one
  thread is faster.
- Shrinking uses one thread. A search in a collection, such as ∀(0..<100, …), gets no faster, and an exhaustive check has no
  `parallel`.

### Your own text for a value

If the description of a type is too long for a report, or says too little, give it another one in your tests:

```swift
extension Route: CustomReportStringConvertible {
    var reportDescription: String { "route to \(target)" }
}
```

Reports use it wherever they show such a value, also inside arrays, sets, dictionaries, optionals and tuples, but not inside
other types. `description` stays as it is.

## Swift pitfalls

- **Traps end the process.** An index out of range, an overflow or a forced `nil` cannot be caught, so there is no
  report. Pass a fixed `seed` to find the case again, and use `when` for operations that are not always allowed.
- **Generate values, not objects.** A report describes the values after the body has run, so a mutated class
  instance shows its final state.
- **Generators must depend only on their source.** `Int.random(in:)`, or the order of a `Set` or `Dictionary`,
  which differs between processes, breaks replay. In a query, sort before you compare.
- **A live copy hides in-place mutation.** `isKnownUniquelyReferenced` is false while a copy exists. `equivalent` keeps none
  until a snapshot, so both paths of copy-on-write run. `runs` keeps every state, so there the in-place path never does.
- **Shared generators can be global `let`s,** because `Gen` is `Sendable`. Closures passed to `map` can then only
  capture `Sendable` values. `Property` and `Runs` are not `Sendable`: use a computed `var` or a function.

## Other libraries

Swift has several property-testing libraries. This is what their public pages said in late 2026; we have not
benchmarked them.

| Library | Consider it if you want |
| --- | --- |
| [Exhaust](https://github.com/nesevis/exhaust) | concurrency testing, coverage-guided fuzzing, and tests of state machines. Needs Swift 6.4. |
| [swift-property-based](https://github.com/x-sheep/swift-property-based) | properties of single values in Swift Testing, on many platforms. Needs Swift 6.2 for full support. |
| [SwiftCheck](https://github.com/typelift/SwiftCheck) | the long-established one, close to Haskell's QuickCheck. Its last release, 0.12.0, is from 2019. |
| [PropertyTestingKit](https://github.com/doordash-oss/PropertyTestingKit) | coverage-guided fuzzing on macOS 26 or iOS 26. |
| [swift-test-kit](https://github.com/swift-developer-tools/swift-test-kit) | a broad toolkit: async tests, statistics about the inputs, performance tests, detailed diffs, and stateful tests against a model. Needs Swift 6.3. |
| [SwiftQC](https://github.com/Aristide021/SwiftQC) | tests of stateful and parallel code, with generators from swift-gen. |

Choose this one to check a data structure or a state machine closely. It compares a type with a simple model after
every step, checks old copies without extra code, can try [every case up to a bound](#every-case-up-to-a-bound), and
[says how far to trust a pass](#what-a-result-means). It runs on Swift 6.0 and has no dependencies.

## Layout

| Path | Contents |
| --- | --- |
| `Sources/PropertyTesting` | The library. Read `Symbols`, `Verdict` and `Evaluator` first. |
| `Sources/PropertyTemporal` | Temporal logic: `□ ◇ ○ ⊨`, `until`, `atom`, `step`, `runs` and `trace`. |
| `Sources/PropertyExpectations` | `expect`, the only part that imports Testing. |
| `docs` | The website. `scripts/build-api-reference.sh` adds the API reference, which is built from the comments in `Sources`. |
| `Examples/Site`, `Examples/RingQueue`, `Examples/RingQueueTests` | The examples on the website, and a test that it shows what they really do. |
| `Examples/Properties`, `Examples/Temporal` | The examples above, run as tests. |
| `Examples/PatriciaTree`, `Examples/PatriciaTreeTests` | A larger example: a persistent Patricia tree against `Dictionary`, and ten planted bugs that the test must find. |

## License

[MIT](LICENSE)
