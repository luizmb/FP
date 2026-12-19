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
    @inlinable
    public var expected: [String] {
        switch labels {
        case .none:
            []

        case let .one(label):
            [label]

        case let .many(labels):
            labels
        }
    }

    /// The expectations, stored so that the common failure (one label, or none) allocates nothing:
    /// failures are the common path of a parser (every branch that doesn't match, the end of every
    /// `many`).
    @usableFromInline
    let labels: Labels

    @usableFromInline
    enum Labels: Sendable {
        case none
        case one(String)
        case many([String])

        @inlinable
        init(_ labels: [String]) {
            switch labels.count {
            case 0:
                self = .none

            case 1:
                self = .one(labels[0])

            default:
                self = .many(labels)
            }
        }
    }

    /// A parsing failure at `position`.
    /// - Parameters:
    ///   - position: Where the failure happened.
    ///   - expected: What would have been accepted there.
    @inlinable
    public init(at position: Position, expected: [String] = []) {
        self.position = position
        labels = Labels(expected)
    }

    /// A failure with no position: a value a printer can't print.
    /// - Parameter expected: What would have been accepted.
    @inlinable
    public init(expected: [String]) {
        position = nil
        labels = Labels(expected)
    }

    /// A parsing failure at `position` expecting one thing, without building an array.
    @inlinable
    init(at position: Position, label: String) {
        self.position = position
        labels = .one(label)
    }

    /// A failure with no position expecting one thing, without building an array.
    @inlinable
    init(label: String) {
        position = nil
        labels = .one(label)
    }

    @inlinable
    init(position: Position?, labels: Labels) {
        self.position = position
        self.labels = labels
    }

    @inlinable
    public static func == (lhs: ParseError, rhs: ParseError) -> Bool {
        lhs.position == rhs.position && lhs.expected == rhs.expected
    }
}

extension ParseError: Semigroup {
    @inlinable
    public static func combine(_ lhs: ParseError, _ rhs: ParseError) -> ParseError {
        switch (lhs.position, rhs.position) {
        case let (left?, right?) where left != right:
            left > right ? lhs : rhs

        case (.some, .none):
            lhs

        case (.none, .some):
            rhs

        case (.some, .some),
             (.none, .none):
            ParseError(position: lhs.position, labels: merged(lhs.labels, rhs.labels))
        }
    }

    /// The union of two expectation lists, in order, without duplicates; allocates only when both
    /// sides add something new.
    @inlinable
    static func merged(_ lhs: Labels, _ rhs: Labels) -> Labels {
        switch (lhs, rhs) {
        case (_, .none):
            return lhs

        case (.none, _):
            return rhs

        case let (.one(left), .one(right)):
            return left == right ? lhs : .many([left, right])

        default:
            let right = ParseError(position: nil, labels: rhs).expected
            let left = ParseError(position: nil, labels: lhs).expected
            return .many(right.reduce(into: left) { acc, label in
                if !acc.contains(label) { acc.append(label) }
            })
        }
    }
}
