// SPDX-License-Identifier: Apache-2.0
import CoreFP

// MARK: - Characters

public extension Biparser
where Input.Element == Character, Input.Index: Sendable, E == ParseError<Input.Index>, U == Character, V == Character {
    /// One ASCII digit, `0` to `9`.
    static var digit: Biparser {
        satisfy("digit") { "0" ... "9" ~= $0 }
    }

    /// One letter.
    static var letter: Biparser {
        satisfy("letter", get(\.isLetter))
    }

    /// One whitespace character (a newline included).
    static var space: Biparser {
        satisfy("whitespace", get(\.isWhitespace))
    }
}

// MARK: - Separators

public extension Biparser
where Input.Element == Character, Input.Index: Sendable, E == ParseError<Input.Index>, U == Void, V == Void {
    /// Zero or more whitespace characters; prints nothing.
    static var spaces: Biparser {
        Biparser(parser: Parser.prefix(while: get(\.isWhitespace)).map(ignore), printer: .pure(()))
    }

    /// One or more whitespace characters; prints a single space.
    static var spaces1: Biparser {
        Biparser(
            parser: Parser.prefix(while: get(\.isWhitespace))
                .flatMap { $0.isEmpty ? Parser.throwError(ParseError(at: $0.startIndex, expected: ["whitespace"])) : .pure(()) },
            printer: .literal(Input(CollectionOfOne(" ")))
        )
    }

    /// A line break (`\n`, `\r\n` or any other newline character); prints `\n`.
    static var newline: Biparser {
        Biparser(
            parser: Parser.satisfy("newline", get(\.isNewline)).map(ignore),
            printer: .literal(Input(CollectionOfOne("\n")))
        )
    }
}

// MARK: - Numbers and strings

public extension Biparser
where Input.Element == Character, Input.Index: Sendable, E == ParseError<Input.Index>, V: FixedWidthInteger, U == V {
    /// An integer in `radix`: an optional `-` (signed types only), then digits. Prints the shortest
    /// form (no `+`, no leading zeros), so printing then parsing gives the value back.
    /// - Parameter radix: The base, 2 to 36. Default 10.
    static func integer(radix: Int = 10) -> Biparser {
        let parser = Parser<Input, E, V> { input in
            var end = input.startIndex
            if V.isSigned, end < input.endIndex, input[end] == "-" { end = input.index(after: end) }
            let digitsStart = end
            while end < input.endIndex, Int(String(input[end]), radix: radix) != nil {
                end = input.index(after: end)
            }
            guard end > digitsStart else {
                return .failure(ParseError(at: input.startIndex, expected: ["\(V.self)"]))
            }
            guard let value = V(String(input[input.startIndex ..< end]), radix: radix) else {
                return .failure(ParseError(at: input.startIndex, expected: ["\(V.self) in range"]))
            }
            input = input[end...]
            return .success(value)
        }
        let printer = Printer<Input, E, V, V> { value in
            Printer<Input, E, V, V>.write(value) { $0.append(contentsOf: String(value, radix: radix)) }
        }
        return Biparser(parser: parser, printer: printer)
    }
}

public extension Biparser
where Input.Element == Character, Input.Index: Sendable, E == ParseError<Input.Index>, U == Double, V == Double {
    /// A finite decimal number: `-`, digits, an optional fraction and exponent (`-1.5e-3`). Prints
    /// Swift's shortest round-tripping form and refuses infinities and NaN.
    static var double: Biparser {
        let parser = Parser<Input, E, Double> { input in
            var end = input.startIndex
            func skip(_ predicate: (Character) -> Bool) -> Bool {
                let start = end
                while end < input.endIndex, predicate(input[end]) {
                    end = input.index(after: end)
                }
                return end > start
            }
            func skipOne(_ characters: Set<Character>) -> Bool {
                guard end < input.endIndex, characters.contains(input[end]) else { return false }
                end = input.index(after: end)
                return true
            }
            let isDigit: (Character) -> Bool = { "0" ... "9" ~= $0 }
            _ = skipOne(["-"])
            guard skip(isDigit) else { return .failure(ParseError(at: input.startIndex, expected: ["number"])) }
            let fraction = end
            if skipOne(["."]), !skip(isDigit) { end = fraction }
            let exponent = end
            if skipOne(["e", "E"]) {
                _ = skipOne(["-", "+"])
                if !skip(isDigit) { end = exponent }
            }
            guard let value = Double(String(input[input.startIndex ..< end])) else {
                return .failure(ParseError(at: input.startIndex, expected: ["number"]))
            }
            input = input[end...]
            return .success(value)
        }
        let printer = Printer<Input, E, Double, Double> { value in
            value.isFinite
                ? Printer<Input, E, Double, Double>.write(value) { $0.append(contentsOf: "\(value)") }
                : Printer<Input, E, Double, Double>.failing(ParseError(expected: ["a finite number"]))
        }
        return Biparser(parser: parser, printer: printer)
    }
}

public extension Biparser
where Input.Element == Character, Input.Index: Sendable, E == ParseError<Input.Index>, U == String, V == String {
    /// The longest run of characters satisfying `predicate`, as a `String`; refuses to print a string
    /// with a character that doesn't.
    /// - Parameter predicate: Which characters belong to the string.
    static func string(while predicate: @escaping @Sendable (Character) -> Bool) -> Biparser {
        Codec<Input, E, Input>.prefix(while: predicate)
            .map(PartialIso(apply: { .success(String($0)) }, unapply: { .success(Input($0)) }))
    }
}
