// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// Codec primitives: the matching ``Parser`` and ``Printer`` primitives side by side. They fail with
/// ``ParseError``: when parsing at the input position, when printing at the output's end.
public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index> {
    /// Fails both directions: the identity of ``alt(_:_:)``.
    @inlinable
    static var empty: Biparser {
        Biparser(parser: .empty, printer: .empty)
    }

    /// Names what this biparser expects, in both directions.
    @inlinable
    func expecting(_ label: String) -> Biparser {
        Biparser(parser: parser.expecting(label), printer: printer.expecting(label))
    }

    /// Parses the whole input.
    @inlinable
    func parseAll(_ input: Input) -> Result<V, E> {
        parser.parseAll(input)
    }
}

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index>, U == V {
    /// Maps both directions through a partial isomorphism with its own error type; its failures
    /// become ``ParseError``s expecting `label`.
    @inlinable
    func map<B: Sendable, IsoError: Error>(_ iso: PartialIso<V, B, IsoError>, expecting label: String) -> Codec<Input, E, B> {
        let parse = Parser<Input, E, B> { input in
            let start = input.startIndex
            return parser.parse(&input).flatMap { value in
                iso.apply(value).mapError(const(ParseError(at: start, label: label)))
            }
        }
        return Codec<Input, E, B>(parser: parse, printer: printer.map(iso, expecting: label))
    }

    /// Exactly `count` in a row.
    @inlinable
    func count(_ count: Int) -> Codec<Input, E, [V]> {
        Codec<Input, E, [V]>(parser: parser.count(count), printer: printer.count(count))
    }
}

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index>, U == Void, V == Void {
    /// Only at the end of the input; prints nothing.
    @inlinable
    static var end: Biparser {
        Biparser(parser: .end, printer: .end)
    }
}

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index>, Input.Element: Equatable, U == Void, V == Void {
    /// Matches `expected` when parsing; prints it.
    @inlinable
    static func literal(_ expected: Input) -> Biparser {
        Biparser(parser: .literal(expected), printer: .literal(expected))
    }
}

public extension Biparser
where Input.Index: Sendable, E == ParseError<Input.Index>, Input.Element: Sendable, U == Input.Element, V == Input.Element {
    /// Any one element.
    @inlinable
    static var token: Biparser {
        satisfy("any element", const(true))
    }

    /// One element that satisfies `predicate`.
    @inlinable
    static func satisfy(_ label: String, _ predicate: @escaping @Sendable (Input.Element) -> Bool) -> Biparser {
        Biparser(parser: .satisfy(label, predicate), printer: .satisfy(label, predicate))
    }
}

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index>, U == Input, V == Input {
    /// The longest prefix whose elements satisfy `predicate`.
    @inlinable
    static func prefix(while predicate: @escaping @Sendable (Input.Element) -> Bool) -> Biparser {
        Biparser(parser: .prefix(while: predicate), printer: .prefix(while: predicate))
    }

    /// Exactly `count` elements.
    @inlinable
    static func prefix(_ count: Int) -> Biparser {
        Biparser(parser: .prefix(count), printer: .prefix(count))
    }

    /// Everything that's left.
    @inlinable
    static var rest: Biparser {
        Biparser(parser: .rest, printer: .rest)
    }
}
