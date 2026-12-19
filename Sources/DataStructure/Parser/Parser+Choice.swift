// SPDX-License-Identifier: Apache-2.0
import CoreFP

// MARK: - Choice (Parsec)

public extension Parser {
    /// Choice: runs `lhs`; if it failed **without consuming input**, runs `rhs`. A failure that
    /// consumed input is final (call ``attempt()`` on the left side to backtrack). When both fail
    /// without consuming, the right failure wins; with a `Semigroup` error the two are combined.
    /// (<|>) :: Parser a -> Parser a -> Parser a
    /// - Parameters:
    ///   - lhs: The first choice.
    ///   - rhs: The fallback, built only when needed (so grammars can be recursive).
    /// - Returns: The parser trying both.
    static func alt(_ lhs: Parser, _ rhs: @autoclosure @escaping @Sendable () -> Parser) -> Parser {
        choice(lhs, rhs) { _, right in right }
    }

    /// Tries each parser in order, as a chain of ``alt(_:_:)``.
    /// choice :: [Parser a] -> Parser a
    /// - Parameters:
    ///   - first: The first choice.
    ///   - rest: The remaining choices, in order.
    /// - Returns: The parser trying every choice.
    static func oneOf(_ first: Parser, _ rest: Parser...) -> Parser {
        rest.reduce(first) { acc, next in alt(acc, next) }
    }

    /// Runs the parser; on failure, puts the input back as it was, so the failure consumed nothing
    /// and a surrounding ``alt(_:_:)`` can try its next branch. Parsec's `try`.
    /// try :: Parser a -> Parser a
    func attempt() -> Parser {
        Parser { input in
            let saved = input
            let result = parse(&input)
            if case .failure = result { input = saved }
            return result
        }
    }

    /// Runs the parser and, on success, puts the input back: the value without the consumption.
    /// lookAhead :: Parser a -> Parser a
    func lookAhead() -> Parser {
        Parser { input in
            let saved = input
            let result = parse(&input)
            if case .success = result { input = saved }
            return result
        }
    }

    /// `nil` when the parser fails without consuming input; its failure when it consumed some.
    /// optionMaybe :: Parser a -> Parser (Maybe a)
    func optional() -> Parser<Input, E, A?> {
        Parser<Input, E, A?> { input in
            let start = input.startIndex
            return switch parse(&input) {
            case let .success(value):
                .success(value)

            case .failure where input.startIndex == start:
                .success(nil)

            case let .failure(error):
                .failure(error)
            }
        }
    }

    /// The Parsec choice, with `merge` deciding the failure when both sides fail without consuming.
    internal static func choice(
        _ lhs: Parser,
        _ rhs: @escaping @Sendable () -> Parser,
        merge: @escaping @Sendable (E, E) -> E
    ) -> Parser {
        Parser { input in
            let saved = input
            let left = lhs.parse(&input)
            guard case let .failure(leftError) = left, input.startIndex == saved.startIndex else { return left }
            input = saved
            let right = rhs().parse(&input)
            return switch right {
            case let .failure(rightError) where input.startIndex == saved.startIndex:
                .failure(merge(leftError, rightError))

            case .success,
                 .failure:
                right
            }
        }
    }
}

public extension Parser where E: Semigroup {
    /// Choice, as ``Parser/alt(_:_:)``, combining the two failures with `<>` when both sides fail
    /// without consuming input (with ``ParseError``, the expectations of both branches).
    /// (<|>) :: Parser a -> Parser a -> Parser a
    static func alt(_ lhs: Parser, _ rhs: @autoclosure @escaping @Sendable () -> Parser) -> Parser {
        choice(lhs, rhs, merge: E.combine)
    }

    /// Tries each parser in order, combining the failures of the branches that consumed nothing.
    /// choice :: [Parser a] -> Parser a
    static func oneOf(_ first: Parser, _ rest: Parser...) -> Parser {
        rest.reduce(first) { acc, next in alt(acc, next) }
    }
}

// MARK: - Repetition

public extension Parser {
    /// Zero or more, as many as possible. Stops at the first failure that consumed nothing, or at a
    /// success that consumed nothing (to avoid looping forever); a failure that consumed input fails
    /// the whole parser.
    /// many :: Parser a -> Parser [a]
    func many() -> Parser<Input, E, [A]> {
        Parser<Input, E, [A]> { input in
            var values: [A] = []
            while true {
                let saved = input
                switch parse(&input) {
                case let .success(value):
                    values.append(value)
                    if input.startIndex == saved.startIndex { return .success(values) }

                case let .failure(error):
                    guard input.startIndex == saved.startIndex else { return .failure(error) }
                    input = saved
                    return .success(values)
                }
            }
        }
    }

    /// One or more, as many as possible.
    /// some :: Parser a -> Parser [a]
    func some() -> Parser<Input, E, [A]> {
        zipWith(many()) { [$0] + $1 }
    }

    /// Exactly `count` in a row.
    /// count :: Int -> Parser a -> Parser [a]
    func count(_ count: Int) -> Parser<Input, E, [A]> {
        Parser<Input, E, [A]> { input in
            var values: [A] = []
            values.reserveCapacity(Swift.max(count, 0))
            for _ in 0 ..< Swift.max(count, 0) {
                switch parse(&input) {
                case let .success(value):
                    values.append(value)

                case let .failure(error):
                    return .failure(error)
                }
            }
            return .success(values)
        }
    }

    /// One or more, separated by `separator`.
    /// sepBy1 :: Parser a -> Parser sep -> Parser [a]
    func sepBy1<Sep: Sendable>(_ separator: Parser<Input, E, Sep>) -> Parser<Input, E, [A]> {
        zipWith(separator.seqRight(self).many()) { [$0] + $1 }
    }

    /// Zero or more, separated by `separator`.
    /// sepBy :: Parser a -> Parser sep -> Parser [a]
    func sepBy<Sep: Sendable>(_ separator: Parser<Input, E, Sep>) -> Parser<Input, E, [A]> {
        sepBy1(separator).optional().map { $0 ?? [] }
    }

    /// `parser` between `open` and `close`, keeping its value.
    /// between :: Parser open -> Parser close -> Parser a -> Parser a
    func between<Open: Sendable, Close: Sendable>(
        _ open: Parser<Input, E, Open>,
        _ close: Parser<Input, E, Close>
    ) -> Parser {
        open.seqRight(self).seqLeft(close)
    }

    /// One or more values joined by left-associative operators: `1 - 2 - 3` is `(1 - 2) - 3`.
    /// The way to parse left-recursive grammars, which a parser can't express directly.
    /// chainl1 :: Parser a -> Parser (a -> a -> a) -> Parser a
    func chainl1(_ operation: Parser<Input, E, @Sendable (A, A) -> A>) -> Parser {
        flatMap { first in
            operation.zip(self).many().map { pairs in
                pairs.reduce(first) { acc, pair in pair.0(acc, pair.1) }
            }
        }
    }

    /// One or more values joined by right-associative operators: `2 ^ 3 ^ 2` is `2 ^ (3 ^ 2)`.
    /// chainr1 :: Parser a -> Parser (a -> a -> a) -> Parser a
    func chainr1(_ operation: Parser<Input, E, @Sendable (A, A) -> A>) -> Parser {
        flatMap { first in
            operation.flatMap { op in chainr1(operation).map { op(first, $0) } }
                .optional()
                .map { $0 ?? first }
        }
    }
}
