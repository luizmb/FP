// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure
import DataStructureOperators
import Testing

private typealias P<A: Sendable> = Parser<Substring, ParseError<String.Index>, A>

private let digit = P<Character>.satisfy("digit", \.isNumber)
private let number = { (chars: [Character]) in Int(String(chars)) ?? 0 } <£> digit.some()

@Suite struct ParserOperatorsTests {
    @Test func functor() {
        #expect(({ $0 + 1 } <£> number).parseAll("41") == .success(42))
        #expect((number <&> { $0 * 2 }).parseAll("21") == .success(42))
        #expect((number £> "n").parseAll("1") == .success("n"))
        #expect(("n" <£ number).parseAll("1") == .success("n"))
    }

    @Test func applicative() {
        let add = P<@Sendable (Int) -> @Sendable (Int) -> Int>.pure { a in { b in a + b } }
        let sum = add <*> number <*> (P<Void>.literal("+") *> number)
        #expect(sum.parseAll("2+40") == .success(42))
        #expect((number <* P<Void>.literal("!")).parseAll("7!") == .success(7))
    }

    @Test func monad() {
        let repeated = number <* P<Void>.literal(":") >>- { n in digit.count(n) }
        #expect(repeated.parseAll("3:123") == .success(["1", "2", "3"]))
        #expect(({ n in digit.count(n) } -<< number).parseAll("1x") != .success(["x"]))
    }

    @Test func kleisli() {
        let digits: @Sendable (Int) -> P<[Character]> = { digit.count($0) }
        let count: @Sendable ([Character]) -> P<Int> = { P.pure($0.count) }
        #expect((digits >=> count)(2).parseAll("12") == .success(2))
        #expect((count <=< digits)(2).parseAll("12") == .success(2))
    }

    @Test func choice() {
        let method = P<Void>.literal("GET") £> "get" <|> P<Void>.literal("PUT") £> "put"
        #expect(method.parseAll("PUT") == .success("put"))
        guard case let .failure(error) = method.parseAll("DELETE") else {
            Issue.record("expected a failure")
            return
        }
        #expect(error.expected == ["GET", "PUT"])
    }
}
