// Runs the cases of a check on several threads. Every thread evaluates its own copy of the formula, and they
// share out the cases of each outermost search. Reports do not depend on the number of threads.

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#endif

/// Like ``check(_:seed:cases:shrinkLimit:shrinkFor:replaying:)``, but runs the cases on several threads. Use it when a
/// single case is slow, such as one that runs a program.
///
///     try check(cases: 200, parallel: 4) {
///         let compiler = try Compiler(directory: temporaryDirectory())
///         return ∀(programs, { program in try compiler.output(of: program) ≡ interpret(program) })
///     }
///
/// The report is the same for any number of threads, if no case depends on those before it.
///
/// - Parameters:
///   - seed: Repeats an earlier run. Random by default, and always in the report.
///   - cases: How many samples each search tries.
///   - shrinkLimit: How many times shrinking may run the property. Shrinking uses one thread.
///   - shrinkFor: How long shrinking may take, if there is a limit.
///   - threads: How many cases run at the same time. More than the number of processor cores rarely helps.
///   - property: Makes the property. It is called once on every thread, so what it makes is not shared, and
///     need not be Sendable. It must give the same property each time. It returns before the first case runs, so
///     clean up in a `deinit`, not in a `defer`.
@discardableResult
public func check<P: Proposition>(
    seed: UInt64? = nil, cases: Int = 1_000, shrinkLimit: Int = 20_000, shrinkFor: Duration? = nil,
    parallel threads: Int, _ property: @escaping @Sendable () throws -> P
) throws -> CheckReport {
    let settings = try Settings(
        seed: seed, cases: cases, shrinkLimit: shrinkLimit, environment: environmentVariable)
    var report = try examine(
        seed: settings.seed, cases: settings.cases, shrinkLimit: settings.shrinkLimit, shrinkFor: shrinkFor,
        parallel: threads, property)
    if let note = settings.note { report.notes.insert(note, at: 0) }
    if !report.passes { throw PropertyFailure(report: report) }
    return CheckReport(report: report)
}

package func examine<P: Proposition>(
    seed: UInt64? = nil, cases: Int = 1_000, shrinkLimit: Int = 20_000, shrinkFor: Duration? = nil,
    parallel threads: Int, announceAfter patience: Duration = .seconds(5), announce: (String) -> Void = printNow,
    _ property: @escaping @Sendable () throws -> P
) throws -> Report {
    precondition(threads > 0, "a check needs at least one thread")
    precondition(cases > 0, "a check without cases would pass vacuously")
    precondition(shrinkLimit >= 0, "shrinkLimit cannot be negative")
    precondition(shrinkFor.map { $0 >= .zero } ?? true, "shrinkFor cannot be negative")
    let start = ContinuousClock.now
    let seed = seed ?? .random(in: .min ... .max)
    let size = Thread.isAvailable ? threads : 1
    let team = Team(size: size)

    /// Makes the thread's own formula and evaluator. Nil if that failed on any thread.
    @Sendable func prepare() -> (Formula, Evaluator)? {
        let made = Result { try property().asProperty.formula }
        guard team.isReady(made), case .success(let formula) = made else { return nil }
        return (formula, Evaluator(seed: seed, cases: cases, team: team))
    }
    let others = (1..<size).map { _ in
        // Its verdict is that of this thread too.
        Thread { if let (formula, evaluator) = prepare() { _ = try? evaluator.evaluate(formula) } }
    }
    func finish() throws {
        team.stop()
        others.forEach { $0.join() }
        if let error = team.error { throw error }
    }
    guard let (formula, evaluator) = prepare() else {
        try finish()
        preconditionFailure("a thread failed without an error")
    }
    return try examine(
        formula, evaluator, seed: seed, shrinkLimit: shrinkLimit, shrinkFor: shrinkFor, replaying: nil,
        startedAt: start, announceAfter: patience, announce: announce, afterSearch: finish)
}

/// What the cases of a search counted.
struct Tally {
    var cases = 0
    var discards = 0
    /// Whether each `==>` and each finite ∀ was ever exercised, by place in the formula.
    var exercised: [UInt64: Bool] = [:]
    /// Whether the condition of each operation ever held, by place in the formula.
    var conditions: [UInt64: [Requirement: Bool]] = [:]
    /// What `covering` counted, by place in the formula. Only for cases that were not discarded.
    var coverage: [UInt64: Coverage] = [:]
    /// What `knownIssue` counted, by place in the formula. A skipped case counts, although it is discarded.
    var knownIssues: [UInt64: KnownIssueCount] = [:]

    /// Adds what later cases counted.
    mutating func add(_ later: Tally) {
        cases += later.cases
        discards += later.discards
        exercised.merge(later.exercised) { $0 || $1 }
        conditions.merge(later.conditions) { $0.merging($1) { $0 || $1 } }
        for (place, count) in later.coverage.sorted(by: { $0.value.order < $1.value.order }) {
            let order = coverage.count
            coverage[place, default: Coverage(order: order)].add(count)
        }
        for (place, count) in later.knownIssues.sorted(by: { $0.value.order < $1.value.order }) {
            if knownIssues[place] == nil {
                knownIssues[place] = KnownIssueCount(
                    order: knownIssues.count, name: count.name, isIntermittent: count.isIntermittent)
            }
            knownIssues[place]!.skipped += count.skipped
            knownIssues[place]!.passed += count.passed
        }
    }
}

/// The closure of a parallel check gave different properties on different threads.
struct DifferentProperties: Error, CustomStringConvertible {
    var description: String { "DifferentProperties: the closure of a parallel check must give the same property each time" }
}

/// Another thread has finished the check.
private struct Stopped: Error {}

/// Threads that evaluate equal formulas, and share out the cases of each outermost search.
///
/// The cases are counted in the order of their numbers, as if one thread had run them. So the threads all get
/// the same result, and go on with the formula in the same way.
final class Team: @unchecked Sendable {
    /// What ends a search early. The evidence is text, since closures cannot go to another thread.
    enum Decision { case found(Verdict, isVacuous: Bool, evidence: [String]), threw(any Error) }
    enum Outcome { case passed, discarded, decided(Decision) }
    struct Case {
        let outcome: Outcome
        let tally: Tally
        /// With the refuter's choices.
        let refuter: Source
    }

    struct Search {
        enum End { case exhausted, gaveUp, decided(Decision) }

        let place: UInt64
        let wanted: Int
        /// The number of the next case to hand out.
        fileprivate var next = 0
        /// Cases up to here are in `tally`. Later ones wait until those before them have finished.
        private var counted = 0
        private var waiting: [Int: Case] = [:]
        private var waitingDiscards = 0
        private var hasDecision = false

        private(set) var tried = 0
        private(set) var tally = Tally()
        /// The one of the last case that counts.
        private(set) var refuter = Source(replaying: [])
        private(set) var end: End?

        init(place: UInt64, wanted: Int) { (self.place, self.wanted) = (place, wanted) }

        /// How many more cases are surely needed, unless one that is still running decides the search.
        fileprivate var needed: Int { hasDecision ? 0 : wanted - tried - (next - counted) + waitingDiscards }

        fileprivate mutating func add(_ number: Int, _ result: Case) {
            waiting[number] = result
            switch result.outcome {
            case .passed: break
            case .discarded: waitingDiscards += 1
            case .decided: hasDecision = true
            }
            while end == nil, let result = waiting.removeValue(forKey: counted) { count(result) }
        }

        private mutating func count(_ result: Case) {
            counted += 1
            tally.add(result.tally)
            refuter = result.refuter
            if case .discarded = result.outcome {
                waitingDiscards -= 1
                tally.discards += 1
                if Evaluator.isTooMany(discards: counted - tried, wanted: wanted) { end = .gaveUp }
                return
            }
            tried += 1
            tally.cases += 1
            if case .decided(let decision) = result.outcome { end = .decided(decision) }
            else if tried == wanted { end = .exhausted }
        }
    }

    private let size: Int
    private let lock = Lock()
    private var searches: [Search] = []
    private var missing: Int
    private var isStopped = false
    private var failure: (any Error)?

    init(size: Int) { (self.size, missing) = (size, size) }

    /// Why the check has no result, if so.
    var error: (any Error)? { lock.withLock { failure } }

    /// Waits until every thread has its formula. False if one of them failed.
    func isReady(_ made: Result<Formula, any Error>) -> Bool {
        lock.withLock {
            missing -= 1
            if case .failure(let error) = made { failure = failure ?? error }
            lock.wakeAll()
            while missing > 0 { lock.wait() }
            return failure == nil
        }
    }

    /// Lets the other threads end after the cases that they are running.
    func stop() {
        lock.withLock {
            isStopped = true
            lock.wakeAll()
        }
    }

    /// Runs cases of a search until it has ended. `index` counts the outermost searches of the formula.
    func search(_ index: Int, place: UInt64, wanted: Int, run: (Int) -> Case) throws -> Search {
        // Fast cases are taken many at once, or the threads would mostly wait for each other.
        var batch = 1
        while let numbers = try take(upTo: batch, from: index, place: place, wanted: wanted) {
            let start = ContinuousClock.now
            var results: [Case] = []
            for number in numbers {
                results.append(run(number))
                // Later cases do not count.
                if case .decided = results.last!.outcome { break }
            }
            if ContinuousClock.now - start < .milliseconds(1) { batch = min(batch * 2, 1_024) }
            lock.withLock {
                for (number, result) in zip(numbers, results) { searches[index].add(number, result) }
                lock.wakeAll()
            }
        }
        return lock.withLock { searches[index] }
    }

    /// The numbers of the cases to run next. Nil if the search has ended.
    private func take(upTo batch: Int, from index: Int, place: UInt64, wanted: Int) throws -> Range<Int>? {
        try lock.withLock {
            if searches.count == index { searches.append(Search(place: place, wanted: wanted)) }
            guard searches[index].place == place, searches[index].wanted == wanted else {
                failure = failure ?? DifferentProperties()
                throw DifferentProperties()
            }
            while true {
                if isStopped { throw Stopped() }
                if searches[index].end != nil { return nil }
                let needed = searches[index].needed
                if needed > 0 {
                    let first = searches[index].next
                    searches[index].next += min(batch, max(1, needed / (2 * size)))
                    return first..<searches[index].next
                }
                lock.wait()
            }
        }
    }
}

#if canImport(Darwin) || canImport(Glibc) || canImport(Musl) || canImport(Android)
/// A mutex with a condition. The standard library's `Mutex` needs macOS 15.
package final class Lock: @unchecked Sendable {
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
    private let condition = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
    package init() {
        pthread_mutex_init(mutex, nil)
        pthread_cond_init(condition, nil)
    }
    deinit {
        pthread_cond_destroy(condition)
        pthread_mutex_destroy(mutex)
        condition.deallocate()
        mutex.deallocate()
    }
    package func withLock<R>(_ body: () throws -> R) rethrows -> R {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return try body()
    }
    package func wait() { pthread_cond_wait(condition, mutex) }
    package func wakeAll() { pthread_cond_broadcast(condition) }
}

/// A thread with the stack size of a main thread, since generators can be recursive.
private final class Thread {
    static let isAvailable = true

    private final class Body {
        let run: @Sendable () -> Void
        init(_ run: @escaping @Sendable () -> Void) { self.run = run }
    }

    #if canImport(Darwin)
    private var thread: pthread_t?
    #else
    private var thread = pthread_t()
    #endif

    init(_ run: @escaping @Sendable () -> Void) {
        var attributes = pthread_attr_t()
        pthread_attr_init(&attributes)
        pthread_attr_setstacksize(&attributes, 8 << 20)
        defer { pthread_attr_destroy(&attributes) }
        let body = Unmanaged.passRetained(Body(run)).toOpaque()
        let status = pthread_create(&thread, &attributes, { raw in
            let raw: UnsafeMutableRawPointer? = raw  // Not optional on Darwin.
            Unmanaged<Body>.fromOpaque(raw!).takeRetainedValue().run()
            return nil
        }, body)
        precondition(status == 0, "cannot start a thread")
    }
    func join() {
        #if canImport(Darwin)
        pthread_join(thread!, nil)
        #else
        pthread_join(thread, nil)
        #endif
    }
}
#else
/// Without POSIX threads, a parallel check uses only the thread that called it. Its report is the same.
package final class Lock: Sendable {
    package init() {}
    package func withLock<R>(_ body: () throws -> R) rethrows -> R { try body() }
    package func wait() { preconditionFailure("there is no other thread to wait for") }
    package func wakeAll() {}
}

private final class Thread {
    static let isAvailable = false
    init(_ run: @escaping @Sendable () -> Void) {}
    func join() {}
}
#endif
