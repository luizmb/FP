// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// The default parse failure: where it happened and what would have been accepted there.
///
/// A `Semigroup`, so a ``Parser`` choice combines the failures of its branches: the one that got
/// further wins, and at the same position their expectations are merged, as Parsec does. The
/// primitives (``Parser/satisfy(_:_:)``, ``Parser/literal(_:)``, ``Parser/end``, …) fail with it;
/// turn it into your own error type with ``Parser/mapError(_:)``.
public struct ParseError<Position: Comparable & Sendable>: Error, Equatable {
    /// Where the failure happened.
    public let position: Position
    /// What would have been accepted there, in the order the alternatives were tried.
    public let expected: [String]

    /// A failure at `position`.
    /// - Parameters:
    ///   - position: Where the failure happened.
    ///   - expected: What would have been accepted there.
    public init(at position: Position, expected: [String] = []) {
        self.position = position
        self.expected = expected
    }
}

extension ParseError: Semigroup {
    /// The failure that got further; at the same position, both expectations, without duplicates.
    /// - Parameters:
    ///   - lhs: The failure of the first branch.
    ///   - rhs: The failure of the second branch.
    /// - Returns: The combined failure.
    public static func combine(_ lhs: ParseError, _ rhs: ParseError) -> ParseError {
        if lhs.position != rhs.position { return lhs.position > rhs.position ? lhs : rhs }
        let merged = rhs.expected.reduce(into: lhs.expected) { acc, label in
            if !acc.contains(label) { acc.append(label) }
        }
        return ParseError(at: lhs.position, expected: merged)
    }
}
