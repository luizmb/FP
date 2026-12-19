// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// Primitives fail with ``ParseError`` at the position where they looked.
public extension Parser where Input.Index: Sendable, E == ParseError<Input.Index> {
    /// Always fails, consuming nothing: the identity of ``alt(_:_:)``.
    /// empty :: Parser a
    @inlinable
    static var empty: Parser {
        Parser { input in .failure(ParseError(at: input.startIndex)) }
    }

    /// Fails with an expectation, consuming nothing.
    /// - Parameter label: What was expected.
    /// - Returns: The failing parser.
    @inlinable
    static func fail(expected label: String) -> Parser {
        Parser { input in .failure(ParseError(at: input.startIndex, label: label)) }
    }

    /// Names what this parser expects. When it fails without consuming input, its expectations become
    /// `label`, so errors read as "expected number" rather than listing every digit. Parsec's `<?>`.
    /// - Parameter label: What the parser expects.
    /// - Returns: The labelled parser.
    @inlinable
    func expecting(_ label: String) -> Parser {
        Parser { input in
            let start = input.startIndex
            return parse(&input).mapError { error in
                input.startIndex == start ? ParseError(at: start, label: label) : error
            }
        }
    }

    /// Runs the parser and requires that it consumed the whole input.
    /// - Parameter input: The input.
    /// - Returns: The parsed value, or the failure (including "expected end of input").
    @inlinable
    func parseAll(_ input: Input) -> Result<A, E> {
        seqLeft(Parser<Input, E, Void>.end).run(input).result
    }

    /// Runs the parser on exactly the next `count` elements, and requires that it consumes all of
    /// them. Fails if fewer than `count` remain.
    /// - Parameter count: How many elements to give the parser.
    /// - Returns: The confined parser; on success the input advances by `count`.
    @inlinable
    func isolate(_ count: Int) -> Parser {
        Parser { input in
            guard let end = input.index(input.startIndex, offsetBy: count, limitedBy: input.endIndex) else {
                return .failure(ParseError(at: input.startIndex, expected: ["\(count) elements"]))
            }
            var isolated = input[input.startIndex ..< end]
            return parse(&isolated).flatMap { value in
                guard isolated.isEmpty else {
                    return .failure(ParseError(at: isolated.startIndex, expected: ["end of isolated input"]))
                }
                input = input[end...]
                return .success(value)
            }
        }
    }
}

public extension Parser where Input.Index: Sendable, E == ParseError<Input.Index>, A == Void {
    /// Succeeds only at the end of the input.
    /// eof :: Parser ()
    @inlinable
    static var end: Parser {
        Parser { input in
            input.isEmpty ? .success(()) : .failure(ParseError(at: input.startIndex, expected: ["end of input"]))
        }
    }

    /// Succeeds, consuming nothing, when `parser` fails here; fails, consuming nothing, when it
    /// succeeds.
    /// notFollowedBy :: Parser b -> Parser ()
    /// - Parameters:
    ///   - parser: What must not come next.
    ///   - label: What's expected instead, for the failure.
    /// - Returns: The negative lookahead.
    @inlinable
    static func notFollowedBy<B: Sendable>(_ parser: Parser<Input, E, B>, label: String = "something else") -> Parser {
        Parser { input in
            var probe = input
            return switch parser.parse(&probe) {
            case .success:
                .failure(ParseError(at: input.startIndex, label: label))

            case .failure:
                .success(())
            }
        }
    }
}

public extension Parser where Input.Index: Sendable, E == ParseError<Input.Index>, Input.Element: Equatable, A == Void {
    /// Matches `expected` exactly. On a mismatch it consumes nothing.
    /// string :: [t] -> Parser ()
    /// - Parameter expected: The elements to match, e.g. `"GET"` or `[0xCA, 0xFE]`.
    /// - Returns: The parser matching them.
    @inlinable
    static func literal(_ expected: Input) -> Parser {
        let label = String(describing: expected)
        return Parser { input in
            guard input.starts(with: expected) else {
                return .failure(ParseError(at: input.startIndex, label: label))
            }
            input = input.dropFirst(expected.count)
            return .success(())
        }
    }
}

public extension Parser where Input.Index: Sendable, E == ParseError<Input.Index>, Input.Element: Sendable, A == Input.Element {
    /// Any one element. Fails only at the end of the input.
    /// anyToken :: Parser t
    @inlinable
    static var token: Parser {
        satisfy("any element", const(true))
    }

    /// One element that satisfies `predicate`. On a mismatch it consumes nothing.
    /// satisfy :: (t -> Bool) -> Parser t
    /// - Parameters:
    ///   - label: What's expected, for the failure.
    ///   - predicate: Accepts the element.
    /// - Returns: The parser for one such element.
    @inlinable
    static func satisfy(_ label: String, _ predicate: @escaping @Sendable (Input.Element) -> Bool) -> Parser {
        Parser { input in
            guard let first = input.first, predicate(first) else {
                return .failure(ParseError(at: input.startIndex, label: label))
            }
            input = input.dropFirst()
            return .success(first)
        }
    }
}

public extension Parser where Input.Index: Sendable, E == ParseError<Input.Index>, A == Input {
    /// The longest prefix whose elements satisfy `predicate`; possibly empty, so it never fails.
    /// takeWhile :: (t -> Bool) -> Parser [t]
    @inlinable
    static func prefix(while predicate: @escaping @Sendable (Input.Element) -> Bool) -> Parser {
        Parser { input in
            let taken = input.prefix(while: predicate)
            input = input[taken.endIndex...]
            return .success(taken)
        }
    }

    /// Exactly the next `count` elements. Fails, consuming nothing, if fewer remain.
    /// take :: Int -> Parser [t]
    @inlinable
    static func prefix(_ count: Int) -> Parser {
        Parser { input in
            guard let end = input.index(input.startIndex, offsetBy: count, limitedBy: input.endIndex) else {
                return .failure(ParseError(at: input.startIndex, expected: ["\(count) elements"]))
            }
            let taken = input[input.startIndex ..< end]
            input = input[end...]
            return .success(taken)
        }
    }

    /// Everything that's left. Never fails.
    /// takeRest :: Parser [t]
    @inlinable
    static var rest: Parser {
        Parser { input in
            let taken = input
            input = input[input.endIndex...]
            return .success(taken)
        }
    }
}
