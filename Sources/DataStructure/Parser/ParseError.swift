// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// The default failure of parsers and printers: what would have been accepted, and, when parsing,
/// where.
///
/// A `Semigroup`, so a choice combines the failures of its branches: when parsing, the one that got
/// further wins, and at the same position their expectations are merged, as Parsec does. A printer
/// fails on a value, not at a place in the output (it only appends, and can't see what's there), so
/// its failures have no position and choice merges their expectations. Turn it into your own error
/// type with `mapError`.
public struct ParseError<Position: Comparable & Sendable>: Error, Equatable {
    /// Where parsing failed; `nil` for a printing failure.
    public let position: Position?
    /// What would have been accepted, in the order the alternatives were tried.
    public let expected: [String]

    /// A parsing failure at `position`.
    /// - Parameters:
    ///   - position: Where the failure happened.
    ///   - expected: What would have been accepted there.
    public init(at position: Position, expected: [String] = []) {
        self.position = position
        self.expected = expected
    }

    /// A failure with no position: a value a printer can't print.
    /// - Parameter expected: What would have been accepted.
    public init(expected: [String]) {
        position = nil
        self.expected = expected
    }

    fileprivate init(position: Position?, expected: [String]) {
        self.position = position
        self.expected = expected
    }
}

extension ParseError: Semigroup {
    /// The failure that got further (a positioned one over one without); at the same position, or with
    /// neither positioned, both expectations without duplicates.
    /// - Parameters:
    ///   - lhs: The failure of the first branch.
    ///   - rhs: The failure of the second branch.
    /// - Returns: The combined failure.
    public static func combine(_ lhs: ParseError, _ rhs: ParseError) -> ParseError {
        switch (lhs.position, rhs.position) {
        case let (left?, right?) where left != right:
            return left > right ? lhs : rhs

        case (.some, .none):
            return lhs

        case (.none, .some):
            return rhs

        case (.some, .some),
             (.none, .none):
            let merged = rhs.expected.reduce(into: lhs.expected) { acc, label in
                if !acc.contains(label) { acc.append(label) }
            }
            return ParseError(position: lhs.position, expected: merged)
        }
    }
}
