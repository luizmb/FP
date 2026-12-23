// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure
import DataStructureOperators
import Testing

private typealias P<U: Sendable, V: Sendable> = Printer<Substring, ParseError<String.Index>, U, V>

private let digit = P<Character, Character>.satisfy("digit", \.isNumber)
private let toInt = PartialIso<[Character], Int, ParseError<String.Index>>(
    apply: { chars in Int(String(chars)).map(Result.success) ?? .failure(ParseError(at: "".startIndex)) },
    unapply: { .success(Array(String($0))) }
)
private let int = toInt <£> digit.many()

private func printed<U, V>(_ printer: P<U, V>, _ value: U) -> String? {
    let (result, output) = printer.run(value, appendingTo: "")
    return (try? result.get()).map(const(String(output)))
}

@Suite struct PrinterOperatorsTests {
    @Test func isoMap() {
        #expect(printed(int, 42) == "42")
        #expect(printed(digit.many() <&> toInt, 7) == "7")
    }

    @Test func functionMap() {
        #expect((({ $0 * 2 } <£> int).run(21, appendingTo: "").result) == .success(42))
        #expect(((int <&> { $0 + 1 }).run(1, appendingTo: "").result) == .success(2))
    }

    @Test func sequence() {
        let bracketed = P<Void, Void>.literal("[") *> int <* P<Void, Void>.literal("]")
        #expect(printed(bracketed, 5) == "[5]")
    }

    @Test func bind() {
        let stars = int >>- { count in
            P<Int, Int>(const(P<Int, Int>.write(count) { $0 += String(repeating: "*", count: count) }))
        }
        #expect(printed(stars, 3) == "3***")
        let flipped = { (count: Int) in P<Int, Int>.pure(count) } -<< int
        #expect(printed(flipped, 4) == "4")
    }

    @Test func kleisli() {
        let first: @Sendable (Int) -> P<Int, Int> = const(int)
        let second: @Sendable (Int) -> P<Int, Int> = { P<Int, Int>.pure($0 + 1) }
        #expect((first >=> second)(0).run(9, appendingTo: "").result == .success(10))
        #expect((second <=< first)(0).run(9, appendingTo: "").result == .success(10))
    }

    @Test func choice() {
        let letter = P<Character, Character>.satisfy("letter", \.isLetter)
        #expect(printed(letter <|> digit, "7") == "7")
        #expect(printed(letter <|> digit, "!") == nil)
    }

    @Test func classicAppend() {
        let classic = P<Int, Void> { value in P<Int, Void>.write(()) { $0 += Substring("\(value)") } }
        #expect(printed(classic <> classic, 4) == "44")
        #expect(printed(P<Int, Void>(classic.classic <> classic.classic), 4) == "44")
    }
}
