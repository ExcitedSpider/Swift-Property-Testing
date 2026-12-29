# Changes

## 0.6.0

Existing tests compile as before. Seeds from 0.5.0 lead to the same cases, except inside nested searches, such as the inner one of
∀x ∃y. A failure can shrink to another counterexample.
**Some recordings from 0.5.0 no longer fit:** those of `.array(of:count:)` and `.set(of:count:)` with a smallest size above 0,
or that reach the largest size. Run the seed again to get a new one.

New:

- `check(parallel: 4) { property }` and `expect(parallel: 4) { property }` run several cases at the same time. The report is the
  same for any number of threads.
- `check` and `expect` take `shrinkFor:`, how long shrinking may take, such as `.seconds(60)`. There is no limit by default.
- The environment variable `PROPERTY_TESTING_SHRINK_LIMIT` wins over `shrinkLimit` in the tests.
- A check that has taken 5 seconds and is still shrinking prints the smallest counterexample so far.
- The README shows how to generate definitions and later parts that refer to them, so that unused ones disappear.

Changed:

- The seed of a search inside a case comes from the number of the case, not from the cases before it.
- Shrinking first tries to remove whole elements and steps. It can also remove one that others are counted from, by lowering the
  later numbers.
- Elements can be removed from an array or a set that has a smallest or largest size without disturbing what is drawn after it.

## 0.5.0

Existing tests compile as before. Seeds and recordings from 0.4.0 lead to the same cases, but a failure can shrink to another
counterexample.

New:

- `check` and `expect` take `shrinkLimit:`, how many times shrinking may run the property. The default is 20,000, as before.
- `.covering("same key", j == k, atLeast: 0.05)` on a claim counts the cases where a condition holds, and fails the check if they
  are too few. `check` now returns a report to print, with these shares and the number of discards.
- `knownIssue("#12", when: …) { claim }` skips a known bug and keeps searching. The check fails once the bug no longer appears.
- The environment variables `PROPERTY_TESTING_SEED` and `PROPERTY_TESTING_CASES` win over the seed and the number of cases in the
  tests.
- A type that conforms to `CustomReportStringConvertible` has its own text in reports.
- `Gen.steps(from:count:_:)` makes steps that depend on the state so far. Shrinking can remove and replace them whole, unlike
  the steps of a hand-written loop.

Changed:

- Shrinking takes far fewer runs, so it reaches the limit less often. It no longer tries a case twice, and it lowers all numbers
  before it looks for steps to remove again. On ten bugs planted in the Patricia tree, it takes less than half the runs.
- When shrinking stops early, the report names `shrinkLimit`.
- Reports show a long text with several lines as lines, not with `\n` in it.

## 0.4.0

Existing tests compile as before, and seeds and recordings from 0.3.0 lead to the same cases.

New:

- `trace(states, isComplete:) ⊨ p` checks a run that you recorded, such as the events of a loop that runs by itself.
- `□(step { before, after in … })` and `◇(step { … })` compare a state with the one after it.

Changed:

- When `◇` or `until` fails, the report shows the last states of the run, with equal neighbours on one line.

## 0.3.0

Existing tests compile as before, and seeds and recordings from 0.2.0 lead to the same cases.

New:

- `from:` picks the first argument of an `operation` or a `query` from the state of the trusted model, such as a key that is
  there. It also works in `runs`.
- `ensuring:` checks the result of an `operation` or a `combination` with a rule, instead of comparing it.
- `combination` takes up to two generated arguments, as `operation` does.
- `Gen.oneOf` takes weights, `Gen.set(of:count:)` makes sets, and `query` takes `by:` to compare results that are not
  `Equatable`.

Changed:

- Reports show sets and dictionaries in a fixed order.

## 0.2.0

**Seeds and recordings from 0.1.0 lead to other cases.** Nothing in the way that properties are written has changed, so
existing tests compile as before.

New:

- `combination` gets any of the snapshots, not only the latest. The current version is also exchanged with any of them, so
  two old versions can meet. Reports name the copy: `merge(snapshot 1)`, or `merge(itself)` when there is none yet.
- `if`, `if`/`else`, `switch` and `for` work in the blocks of `equivalent` and `runs`.
- `weight:` makes an `operation` or `combination` more likely. An exhaustive check still tries each sequence once.

Changed:

- Shrinking puts fewer steps first, also when the numbers get larger. It now tries to remove any two steps, and to replace
  two by one. Over 1,000 seeds for each of ten bugs planted in the Patricia tree, 11 reports in 10,000 have more steps
  than needed, down from 110. That takes 16% more runs of the property on average.
- A block without operations fails the check with `NothingToDo`. Before, it ended the process.
- An exhaustive check of `equivalent` has more cases, since there are more copies to choose from: 17% more for the
  README's queue with up to 7 steps, and 0.1% more for the Patricia tree with up to 4.
- Bugs that only need the latest copy can take more random cases to find: 24 instead of 17 on average for the most
  affected of the ten.

## 0.1.0

The first version.
