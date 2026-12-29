import PropertyTesting
import Testing

/// Like `check`, but records an issue at the calling line and lets the test go on.
public func expect(
    _ property: some Proposition, seed: UInt64? = nil, cases: Int = 1_000, shrinkLimit: Int = 20_000,
    shrinkFor: Duration? = nil, replaying recording: [UInt64]? = nil, sourceLocation: SourceLocation = #_sourceLocation
) {
    record(sourceLocation) {
        try check(
            property, seed: seed, cases: cases, shrinkLimit: shrinkLimit, shrinkFor: shrinkFor, replaying: recording)
    }
}

/// Like `check(seed:cases:shrinkLimit:shrinkFor:parallel:_:)`, but records an issue and lets the test go on.
public func expect<P: Proposition>(
    seed: UInt64? = nil, cases: Int = 1_000, shrinkLimit: Int = 20_000, shrinkFor: Duration? = nil,
    parallel threads: Int, sourceLocation: SourceLocation = #_sourceLocation, _ property: @escaping @Sendable () throws -> P
) {
    record(sourceLocation) {
        try check(
            seed: seed, cases: cases, shrinkLimit: shrinkLimit, shrinkFor: shrinkFor, parallel: threads, property)
    }
}

/// Like `check(_:exhaustively:)`, but records an issue and lets the test go on.
public func expect(
    _ property: some Proposition, exhaustively bound: Bound, sourceLocation: SourceLocation = #_sourceLocation
) {
    record(sourceLocation) { try check(property, exhaustively: bound) }
}

private func record(_ sourceLocation: SourceLocation, _ check: () throws -> Void) {
    do {
        try check()
    } catch {
        Issue.record("\(error)", sourceLocation: sourceLocation)
    }
}
