
/// Collects the elements in the braces of `equivalent` and `runs`.
@resultBuilder
public enum Steps<Step> {
    /// One element.
    public static func buildExpression(_ step: Step) -> [Step] { [step] }
    /// Elements one after another.
    public static func buildBlock(_ steps: [Step]...) -> [Step] { steps.flatMap { $0 } }
    /// An `if` without `else`.
    public static func buildOptional(_ steps: [Step]?) -> [Step] { steps ?? [] }
    /// A branch of `if` and `else`, or of `switch`.
    public static func buildEither(first steps: [Step]) -> [Step] { steps }
    /// A branch of `if` and `else`, or of `switch`.
    public static func buildEither(second steps: [Step]) -> [Step] { steps }
    /// A `for` loop.
    public static func buildArray(_ steps: [[Step]]) -> [Step] { steps.flatMap { $0 } }
    /// An `if #available`.
    public static func buildLimitedAvailability(_ steps: [Step]) -> [Step] { steps }
}

/// The braces of `equivalent` or `runs` gave no operation, for example since the
/// condition of an `if` was false.
package struct NothingToDo: Error, CustomStringConvertible {
    package init() {}
    package var description: String { "NothingToDo: there is no operation to run" }
}

/// A sequence of random length, with a choice before each element so that
/// removing an element removes one block of the recording.
package func drawSequence<T>(upTo limit: Int, from source: inout Source, _ draw: (inout Source) throws -> T) throws -> [T] {
    var result: [T] = []
    while result.count < limit {
        let start = source.recording.count
        guard try source.chooseToContinue(after: result.count, outOf: 20) else { return result }
        result.append(try draw(&source))
        source.markElement(from: start)
    }
    source.markIncomplete()
    return result
}

/// The argument of a step. It is drawn with the sequence, or picked from the state just
/// before the step is run.
package struct Argument<State, K> {
    package let draw: (inout Source) throws -> DrawnArgument<State, K>
}

package final class DrawnArgument<State, K> {
    package private(set) var value: K?
    private let pick: ((State) throws -> K?)?
    private let text: (K) -> String
    private var isPicked = false

    init(_ value: K?, pick: ((State) throws -> K?)? = nil, text: @escaping (K) -> String) {
        (self.value, self.pick, self.text) = (value, pick, text)
    }

    /// Picks the argument if necessary, and says whether the step can be run with it.
    package func permission(in state: State, when condition: ((State, K) throws -> Bool)?) throws -> Permission {
        if let pick { (value, isPicked) = (try pick(state), true) }
        guard let value else { return Permission(hasCandidate: false) }
        return Permission(hasCandidate: pick == nil ? nil : true, condition: try condition?(state, value))
    }

    package var description: String { value.map(text) ?? (isPicked ? "none" : "?") }
}

/// Whether a step can be run. nil is for a requirement that it does not have.
package struct Permission {
    var hasCandidate: Bool?
    var condition: Bool?
    package init(hasCandidate: Bool? = nil, condition: Bool? = nil) {
        (self.hasCandidate, self.condition) = (hasCandidate, condition)
    }
}

extension Argument {
    package static func none() -> Argument where K == Void {
        Argument { _ in DrawnArgument(()) { _ in "" } }
    }
    package static func generated(_ k: Gen<K>) -> Argument {
        Argument { DrawnArgument(try k.run(&$0)) { describe($0) } }
    }
    package static func generated<K1, K2>(_ k: Gen<K1>, _ v: Gen<K2>) -> Argument where K == (K1, K2) {
        Argument { DrawnArgument((try k.run(&$0), try v.run(&$0))) { describe($0.0, $0.1) } }
    }
    package static func picked<C: Sequence>(_ candidates: @escaping (State) throws -> C) -> Argument where C.Element == K {
        Argument { DrawnArgument(nil, pick: try pick(from: candidates, &$0)) { describe($0) } }
    }
    package static func picked<C: Sequence, V>(
        _ candidates: @escaping (State) throws -> C, _ v: Gen<V>
    ) -> Argument where K == (C.Element, V) {
        Argument { source in
            let pick = try pick(from: candidates, &source)
            let v = try v.run(&source)
            return DrawnArgument(nil, pick: { state in try pick(state).map { ($0, v) } }) { describe($0.0, $0.1) }
        }
    }
}

private func pick<State, C: Sequence>(
    from candidates: @escaping (State) throws -> C, _ source: inout Source
) throws -> (State) throws -> C.Element? {
    let index = try source.chooseCandidate()
    // An exhaustive check must not try one candidate under several numbers.
    let wrapsAround = !source.isExhaustive
    return { state in
        let all = try inFixedOrder(candidates(state))
        if all.isEmpty || !wrapsAround && index >= all.count { return nil }
        return all[index % all.count]
    }
}

/// The values of `from:` have no order that is the same in every process.
struct NoFixedOrder: Error, CustomStringConvertible {
    let type: Any.Type
    var description: String { "NoFixedOrder: `from:` must give an array, since the elements of \(type) cannot be sorted" }
}

/// Sorted if possible, since the order of a set or dictionary differs between processes.
/// Other elements must come in an array, whose order is up to the user.
private func inFixedOrder<C: Sequence>(_ candidates: C) throws -> [C.Element] {
    func sorted<T: Comparable>(_: T.Type) -> [C.Element] { (Array(candidates) as! [T]).sorted() as! [C.Element] }
    if let type = C.Element.self as? any Comparable.Type { return sorted(type) }
    guard let array = candidates as? [C.Element] else { throw NoFixedOrder(type: C.self) }
    return array
}

/// Decides which steps of one sequence are run, and remembers it for the report.
///
/// Permission is given just before a step, in every run. So a sequence that was
/// shrunk or replayed cannot run an operation that is not allowed either.
package final class StepLog {
    private let descriptions: [() -> String]
    private var skipped: Set<Int> = []
    /// A closing step is run several times, and can stop being allowed.
    private var started: Set<Int> = []
    private var met: [Requirement: Bool] = [:]

    package init(_ descriptions: [() -> String]) { self.descriptions = descriptions }

    private func note(_ kind: Requirement.Kind, of name: String, _ index: Int, _ isMet: Bool?) {
        guard let isMet else { return }
        met.merge([Requirement(index: index, name: name, kind: kind): isMet]) { $0 || $1 }
    }

    /// Whether to run the step at `position`.
    package func allows(_ position: Int, operation index: Int, _ name: String, _ permission: Permission) -> Bool {
        note(.candidate, of: name, index, permission.hasCandidate)
        note(.condition, of: name, index, permission.condition)
        let isAllowed = permission.hasCandidate != false && permission.condition != false
        if isAllowed { started.insert(position) } else if !started.contains(position) { skipped.insert(position) }
        return isAllowed
    }

    /// Whether the left side of each `==>` in the rule of an operation held.
    func notePremises(_ premises: [UInt64: Bool], operation index: Int, _ name: String) {
        for (place, isMet) in premises { note(.premise(place), of: name, index, isMet) }
    }

    package func conditions(_ formula: Formula) -> Formula { met.isEmpty ? formula : .conditions(met, formula) }

    package var description: String {
        descriptions.isEmpty ? "no steps" : descriptions.enumerated().map { position, step in
            skipped.contains(position) ? "\(step()) skipped" : step()
        }.joined(separator: "; ")
    }
}
