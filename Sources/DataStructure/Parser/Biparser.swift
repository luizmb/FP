// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// One description of a format that both parses and prints (Xia, Orchard and Wang, "Composing
/// bidirectional programs monadically").
///
/// A biparser has two value types: `U`, what the printer consumes, and `V`, what both directions
/// produce. It's a functor and a monad in `V` (``map(_:)``, ``flatMap(_:)``), and contravariant in
/// `U` (``comap(_:)``), which together describe fields whose value decides what follows:
///
/// ```swift
/// // A length byte, then that many bytes: one description, both directions.
/// typealias Bytes<A: Sendable> = Codec<ArraySlice<UInt8>, ParseError<Int>, A>
/// let lengthPrefixed = Bytes<UInt8>.next
///     .comap { (bytes: ArraySlice<UInt8>) in
///         UInt8(exactly: bytes.count).map(Result.success)
///             ?? .failure(ParseError(at: 0, expected: ["at most 255 bytes"]))
///     }
///     .flatMap { count in Bytes<ArraySlice<UInt8>>.prefix(Int(count)) }
/// lengthPrefixed.print([0xCA, 0xFE])   // .success([2, 0xCA, 0xFE])
/// ```
///
/// The aligned case, `U == V`, is ``Codec``: Rendel and Ostermann's invertible syntax. Its values
/// are mapped through ``PartialIso``s, paired with ``zip(_:)``, and chosen between with
/// ``alt(_:_:)``.
///
/// The printer appends to the output in place. A failure while printing is reported at the
/// output's end, the position where printing stopped.
public struct Biparser<Input: RangeReplaceableCollection & Sendable, E: Error, U: Sendable, V: Sendable>: Sendable
where Input.SubSequence == Input {
    /// The parsing direction.
    public let parser: Parser<Input, E, V>
    /// The printing direction: appends the printed form of a `U` to the output, producing a `V`.
    public let printer: @Sendable (U, inout Input) -> Result<V, E>

    /// A biparser from its two directions.
    /// - Parameters:
    ///   - parser: Reads a `V`.
    ///   - printer: Appends the printed form of a `U`, producing the `V` it stands for.
    public init(parser: Parser<Input, E, V>, printer: @escaping @Sendable (U, inout Input) -> Result<V, E>) {
        self.parser = parser
        self.printer = printer
    }

    /// Parses from the start of `input`.
    /// - Parameter input: The input.
    /// - Returns: The parsed value or the failure, and what's left of the input.
    public func parse(_ input: Input) -> (result: Result<V, E>, rest: Input) {
        parser.run(input)
    }

    /// Prints `value`.
    /// - Parameter value: The value to print.
    /// - Returns: The printed form, or why it can't be printed.
    public func print(_ value: U) -> Result<Input, E> {
        var output = Input()
        let printed = printer(value, &output)
        return printed.map(const(output))
    }
}

/// A biparser whose printer consumes what its parser produces: one description of a format for `A`.
public typealias Codec<Input: RangeReplaceableCollection & Sendable, E: Error, A: Sendable> = Biparser<Input, E, A, A>
    where Input.SubSequence == Input

// MARK: - Functor, Profunctor, Monad (in V; contravariant in U)

public extension Biparser {
    /// Transforms the value both directions produce. The printer still consumes a `U`.
    /// fmap :: (v -> w) -> Biparser u v -> Biparser u w
    func map<W: Sendable>(_ fn: @escaping @Sendable (V) -> W) -> Biparser<Input, E, U, W> {
        Biparser<Input, E, U, W>(parser: parser.map(fn)) { value, output in printer(value, &output).map(fn) }
    }

    /// Adapts what the printer consumes: `fn` extracts the `U` to print from a `U2`, or fails when a
    /// `U2` has none (the paper's `comap` with `Maybe`, here typed). Parsing is unchanged.
    /// comap :: (u' -> Maybe u) -> Biparser u v -> Biparser u' v
    func comap<U2: Sendable>(_ fn: @escaping @Sendable (U2) -> Result<U, E>) -> Biparser<Input, E, U2, V> {
        Biparser<Input, E, U2, V>(parser: parser) { value, output in fn(value).flatMap { printer($0, &output) } }
    }

    /// Consumes and prints nothing, producing `value`.
    /// return :: v -> Biparser u v
    static func pure(_ value: V) -> Biparser {
        Biparser(parser: .pure(value), printer: constPrinter(.success(value)))
    }

    /// Runs `self`, then the biparser built from its value, in both directions: the printer prints
    /// the same `U` with both, appending one output after the other.
    /// (>>=) :: Biparser u v -> (v -> Biparser u w) -> Biparser u w
    func flatMap<W: Sendable>(_ fn: @escaping @Sendable (V) -> Biparser<Input, E, U, W>) -> Biparser<Input, E, U, W> {
        Biparser<Input, E, U, W>(parser: parser.flatMap { fn($0).parser }) { value, output in
            printer(value, &output).flatMap { fn($0).printer(value, &output) }
        }
    }

    /// Fails both directions with `error`.
    /// throwError :: e -> Biparser u v
    static func throwError(_ error: E) -> Biparser {
        Biparser(parser: .throwError(error), printer: constPrinter(.failure(error)))
    }

    /// Transforms the failure of both directions.
    func mapError<E2: Error>(_ fn: @escaping @Sendable (E) -> E2) -> Biparser<Input, E2, U, V> {
        Biparser<Input, E2, U, V>(parser: parser.mapError(fn)) { value, output in printer(value, &output).mapError(fn) }
    }

    /// A printer that ignores its value and the output, always returning `result`. (`const` can't
    /// build it: the output is `inout`.)
    internal static func constPrinter(_ result: Result<V, E>) -> @Sendable (U, inout Input) -> Result<V, E> {
        // swiftlint:disable:next closure_ignoring_args
        { _, _ in result }
    }

    /// A biparser built only when it runs, so a format can refer to itself.
    static func lazy(_ build: @escaping @Sendable () -> Biparser) -> Biparser {
        Biparser(parser: .lazy { build().parser }) { value, output in build().printer(value, &output) }
    }
}

// MARK: - Choice

public extension Biparser {
    /// Choice. Parsing follows ``Parser/alt(_:_:)`` (Parsec: the right side only when the left one
    /// failed without consuming input). Printing tries the left printer and, if it fails, the right
    /// one on the output as it was.
    /// (<|>) :: Biparser u v -> Biparser u v -> Biparser u v
    static func alt(_ lhs: Biparser, _ rhs: @autoclosure @escaping @Sendable () -> Biparser) -> Biparser {
        Biparser(parser: .alt(lhs.parser, rhs().parser), printer: altPrinter(lhs, rhs) { _, right in right })
    }

    /// Tries each biparser in order, as a chain of ``alt(_:_:)``.
    static func oneOf(_ first: Biparser, _ rest: Biparser...) -> Biparser {
        rest.reduce(first) { acc, next in alt(acc, next) }
    }

    /// Restores the input when parsing fails, so a surrounding choice can try its next branch.
    func attempt() -> Biparser {
        Biparser(parser: parser.attempt(), printer: printer)
    }

    /// The printer of a choice: left, else right on the output as it was.
    internal static func altPrinter(
        _ lhs: Biparser,
        _ rhs: @escaping @Sendable () -> Biparser,
        merge: @escaping @Sendable (E, E) -> E
    ) -> @Sendable (U, inout Input) -> Result<V, E> {
        { value, output in
            let saved = output
            let left = lhs.printer(value, &output)
            guard case let .failure(leftError) = left else { return left }
            output = saved
            return rhs().printer(value, &output).mapError { merge(leftError, $0) }
        }
    }
}

public extension Biparser where E: Semigroup {
    /// Choice, as ``Biparser/alt(_:_:)``, combining the failures of both sides with `<>`.
    static func alt(_ lhs: Biparser, _ rhs: @autoclosure @escaping @Sendable () -> Biparser) -> Biparser {
        Biparser(parser: .alt(lhs.parser, rhs().parser), printer: altPrinter(lhs, rhs, merge: E.combine))
    }

    /// Tries each biparser in order, combining the failures.
    static func oneOf(_ first: Biparser, _ rest: Biparser...) -> Biparser {
        rest.reduce(first) { acc, next in alt(acc, next) }
    }
}

// MARK: - Codec (U == V)

public extension Biparser where U == V {
    /// Maps both directions through a partial isomorphism: parsing applies it, printing un-applies
    /// it. Ordinary functions can't do this, because printing needs the inverse.
    /// (<$>) :: PartialIso a b -> Codec a -> Codec b
    /// - Parameter iso: Converts between the codec's value and `B`.
    /// - Returns: The codec for `B`.
    func map<B: Sendable>(_ iso: PartialIso<V, B, E>) -> Codec<Input, E, B> {
        Codec<Input, E, B>(parser: Parser { input in parser.parse(&input).flatMap(iso.apply) }) { value, output in
            iso.unapply(value).flatMap { printer($0, &output) }.map(const(value))
        }
    }

    /// Pairs two codecs: parses one after the other, and prints both halves of the pair in order.
    /// Rendel and Ostermann's product (`<*>` on `Syntax`), named `zip` so it isn't confused with the
    /// applicative `<*>`.
    /// - Parameter other: The codec for the second value.
    /// - Returns: The codec for the pair.
    func zip<B: Sendable>(_ other: Codec<Input, E, B>) -> Codec<Input, E, (V, B)> {
        Codec<Input, E, (V, B)>(parser: parser.zip(other.parser)) { pair, output in
            printer(pair.0, &output).flatMap { first in other.printer(pair.1, &output).map { (first, $0) } }
        }
    }

    /// Zero or more, as many as possible; prints every element in order.
    func many() -> Codec<Input, E, [V]> {
        Codec<Input, E, [V]>(parser: parser.many()) { values, output in printAll(values, &output) }
    }

    /// One or more, as many as possible; prints every element in order.
    func some() -> Codec<Input, E, [V]> {
        Codec<Input, E, [V]>(parser: parser.some()) { values, output in printAll(values, &output) }
    }

    /// Zero or more, separated by `separator`; prints the separator between elements.
    func sepBy(_ separator: Codec<Input, E, Void>) -> Codec<Input, E, [V]> {
        Codec<Input, E, [V]>(parser: parser.sepBy(separator.parser)) { values, output in
            values.enumerated().reduce(Result<[V], E>.success([])) { acc, element in
                acc.flatMap { printed in
                    if element.offset > 0, case let .failure(error) = separator.printer((), &output) {
                        return .failure(error)
                    }
                    return printer(element.element, &output).map { printed + [$0] }
                }
            }
        }
    }

    /// `nil` when parsing fails without consuming input; prints nothing for `nil`.
    func optional() -> Codec<Input, E, V?> {
        Codec<Input, E, V?>(parser: parser.optional()) { value, output in
            value.map { printer($0, &output).map(Optional.some) } ?? .success(nil)
        }
    }

    /// Prints the values in order, stopping at the first failure.
    func printAll(_ values: [V], _ output: inout Input) -> Result<[V], E> {
        var printed: [V] = []
        printed.reserveCapacity(values.count)
        for value in values {
            switch printer(value, &output) {
            case let .success(result):
                printed.append(result)

            case let .failure(error):
                return .failure(error)
            }
        }
        return .success(printed)
    }
}

public extension Biparser where U == Void, V == Void {
    /// Parses and prints `self`, then `other`, keeping `other`'s value. `self` is a `Void` codec
    /// (a literal, a separator), so printing needs nothing from it.
    /// (*>) :: Codec () -> Codec a -> Codec a
    func seqRight<B: Sendable>(_ other: Codec<Input, E, B>) -> Codec<Input, E, B> {
        Codec<Input, E, B>(parser: parser.seqRight(other.parser)) { value, output in
            if case let .failure(error) = printer((), &output) { return .failure(error) }
            return other.printer(value, &output)
        }
    }
}

public extension Biparser where U == V {
    /// Parses and prints `self`, then `other`, keeping `self`'s value. `other` is a `Void` codec.
    /// (<*) :: Codec a -> Codec () -> Codec a
    func seqLeft(_ other: Codec<Input, E, Void>) -> Biparser {
        Biparser(parser: parser.seqLeft(other.parser)) { value, output in
            printer(value, &output).flatMap { result in other.printer((), &output).map(const(result)) }
        }
    }
}
