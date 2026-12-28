/// Generates values of `T` from the choices of a ``Source``.
///
/// Throw ``Discard`` to reject a case. `run` must depend on nothing but its source, or replay breaks.
///
/// Sendable, since Swift 6 rejects a shared constant that is not.
public struct Gen<T>: Sendable {
    /// Makes a value from the choices of a source.
    public let run: @Sendable (inout Source) throws -> T

    /// A generator that draws its choices from a ``Source``.
    public init(_ run: @escaping @Sendable (inout Source) throws -> T) { self.run = run }

    /// Applies a function to each generated value.
    public func map<U>(_ transform: @escaping @Sendable (T) throws -> U) -> Gen<U> {
        Gen<U> { try transform(run(&$0)) }
    }

    /// Uses each generated value to choose the next generator.
    public func flatMap<U>(_ next: @escaping @Sendable (T) throws -> Gen<U>) -> Gen<U> {
        Gen<U> { try next(run(&$0)).run(&$0) }
    }

    /// Any of the generators, equally often. Shrinks towards the first.
    public static func oneOf(_ first: Gen<T>, _ others: Gen<T>...) -> Gen<T> {
        let all = [first] + others
        return Gen { try all[Int($0.choose(upTo: UInt64(all.count - 1)))].run(&$0) }
    }

    /// Any of the generators, each as often as the number before it says, relative to
    /// the others. Shrinks towards the first.
    public static func oneOf(_ first: (Int, Gen<T>), _ others: (Int, Gen<T>)...) -> Gen<T> {
        let (weights, all) = (([first] + others).map(\.0), ([first] + others).map(\.1))
        precondition(weights.allSatisfy { $0 > 0 }, "a weight must be at least 1")
        return Gen { try all[$0.choose(weights: weights)].run(&$0) }
    }

    /// Any of the values, equally often. Shrinks towards the first.
    public static func element(of values: [T]) -> Gen<T> where T: Sendable {
        precondition(!values.isEmpty, "element(of:) needs at least one value")
        return Gen { try values[Int($0.choose(upTo: UInt64(values.count - 1)))] }
    }

    /// An array whose length is in `count`. Shrinks by removing elements.
    public static func array<E>(of element: Gen<E>, count: ClosedRange<Int> = 0...100) -> Gen<[E]> where T == [E] {
        precondition(count.lowerBound >= 0)
        return Gen { source in
            var result: [E] = []
            // One choice before each optional element, not the length up front:
            // removing an element then removes one block of the recording.
            while result.count < count.upperBound {
                let start = source.recording.count
                if result.count >= count.lowerBound, try !source.chooseToContinue(after: result.count, outOf: 10) { break }
                result.append(try element.run(&source))
                source.markElement(from: start)
            }
            return result
        }
    }

    /// Steps that depend on the state so far, such as the instructions of a program that is
    /// built by running it. Gives the steps and the state after them.
    ///
    /// ```swift
    /// let programs = Gen.steps(from: [0, 0]) { registers, source -> String? in
    ///     let register = Int(try source.choose(upTo: 1))
    ///     // This step is only possible in some states.
    ///     guard registers[register] < 3 else { return nil }
    ///     registers[register] += 1
    ///     return "increment \(register)"
    /// }
    /// ```
    ///
    /// Shrinks by removing steps, which a loop written by hand does less well: the library
    /// cannot see where its steps begin and end.
    ///
    /// - Parameters:
    ///   - initial: The state before the first step.
    ///   - count: How many steps are tried. Those that return nil count too, so there can be fewer.
    ///   - next: Makes a step and changes the state. Return nil if the step is not possible: it is then
    ///     left out, and the state stays as it was.
    public static func steps<State: Sendable, Step>(
        from initial: State, count: ClosedRange<Int> = 0...100,
        _ next: @escaping @Sendable (inout State, inout Source) throws -> Step?
    ) -> Gen<(steps: [Step], state: State)> where T == (steps: [Step], state: State) {
        precondition(count.lowerBound >= 0)
        return Gen { source in
            var steps: [Step] = []
            var state = initial
            var tried = 0
            while true {
                let start = source.recording.count
                guard try source.chooseToContinue(after: tried, in: count) else { break }
                var changed = state
                if let step = try next(&changed, &source) {
                    steps.append(step)
                    state = changed
                }
                source.markElement(from: start)
                tried += 1
            }
            return (steps, state)
        }
    }

    /// A set whose size is in `count`. Shrinks by removing elements. If the elements
    /// have too few values for the smallest size, the case is discarded.
    public static func set<E: Hashable & Sendable>(of element: Gen<E>, count: ClosedRange<Int> = 0...100) -> Gen<Set<E>> where T == Set<E> {
        precondition(count.lowerBound >= 0)
        return Gen { source in
            var result: Set<E> = []
            var duplicates = 0
            while result.count < count.upperBound {
                let start = source.recording.count
                if result.count >= count.lowerBound, try !source.chooseToContinue(after: result.count, outOf: 10) { break }
                let isNew = result.insert(try element.run(&source)).inserted
                source.markElement(from: start)
                if isNew { continue }
                duplicates += 1
                // An exhaustive check gets the same set without the duplicate.
                if source.isExhaustive || duplicates == 100 { throw Discard() }
            }
            return result
        }
    }
}

extension Gen where T == Bool {
    /// Shrinks towards false.
    public static var bool: Gen<Bool> { Gen { try $0.choose(upTo: 1) == 1 } }
}

extension Gen where T == Int {
    /// Any `Int`, of every magnitude. Two of these are rarely equal: use
    /// `int(in:)` with a small range where values should collide.
    public static var int: Gen<Int> { int(in: .min ... .max) }

    /// An `Int` in `range`. Shrinks towards the one nearest 0. Ranges of up to 256
    /// values are uniform; larger ones prefer values that are simple or extreme.
    public static func int(in range: ClosedRange<Int>) -> Gen<Int> {
        let span = UInt64(bitPattern: Int64(range.upperBound)) &- UInt64(bitPattern: Int64(range.lowerBound))
        return Gen { source in
            return simplest(try source.chooseNumber(upTo: span), in: range)
        }
    }

    /// The `choice`-th simplest number in `range`: by distance from 0, with -n before n.
    static func simplest(_ choice: UInt64, in range: ClosedRange<Int>) -> Int {
        // Wrapping arithmetic, because the distances do not fit in Int.
        let offset = Int(truncatingIfNeeded: choice)
        if range.lowerBound >= 0 { return range.lowerBound &+ offset }
        if range.upperBound <= 0 { return range.upperBound &- offset }
        let bothSides = min(range.lowerBound.magnitude, range.upperBound.magnitude)
        if choice <= 2 * UInt64(bothSides) {
            let distance = Int(truncatingIfNeeded: (choice + choice % 2) / 2)
            return choice % 2 == 1 ? 0 &- distance : distance
        }
        let distance = Int(truncatingIfNeeded: choice - UInt64(bothSides))
        return range.lowerBound.magnitude > range.upperBound.magnitude ? 0 &- distance : distance
    }
}
