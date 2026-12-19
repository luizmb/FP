// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// One description of a format that both parses and prints: a ``Parser`` and a ``Printer`` (Xia,
/// Orchard and Wang, "Composing bidirectional programs monadically").
///
/// A biparser has two value types: `U`, what the printer consumes, and `V`, what both directions
/// produce. It's a functor and a monad in `V` (``map(_:)``, ``flatMap(_:)``), and contravariant in
/// `U` (``comap(_:)``), which together describe fields whose value decides what follows. Every
/// operation is the parser's and the printer's, side by side.
///
/// ```swift
/// // A length byte, then that many bytes: one description, both directions.
/// typealias Bytes<A: Sendable> = Codec<ArraySlice<UInt8>, ParseError<Int>, A>
/// let lengthPrefixed = Bytes<UInt8>.token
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
public struct Biparser<Input: RangeReplaceableCollection & Sendable, E: Error, U: Sendable, V: Sendable>: Sendable
where Input.SubSequence == Input {
    /// The parsing direction.
    public let parser: Parser<Input, E, V>
    /// The printing direction.
    public let printer: Printer<Input, E, U, V>

    /// A biparser from its two directions.
    /// - Parameters:
    ///   - parser: Reads a `V`.
    ///   - printer: Prints a `U`, producing the `V` it stands for.
    @inlinable
    public init(parser: Parser<Input, E, V>, printer: Printer<Input, E, U, V>) {
        self.parser = parser
        self.printer = printer
    }

    /// Parses from the start of `input`.
    /// - Parameter input: The input.
    /// - Returns: The parsed value or the failure, and what's left of the input.
    @inlinable
    public func parse(_ input: Input) -> (result: Result<V, E>, rest: Input) {
        parser.run(input)
    }

    /// Prints `value` into a new output.
    /// - Parameter value: The value to print.
    /// - Returns: The printed form, or why it can't be printed.
    @inlinable
    public func print(_ value: U) -> Result<Input, E> {
        let (result, output) = printer.run(value, appendingTo: Input())
        return result.map(const(output))
    }
}

/// A biparser whose printer consumes what its parser produces: one description of a format for `A`.
public typealias Codec<Input: RangeReplaceableCollection & Sendable, E: Error, A: Sendable> = Biparser<Input, E, A, A>
    where Input.SubSequence == Input

// MARK: - Functor, Profunctor, Monad (in V; contravariant in U)

public extension Biparser {
    /// Transforms the value both directions produce. The printer still consumes a `U`.
    /// fmap :: (v -> w) -> Biparser u v -> Biparser u w
    @inlinable
    func map<W: Sendable>(_ fn: @escaping @Sendable (V) -> W) -> Biparser<Input, E, U, W> {
        Biparser<Input, E, U, W>(parser: parser.map(fn), printer: printer.map(fn))
    }

    /// Adapts what the printer consumes. Parsing is unchanged.
    /// comap :: (u' -> Maybe u) -> Biparser u v -> Biparser u' v
    @inlinable
    func comap<U2: Sendable>(_ fn: @escaping @Sendable (U2) -> Result<U, E>) -> Biparser<Input, E, U2, V> {
        Biparser<Input, E, U2, V>(parser: parser, printer: printer.comap(fn))
    }

    /// Consumes and prints nothing, producing `value`.
    /// return :: v -> Biparser u v
    @inlinable
    static func pure(_ value: V) -> Biparser {
        Biparser(parser: .pure(value), printer: .pure(value))
    }

    /// Runs `self`, then the biparser built from its value, in both directions.
    /// (>>=) :: Biparser u v -> (v -> Biparser u w) -> Biparser u w
    @inlinable
    func flatMap<W: Sendable>(_ fn: @escaping @Sendable (V) -> Biparser<Input, E, U, W>) -> Biparser<Input, E, U, W> {
        Biparser<Input, E, U, W>(parser: parser.flatMap { fn($0).parser }, printer: printer.flatMap { fn($0).printer })
    }

    /// Fails both directions with `error`.
    @inlinable
    static func throwError(_ error: E) -> Biparser {
        Biparser(parser: .throwError(error), printer: .throwError(error))
    }

    /// Transforms the failure of both directions.
    @inlinable
    func mapError<E2: Error>(_ fn: @escaping @Sendable (E) -> E2) -> Biparser<Input, E2, U, V> {
        Biparser<Input, E2, U, V>(parser: parser.mapError(fn), printer: printer.mapError(fn))
    }

    /// A biparser built only when it runs, so a format can refer to itself.
    @inlinable
    static func lazy(_ build: @escaping @Sendable () -> Biparser) -> Biparser {
        Biparser(parser: .lazy { build().parser }, printer: .lazy { build().printer })
    }

    /// Restores the input when parsing fails, so a surrounding choice can try its next branch.
    @inlinable
    func attempt() -> Biparser {
        Biparser(parser: parser.attempt(), printer: printer)
    }

    /// Choice: ``Parser/alt(_:_:)`` when parsing, ``Printer/alt(_:_:)`` when printing.
    /// (<|>) :: Biparser u v -> Biparser u v -> Biparser u v
    @inlinable
    static func alt(_ lhs: Biparser, _ rhs: @autoclosure @escaping @Sendable () -> Biparser) -> Biparser {
        Biparser(parser: .alt(lhs.parser, rhs().parser), printer: .alt(lhs.printer, rhs().printer))
    }

    /// Tries each biparser in order.
    @inlinable
    static func oneOf(_ first: Biparser, _ rest: Biparser...) -> Biparser {
        Biparser(
            parser: .choosing(first.parser, rest.map(\.parser)) { _, right in right },
            printer: .choosing(first.printer, rest.map(\.printer)) { _, right in right }
        )
    }
}

public extension Biparser where E: Semigroup {
    /// Choice, combining the failures of both sides with `<>`.
    @inlinable
    static func alt(_ lhs: Biparser, _ rhs: @autoclosure @escaping @Sendable () -> Biparser) -> Biparser {
        Biparser(parser: .alt(lhs.parser, rhs().parser), printer: .alt(lhs.printer, rhs().printer))
    }

    /// Tries each biparser in order, combining the failures.
    @inlinable
    static func oneOf(_ first: Biparser, _ rest: Biparser...) -> Biparser {
        Biparser(
            parser: .choosing(first.parser, rest.map(\.parser), merge: E.combine),
            printer: .choosing(first.printer, rest.map(\.printer), merge: E.combine)
        )
    }
}

// MARK: - Codec (U == V)

public extension Biparser where U == V {
    /// Maps both directions through a partial isomorphism: parsing applies it, printing un-applies it.
    /// (<$>) :: PartialIso a b -> Codec a -> Codec b
    @inlinable
    func map<B: Sendable>(_ iso: PartialIso<V, B, E>) -> Codec<Input, E, B> {
        Codec<Input, E, B>(parser: Parser { input in parser.parse(&input).flatMap(iso.apply) }, printer: printer.map(iso))
    }

    /// Pairs two codecs. Rendel and Ostermann's product, named `zip` so it isn't confused with `<*>`.
    @inlinable
    func zip<B: Sendable>(_ other: Codec<Input, E, B>) -> Codec<Input, E, (V, B)> {
        Codec<Input, E, (V, B)>(parser: parser.zip(other.parser), printer: printer.zip(other.printer))
    }

    /// Zero or more, as many as possible.
    @inlinable
    func many() -> Codec<Input, E, [V]> {
        Codec<Input, E, [V]>(parser: parser.many(), printer: printer.many())
    }

    /// One or more, as many as possible.
    @inlinable
    func some() -> Codec<Input, E, [V]> {
        Codec<Input, E, [V]>(parser: parser.some(), printer: printer.many())
    }

    /// Zero or more, separated by `separator`.
    @inlinable
    func sepBy(_ separator: Codec<Input, E, Void>) -> Codec<Input, E, [V]> {
        Codec<Input, E, [V]>(parser: parser.sepBy(separator.parser), printer: printer.sepBy(separator.printer))
    }

    /// `nil` when parsing fails without consuming input; prints nothing for `nil`.
    @inlinable
    func optional() -> Codec<Input, E, V?> {
        Codec<Input, E, V?>(parser: parser.optional(), printer: printer.optional())
    }

    /// `self`, then a `Void` codec, keeping `self`'s value.
    /// (<*) :: Codec a -> Codec () -> Codec a
    @inlinable
    func seqLeft(_ other: Codec<Input, E, Void>) -> Biparser {
        Biparser(parser: parser.seqLeft(other.parser), printer: printer.seqLeft(other.printer))
    }
}

public extension Biparser where U == Void, V == Void {
    /// A `Void` codec (a literal, a separator), then `other`, keeping `other`'s value.
    /// (*>) :: Codec () -> Codec a -> Codec a
    @inlinable
    func seqRight<B: Sendable>(_ other: Codec<Input, E, B>) -> Codec<Input, E, B> {
        Codec<Input, E, B>(parser: parser.seqRight(other.parser), printer: printer.seqRight(other.printer))
    }
}
