// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// A parser: reads a prefix of `Input`, producing an `A` or failing with an `E`.
///
/// `Parser` wraps ``StatefulTResult``: the state is the input not yet consumed, so a parser is
/// `(inout Input) -> Result<A, E>`. `rawValue` reaches the whole stack API (`get`, `put`,
/// `catchError`, …). `Parser` is its own type, not an alias, because its choice differs from the
/// stack's: ``alt(_:_:)`` follows Parsec, trying the right side only when the left one failed
/// **without consuming input**. ``attempt()`` turns a consuming failure into a non-consuming one,
/// which is how a parser backtracks.
///
/// `Input` is any collection that is its own slice: `Substring`, `Substring.UTF8View`,
/// `ArraySlice<UInt8>`, `ArraySlice<String>` (URL path segments), …
///
/// ```swift
/// typealias P<A: Sendable> = Parser<Substring, ParseError<String.Index>, A>
/// let digit = P<Character>.satisfy("digit", \.isNumber)
/// let number = digit.some().map { Int(String($0)) ?? 0 }
/// number.run("42 apples")   // (.success(42), rest: " apples")
/// ```
public struct Parser<Input: Collection & Sendable, E: Error, A: Sendable>: Sendable
where Input.SubSequence == Input {
    /// The underlying stack.
    public let rawValue: StatefulTResult<Input, E, A>

    /// Wraps a stack as a parser.
    /// - Parameter rawValue: The stack.
    @inlinable
    public init(rawValue: StatefulTResult<Input, E, A>) {
        self.rawValue = rawValue
    }

    /// Wraps a stack as a parser.
    /// - Parameter stack: The stack.
    @inlinable
    public init(_ stack: StatefulTResult<Input, E, A>) {
        rawValue = stack
    }

    /// Builds a parser from a function that consumes the input in place.
    /// - Parameter parse: Reads from the input, advancing it past what it consumed.
    @inlinable
    public init(_ parse: @escaping @Sendable (inout Input) -> Result<A, E>) {
        rawValue = StatefulTResult(parse)
    }

    /// A parser built only when it runs, so a grammar can refer to itself: `expression` can contain
    /// `Parser.lazy { expression() }` anywhere, where building it directly would recurse forever.
    /// - Parameter build: Builds the parser, each time it runs.
    /// - Returns: The deferred parser.
    @inlinable
    public static func lazy(_ build: @escaping @Sendable () -> Parser) -> Parser {
        Parser { input in build().parse(&input) }
    }

    /// Runs the parser on `input` in place, advancing it past what was consumed.
    /// - Parameter input: The input; on return, what's left of it.
    /// - Returns: The parsed value or the failure.
    @inlinable
    public func parse(_ input: inout Input) -> Result<A, E> {
        rawValue.rawValue.runInPlace(&input)
    }

    /// Runs the parser on `input`.
    /// - Parameter input: The input.
    /// - Returns: The parsed value or the failure, and what's left of the input.
    @inlinable
    public func run(_ input: Input) -> (result: Result<A, E>, rest: Input) {
        let (result, rest) = rawValue.run(input)
        return (result, rest)
    }
}

// MARK: - Functor, Applicative, Monad

public extension Parser {
    /// Transforms the parsed value.
    /// fmap :: (a -> b) -> Parser a -> Parser b
    /// - Parameter fn: Transforms the value.
    /// - Returns: The parser producing the transformed value.
    @inlinable
    func map<B: Sendable>(_ fn: @escaping @Sendable (A) -> B) -> Parser<Input, E, B> {
        Parser<Input, E, B> { input in parse(&input).map(fn) }
    }

    /// Curried, point-free form of ``map(_:)``.
    /// fmap :: (a -> b) -> Parser a -> Parser b
    @inlinable
    static func fmap<B: Sendable>(
        _ fn: @escaping @Sendable (A) -> B
    ) -> @Sendable (Parser<Input, E, A>) -> Parser<Input, E, B> {
        { $0.map(fn) }
    }

    /// Succeeds with `value`, consuming nothing.
    /// pure :: a -> Parser a
    @inlinable
    static func pure(_ value: A) -> Parser {
        // `_` is the inout input, and `const` can't take an inout argument.
        // swiftlint:disable:next closure_ignoring_args
        Parser { _ in .success(value) }
    }

    /// Runs the function parser, then the value parser, and applies one to the other.
    /// (<*>) :: Parser (a -> b) -> Parser a -> Parser b
    @inlinable
    static func apply<A0: Sendable>(
        _ ff: Parser<Input, E, @Sendable (A0) -> A>,
        _ fa: Parser<Input, E, A0>
    ) -> Parser {
        Parser { input in
            ff.parse(&input).flatMap { fn in fa.parse(&input).map(fn) }
        }
    }

    /// Runs two parsers in order and combines their values.
    /// liftA2 :: (a -> b -> c) -> Parser a -> Parser b -> Parser c
    @inlinable
    static func liftA2<A1: Sendable, A2: Sendable>(
        _ fn: @escaping @Sendable (A1, A2) -> A
    ) -> @Sendable (Parser<Input, E, A1>, Parser<Input, E, A2>) -> Parser {
        { lhs, rhs in lhs.zipWith(rhs, fn) }
    }

    /// Runs `self`, then `other`, keeping `other`'s value.
    /// (*>) :: Parser a -> Parser b -> Parser b
    @inlinable
    func seqRight<B: Sendable>(_ other: Parser<Input, E, B>) -> Parser<Input, E, B> {
        Parser<Input, E, B> { input in
            // swiftlint:disable:next closure_ignoring_args
            parse(&input).flatMap { _ in other.parse(&input) } // runs `other` only after `self` succeeded; `const` would run it eagerly
        }
    }

    /// Runs `self`, then `other`, keeping `self`'s value.
    /// (<*) :: Parser a -> Parser b -> Parser a
    @inlinable
    func seqLeft<B: Sendable>(_ other: Parser<Input, E, B>) -> Parser {
        Parser { input in parse(&input).flatMap { value in other.parse(&input).map(const(value)) } }
    }

    /// Runs `self`, then the parser built from its value.
    /// (>>=) :: Parser a -> (a -> Parser b) -> Parser b
    @inlinable
    func flatMap<B: Sendable>(_ fn: @escaping @Sendable (A) -> Parser<Input, E, B>) -> Parser<Input, E, B> {
        Parser<Input, E, B> { input in parse(&input).flatMap { fn($0).parse(&input) } }
    }

    /// Curried, point-free form of ``flatMap(_:)``.
    /// (=<<) :: (a -> Parser b) -> Parser a -> Parser b
    @inlinable
    static func bind<B: Sendable>(
        _ fn: @escaping @Sendable (A) -> Parser<Input, E, B>
    ) -> @Sendable (Parser) -> Parser<Input, E, B> {
        { $0.flatMap(fn) }
    }

    /// Kleisli composition, left to right.
    /// (>=>) :: (a0 -> Parser a) -> (a -> Parser b) -> a0 -> Parser b
    @inlinable
    static func kleisli<A0, B: Sendable>(
        _ fn1: @escaping @Sendable (A0) -> Parser,
        _ fn2: @escaping @Sendable (A) -> Parser<Input, E, B>
    ) -> @Sendable (A0) -> Parser<Input, E, B> {
        { fn1($0).flatMap(fn2) }
    }

    /// Kleisli composition, right to left.
    /// (<=<) :: (a -> Parser b) -> (a0 -> Parser a) -> a0 -> Parser b
    @inlinable
    static func kleisliBack<A0, B: Sendable>(
        _ fn2: @escaping @Sendable (A) -> Parser<Input, E, B>,
        _ fn1: @escaping @Sendable (A0) -> Parser
    ) -> @Sendable (A0) -> Parser<Input, E, B> {
        kleisli(fn1, fn2)
    }

    /// Runs two parsers in order and pairs their values.
    /// - Parameter other: The second parser.
    /// - Returns: The parser producing both values.
    @inlinable
    func zip<B: Sendable>(_ other: Parser<Input, E, B>) -> Parser<Input, E, (A, B)> {
        zipWith(other) { ($0, $1) }
    }

    /// Runs two parsers in order and combines their values with `fn`.
    /// - Parameters:
    ///   - other: The second parser.
    ///   - fn: Combines the two values.
    /// - Returns: The parser producing the combined value.
    @inlinable
    func zipWith<B: Sendable, C: Sendable>(
        _ other: Parser<Input, E, B>,
        _ fn: @escaping @Sendable (A, B) -> C
    ) -> Parser<Input, E, C> {
        Parser<Input, E, C> { input in
            parse(&input).flatMap { first in other.parse(&input).map { fn(first, $0) } }
        }
    }

    /// Runs any number of parsers in order and collects their values in a tuple.
    /// - Parameters:
    ///   - first: The first parser.
    ///   - second: The second parser.
    ///   - additional: The remaining parsers.
    /// - Returns: The parser producing every value, stopping at the first failure.
    @inlinable
    static func zip<A1: Sendable, A2: Sendable, each Ax: Sendable>(
        _ first: Parser<Input, E, A1>,
        _ second: Parser<Input, E, A2>,
        _ additional: repeat Parser<Input, E, each Ax>
    ) -> Parser where A == (A1, A2, repeat each Ax) {
        Parser { input in
            // swiftlint:disable:next throws_instead_result
            func step<T>(_ parser: Parser<Input, E, T>) throws(E) -> T { // typed throws stops at the first failure; Result at the boundary
                try parser.parse(&input).get()
            }
            do throws(E) {
                return try .success((step(first), step(second), repeat step(each additional)))
            } catch {
                return .failure(error)
            }
        }
    }
}

// MARK: - Errors

public extension Parser {
    /// Fails with `error`, consuming nothing.
    /// throwError :: e -> Parser a
    @inlinable
    static func throwError(_ error: E) -> Parser {
        // `_` is the inout input, and `const` can't take an inout argument.
        // swiftlint:disable:next closure_ignoring_args
        Parser { _ in .failure(error) }
    }

    /// Recovers from any failure (consuming or not) with the parser built from the error. Prefer
    /// ``alt(_:_:)`` for choice; this is the low-level form.
    /// catchError :: Parser a -> (e -> Parser a) -> Parser a
    @inlinable
    func catchError(_ handler: @escaping @Sendable (E) -> Parser) -> Parser {
        Parser { input in
            parse(&input).flatMapError { handler($0).parse(&input) }
        }
    }

    /// Transforms the failure, leaving the value and the consumption alone.
    /// withExceptT :: (e -> e') -> Parser e a -> Parser e' a
    @inlinable
    func mapError<E2: Error>(_ fn: @escaping @Sendable (E) -> E2) -> Parser<Input, E2, A> {
        Parser<Input, E2, A> { input in parse(&input).mapError(fn) }
    }
}
