// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// Codec primitives fail with ``ParseError``: when parsing, at the input position; when printing, at
/// the end of the output built so far.
public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index> {
    /// Fails both directions, consuming and printing nothing: the identity of ``alt(_:_:)``.
    static var empty: Biparser {
        Biparser(parser: .empty) { _, output in .failure(ParseError(at: output.endIndex)) }
    }

    /// Names what this biparser expects, in both directions (see ``Parser/expecting(_:)``).
    func expecting(_ label: String) -> Biparser {
        Biparser(parser: parser.expecting(label)) { value, output in
            let end = output.endIndex
            return printer(value, &output).mapError { error in
                error.position == end ? ParseError(at: end, expected: [label]) : error
            }
        }
    }

    /// Parses the whole input.
    /// - Parameter input: The input.
    /// - Returns: The parsed value, or the failure (including "expected end of input").
    func parseAll(_ input: Input) -> Result<V, E> {
        parser.parseAll(input)
    }
}

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index>, U == V {
    /// Maps both directions through a partial isomorphism with its own error type; its failures
    /// become ``ParseError``s expecting `label`.
    /// - Parameters:
    ///   - iso: Converts between the codec's value and `B`.
    ///   - label: What a failure expected, e.g. `"a port between 1 and 65535"`.
    /// - Returns: The codec for `B`.
    func map<B: Sendable, IsoError: Error>(_ iso: PartialIso<V, B, IsoError>, expecting label: String) -> Codec<Input, E, B> {
        let parse = Parser<Input, E, B> { input in
            let start = input.startIndex
            return parser.parse(&input).flatMap { value in
                iso.apply(value).mapError(const(ParseError(at: start, expected: [label])))
            }
        }
        return Codec<Input, E, B>(parser: parse) { value, output in
            iso.unapply(value)
                .mapError(const(ParseError(at: output.endIndex, expected: [label])))
                .flatMap { printer($0, &output) }
                .map(const(value))
        }
    }

    /// Exactly `count` in a row; prints exactly `count` values.
    func count(_ count: Int) -> Codec<Input, E, [V]> {
        Codec<Input, E, [V]>(parser: parser.count(count)) { values, output in
            values.count == count
                ? printAll(values, &output)
                : .failure(ParseError(at: output.endIndex, expected: ["\(count) elements"]))
        }
    }
}

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index>, U == Void, V == Void {
    /// Only at the end of the input; prints nothing.
    static var end: Biparser {
        Biparser(parser: .end, printer: constPrinter(.success(())))
    }
}

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index>, Input.Element: Equatable, U == Void, V == Void {
    /// Matches `expected` when parsing; prints it.
    /// - Parameter expected: The elements, e.g. `"GET"` or `[0xCA, 0xFE]`.
    /// - Returns: The codec for the literal.
    static func literal(_ expected: Input) -> Biparser {
        Biparser(parser: .literal(expected)) { _, output in
            output.append(contentsOf: expected)
            return .success(())
        }
    }
}

public extension Biparser
where Input.Index: Sendable, E == ParseError<Input.Index>, Input.Element: Sendable, U == Input.Element, V == Input.Element {
    /// Any one element.
    static var next: Biparser {
        satisfy("any element", const(true))
    }

    /// One element that satisfies `predicate`; printing refuses an element that doesn't.
    /// - Parameters:
    ///   - label: What's expected, for failures.
    ///   - predicate: Accepts the element.
    /// - Returns: The codec for one such element.
    static func satisfy(_ label: String, _ predicate: @escaping @Sendable (Input.Element) -> Bool) -> Biparser {
        Biparser(parser: .satisfy(label, predicate)) { element, output in
            guard predicate(element) else { return .failure(ParseError(at: output.endIndex, expected: [label])) }
            output.append(element)
            return .success(element)
        }
    }
}

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index>, U == Input, V == Input {
    /// The longest prefix whose elements satisfy `predicate`; printing refuses a value with an element
    /// that doesn't.
    static func prefix(while predicate: @escaping @Sendable (Input.Element) -> Bool) -> Biparser {
        Biparser(parser: .prefix(while: predicate)) { value, output in
            guard value.allSatisfy(predicate) else { return .failure(ParseError(at: output.endIndex)) }
            output.append(contentsOf: value)
            return .success(value)
        }
    }

    /// Exactly `count` elements; printing refuses a value of another length.
    static func prefix(_ count: Int) -> Biparser {
        Biparser(parser: .prefix(count)) { value, output in
            guard value.count == count else {
                return .failure(ParseError(at: output.endIndex, expected: ["\(count) elements"]))
            }
            output.append(contentsOf: value)
            return .success(value)
        }
    }

    /// Everything that's left; prints the value as is.
    static var rest: Biparser {
        Biparser(parser: .rest) { value, output in
            output.append(contentsOf: value)
            return .success(value)
        }
    }
}
