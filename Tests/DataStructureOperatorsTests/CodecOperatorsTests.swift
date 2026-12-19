// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure
import DataStructureOperators
import Testing

private typealias C<A: Sendable> = Codec<Substring, ParseError<String.Index>, A>

private let digit = C<Character>.satisfy("digit", \.isNumber)
private let toInt = PartialIso<[Character], Int, ParseError<String.Index>>(
    apply: { chars in Int(String(chars)).map(Result.success) ?? .failure(ParseError(at: "".startIndex)) },
    unapply: { .success(Array(String($0))) }
)
private let int = toInt <£> digit.some()

@Suite struct CodecOperatorsTests {
    @Test func isoMap() {
        #expect((digit.some() <&> toInt).parseAll("12") == .success(12))
        #expect(int.print(12).map(String.init) == .success("12"))
    }

    @Test func functionMap() {
        #expect(({ $0 + 1 } <£> int).parseAll("1") == .success(2))
        #expect((int <&> { $0 * 3 }).parseAll("2") == .success(6))
    }

    @Test func sequence() {
        let bracketed = C<Void>.literal("[") *> int <* C<Void>.literal("]")
        #expect(bracketed.parseAll("[5]") == .success(5))
        #expect(bracketed.print(5).map(String.init) == .success("[5]"))
    }

    @Test func choice() {
        let codec = (C<Void>.literal("yes") *> C<Bool>.pure(true)) <|> (C<Void>.literal("no") *> C<Bool>.pure(false))
        #expect(codec.parseAll("no") == .success(false))
        #expect(codec.parse("maybe").rest == "maybe")
    }

    @Test func bind() {
        let doubled = int >>- { C<Int>.pure($0 * 2) }
        #expect(doubled.parseAll("21") == .success(42))
        let flipped = { (count: Int) in C<Int>.pure(count) } -<< int
        #expect(flipped.parseAll("4") == .success(4))
    }
}
