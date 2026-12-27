
/// Collects the elements in the braces of `equivalent` and `runs`.
@resultBuilder
public enum Steps<Step> {
    public static func buildExpression(_ step: Step) -> [Step] { [step] }
    public static func buildBlock(_ steps: [Step]...) -> [Step] { steps.flatMap { $0 } }
    public static func buildOptional(_ steps: [Step]?) -> [Step] { steps ?? [] }
    public static func buildEither(first steps: [Step]) -> [Step] { steps }
    public static func buildEither(second steps: [Step]) -> [Step] { steps }
    public static func buildArray(_ steps: [[Step]]) -> [Step] { steps.flatMap { $0 } }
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

/// Decides which steps of one sequence are run, and remembers it for the report.
///
/// A condition is judged just before its step, in every run. So a sequence that was
/// shrunk or replayed cannot run an operation that is not allowed either.
package final class StepLog {
    private let descriptions: [() -> String]
    private var skipped: Set<Int> = []
    /// A closing step is run several times, and can stop being allowed.
    private var started: Set<Int> = []
    private var held: [Operation: Bool] = [:]

    package init(_ descriptions: [() -> String]) { self.descriptions = descriptions }

    /// Whether to run the step at `position`. `condition` is nil if it has none.
    package func allows(_ position: Int, operation index: Int, _ name: String, condition: Bool?) -> Bool {
        guard let condition else { return true }
        held.merge([Operation(index: index, name: name): condition]) { $0 || $1 }
        if condition { started.insert(position) } else if !started.contains(position) { skipped.insert(position) }
        return condition
    }

    package func conditions(_ formula: Formula) -> Formula { held.isEmpty ? formula : .conditions(held, formula) }

    package var description: String {
        descriptions.isEmpty ? "no steps" : descriptions.enumerated().map { position, step in
            skipped.contains(position) ? "\(step()) skipped" : step()
        }.joined(separator: "; ")
    }
}
