// SPDX-License-Identifier: Apache-2.0
import CoreFP

// MARK: - Characters

public extension Biparser
where Input.Element == Character, Input.Index: Sendable, E == ParseError<Input.Index>, U == Character, V == Character {
    /// One ASCII digit, `0` to `9`.
    @inlinable
    static var digit: Biparser {
        satisfy("digit") { "0" ... "9" ~= $0 }
    }

    /// One letter.
    @inlinable
    static var letter: Biparser {
        satisfy("letter", get(\.isLetter))
    }

    /// One whitespace character (a newline included).
    @inlinable
    static var space: Biparser {
        satisfy("whitespace", get(\.isWhitespace))
    }
}

// MARK: - Separators

public extension Biparser
where Input.Element == Character, Input.Index: Sendable, E == ParseError<Input.Index>, U == Void, V == Void {
    /// Zero or more whitespace characters; prints nothing.
    @inlinable
    static var spaces: Biparser {
        Biparser(parser: Parser.prefix(while: get(\.isWhitespace)).map(ignore), printer: .pure(()))
    }

    /// One or more whitespace characters; prints a single space.
    @inlinable
    static var spaces1: Biparser {
        Biparser(
            parser: Parser.prefix(while: get(\.isWhitespace))
                .flatMap { $0.isEmpty ? Parser.throwError(ParseError(at: $0.startIndex, expected: ["whitespace"])) : .pure(()) },
            printer: .literal(Input(CollectionOfOne(" ")))
        )
    }

    /// A line break (`\n`, `\r\n` or any other newline character); prints `\n`.
    @inlinable
    static var newline: Biparser {
        Biparser(
            parser: Parser.satisfy("newline", get(\.isNewline)).map(ignore),
            printer: .literal(Input(CollectionOfOne("\n")))
        )
    }
}

// MARK: - Strings

public extension Biparser
where Input.Element == Character, Input.Index: Sendable, E == ParseError<Input.Index>, U == String, V == String {
    /// The longest run of characters satisfying `predicate`, as a `String`; refuses to print a string
    /// with a character that doesn't.
    /// - Parameter predicate: Which characters belong to the string.
    @inlinable
    static func string(while predicate: @escaping @Sendable (Character) -> Bool) -> Biparser {
        Codec<Input, E, Input>.prefix(while: predicate)
            .map(PartialIso(apply: { .success(String($0)) }, unapply: { .success(Input($0)) }))
    }
}
