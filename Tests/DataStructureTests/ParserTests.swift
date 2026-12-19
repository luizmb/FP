// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

private typealias P<A: Sendable> = Parser<Substring, ParseError<String.Index>, A>
private typealias Bytes<A: Sendable> = Parser<ArraySlice<UInt8>, ParseError<Int>, A>

private let digit = P<Character>.satisfy("digit", \.isNumber)
private let number = digit.some().map { Int(String($0)) ?? 0 }.expecting("number")
private let comma = P<Void>.literal(",")

private typealias IntOperation = @Sendable (Int, Int) -> Int
private let subtract: IntOperation = { $0 - $1 }
private let add: IntOperation = { $0 + $1 }
private let multiply: IntOperation = { $0 * $1 }
private let power: IntOperation = { base, exponent in (0 ..< exponent).reduce(1) { acc, _ in acc * base } }

/// Offset of a failure in `text`, for readable expectations.
private func offset(_ result: Result<some Any, ParseError<String.Index>>, in text: String) -> Int? {
    guard case let .failure(error) = result, let position = error.position else { return nil }
    return text.distance(from: text.startIndex, to: position)
}

private func expected(_ result: Result<some Any, ParseError<String.Index>>) -> [String] {
    guard case let .failure(error) = result else { return [] }
    return error.expected
}

@Suite struct ParserPrimitiveTests {
    @Test func satisfyConsumesOneMatchingElement() {
        let (result, rest) = digit.run("7a")
        #expect(result == .success("7"))
        #expect(rest == "a")
    }

    @Test func satisfyMismatchConsumesNothing() {
        let (result, rest) = digit.run("a7")
        #expect(expected(result) == ["digit"])
        #expect(rest == "a7")
    }

    @Test func literalIsAtomic() {
        let method = P<Void>.literal("GET")
        #expect(method.run("GET /").rest == " /")
        let (result, rest) = method.run("GEX /")
        #expect(offset(result, in: "GEX /") == 0)
        #expect(rest == "GEX /")
    }

    @Test func endOnlyAtTheEnd() {
        #expect((try? P<Void>.end.run("").result.get()) != nil)
        #expect(expected(P<Void>.end.run("x").result) == ["end of input"])
    }

    @Test func prefixWhileNeverFails() {
        #expect(P<Substring>.prefix(while: \.isLetter).run("abc123").result == .success("abc"))
        #expect(P<Substring>.prefix(while: \.isLetter).run("123").result == .success(""))
    }

    @Test func prefixCountNeedsEnoughInput() {
        #expect(P<Substring>.prefix(2).run("abc").result == .success("ab"))
        let (result, rest) = P<Substring>.prefix(5).run("abc")
        #expect(expected(result) == ["5 elements"])
        #expect(rest == "abc")
    }

    @Test func nextAndRest() {
        #expect(P<Character>.token.run("xy").result == .success("x"))
        #expect(expected(P<Character>.token.run("").result) == ["any element"])
        #expect(P<Substring>.rest.run("all of it").result == .success("all of it"))
    }

    @Test func expectingRenamesNonConsumingFailures() {
        #expect(expected(number.run("x").result) == ["number"])
    }

    @Test func parseAllRequiresTheWholeInput() {
        #expect(number.parseAll("42") == .success(42))
        #expect(expected(number.parseAll("42x")) == ["end of input"])
    }

    @Test func notFollowedByConsumesNothing() {
        let keyword = P<Void>.literal("let").seqLeft(P<Void>.notFollowedBy(P<Character>.satisfy("letter", \.isLetter)))
        #expect((try? keyword.run("let x").result.get()) != nil)
        #expect(offset(keyword.run("letter").result, in: "letter") == 3)
    }

    @Test func isolateConfinesAParser() {
        let twoDigits = digit.some().isolate(2)
        let (result, rest) = twoDigits.run("1234")
        #expect(result == .success(["1", "2"]))
        #expect(rest == "34")
        #expect(expected(digit.some().isolate(3).run("12a").result) == ["end of isolated input"])
        #expect(expected(twoDigits.run("1").result) == ["2 elements"])
    }

    @Test func bytesBigEndianAndLengthPrefixed() {
        let uint16 = Bytes<ArraySlice<UInt8>>.prefix(2).map { UInt16($0[$0.startIndex]) << 8 | UInt16($0[$0.startIndex + 1]) }
        #expect(uint16.run([0x01, 0x02, 0xFF]).result == .success(0x0102))
        let lengthPrefixed = Bytes<UInt8>.token.flatMap { Bytes<ArraySlice<UInt8>>.prefix(Int($0)) }
        let (result, rest) = lengthPrefixed.run([2, 0xCA, 0xFE, 0x00])
        #expect(result.map(Array.init) == .success([0xCA, 0xFE]))
        #expect(rest == [0x00])
        #expect((try? Bytes<Void>.literal([0xCA, 0xFE]).run([0xCA, 0xFE]).result.get()) != nil)
    }
}

@Suite struct ParserChoiceTests {
    @Test func rightSideRunsWhenLeftFailsWithoutConsuming() {
        let letter = P<Character>.satisfy("letter", \.isLetter)
        #expect(P.alt(digit, letter).run("a").result == .success("a"))
    }

    @Test func consumingFailureIsFinal() {
        let ab = P<Void>.literal("a").seqRight(P<Void>.literal("b"))
        let ac = P<Void>.literal("a").seqRight(P<Void>.literal("c"))
        let (result, rest) = P.alt(ab, ac).run("ac")
        #expect(offset(result, in: "ac") == 1)
        #expect(expected(result) == ["b"])
        #expect(rest == "c")
    }

    @Test func attemptBacktracks() {
        let ab = P<Void>.literal("a").seqRight(P<Void>.literal("b"))
        let ac = P<Void>.literal("a").seqRight(P<Void>.literal("c"))
        let (result, rest) = P.alt(ab.attempt(), ac).run("ac")
        #expect((try? result.get()) != nil)
        #expect(rest == "")
    }

    @Test func expectationsMergeAtTheSamePosition() {
        let either = P.oneOf(P<Void>.literal("GET"), P<Void>.literal("PUT"), P<Void>.literal("POST"))
        #expect(expected(either.run("DELETE").result) == ["GET", "PUT", "POST"])
    }

    @Test func furthestFailureWins() {
        #expect(ParseError.combine(ParseError(at: 1, expected: ["a"]), ParseError(at: 3, expected: ["b"])).expected == ["b"])
        #expect(ParseError.combine(ParseError(at: 3, expected: ["a"]), ParseError(at: 1, expected: ["b"])).expected == ["a"])
        #expect(ParseError.combine(ParseError(at: 1, expected: ["a"]), ParseError(expected: ["b"])).expected == ["a"])
        #expect(ParseError<Int>.combine(ParseError(expected: ["a"]), ParseError(expected: ["b"])).expected == ["a", "b"])
        let merged = ParseError.combine(ParseError(at: 2, expected: ["a", "b"]), ParseError(at: 2, expected: ["b", "c"]))
        #expect(merged.expected == ["a", "b", "c"])
    }

    @Test func emptyIsTheIdentityOfAlt() {
        for text in ["1", "x", ""] {
            #expect(P.alt(.empty, digit).run(Substring(text)).result == digit.run(Substring(text)).result)
            #expect(P.alt(digit, .empty).run(Substring(text)).rest == digit.run(Substring(text)).rest)
        }
    }

    @Test func altIsAssociative() {
        let a = P<Void>.literal("a")
        let b = P<Void>.literal("b")
        let c = P<Void>.literal("c")
        for text in ["a", "b", "c", "d"] {
            let left = P.alt(P.alt(a, b), c).run(Substring(text))
            let right = P.alt(a, P.alt(b, c)).run(Substring(text))
            #expect(left.rest == right.rest)
            #expect(expected(left.result) == expected(right.result))
        }
    }

    @Test func lookAheadDoesNotConsume() {
        let (result, rest) = digit.lookAhead().run("1")
        #expect(result == .success("1"))
        #expect(rest == "1")
    }

    @Test func optionalOnlyForNonConsumingFailures() {
        #expect(digit.optional().run("x").result == .success(nil))
        let ab = P<Void>.literal("a").seqRight(P<Void>.literal("b"))
        #expect(offset(ab.optional().run("ax").result, in: "ax") == 1)
    }

    @Test func recursiveGrammarThroughTheLazyRightSide() {
        // nested := "(" nested ")" | ""
        @Sendable func nested() -> P<Int> {
            P.alt(
                P.lazy(nested).between(P<Void>.literal("("), P<Void>.literal(")")).map { $0 + 1 },
                .pure(0)
            )
        }
        #expect(nested().parseAll("((()))") == .success(3))
    }
}

@Suite struct ParserRepetitionTests {
    @Test func manyStopsAtTheFirstNonConsumingFailure() {
        let (result, rest) = digit.many().run("12a")
        #expect(result == .success(["1", "2"]))
        #expect(rest == "a")
        #expect(digit.many().run("a").result == .success([]))
    }

    @Test func manyFailsOnAConsumingFailure() {
        let pair = P<Void>.literal("a").seqRight(P<Void>.literal("b"))
        #expect(offset(pair.many().run("abax").result, in: "abax") == 3)
    }

    @Test func manyStopsWhenNothingIsConsumed() {
        #expect(P<Int>.pure(1).many().run("x").result == .success([1]))
    }

    @Test func someNeedsOne() {
        #expect(expected(digit.some().run("x").result) == ["digit"])
    }

    @Test func sepByAndSepBy1() {
        #expect(number.sepBy(comma).parseAll("1,22,333") == .success([1, 22, 333]))
        #expect(number.sepBy(comma).parseAll("") == .success([]))
        #expect(expected(number.sepBy1(comma).parseAll("")) == ["number"])
        #expect(offset(number.sepBy(comma).parseAll("1,"), in: "1,") == 2)
    }

    @Test func countIsExact() {
        #expect(digit.count(2).run("123").result == .success(["1", "2"]))
        #expect(expected(digit.count(3).run("12").result) == ["digit"])
        #expect(digit.count(0).run("1").result == .success([]))
    }

    @Test func chainl1IsLeftAssociative() {
        let minus = P<Void>.literal("-").map(const(subtract))
        #expect(number.chainl1(minus).parseAll("10-3-2") == .success(5))
    }

    @Test func chainr1IsRightAssociative() {
        let caret = P<Void>.literal("^").map(const(power))
        #expect(number.chainr1(caret).parseAll("2^3^2") == .success(512))
    }

    @Test func arithmeticWithPrecedenceAndParentheses() {
        @Sendable func expression() -> P<Int> {
            let plus = P<Void>.literal("+").map(const(add))
            let times = P<Void>.literal("*").map(const(multiply))
            let factor = P.alt(number, expression().between(P<Void>.literal("("), P<Void>.literal(")")))
            return factor.chainl1(times).chainl1(plus)
        }
        #expect(expression().parseAll("2+3*4") == .success(14))
        #expect(expression().parseAll("(2+3)*4") == .success(20))
    }

    @Test func variadicZip() {
        let date = P.zip(number, P<Void>.literal("-").seqRight(number), P<Void>.literal("-").seqRight(number))
        let result = date.parseAll("2026-12-19")
        #expect(result.map(\.0) == .success(2_026))
        #expect(result.map(\.1) == .success(12))
        #expect(result.map(\.2) == .success(19))
        #expect(offset(date.parseAll("2026-xx"), in: "2026-xx") == 5)
    }

    @Test func mapErrorToADomainError() {
        struct PortError: Error, Equatable { let offset: Int }
        let text = "port: x"
        let port = P<Void>.literal("port: ")
            .seqRight(number)
            .mapError { PortError(offset: $0.position.map { text.distance(from: text.startIndex, to: $0) } ?? -1) }
        #expect(port.run(Substring(text)).result == .failure(PortError(offset: 6)))
    }
}

@Suite struct ParserLawTests {
    private let inputs: [Substring] = ["", "1", "12a", "a", "9,8"]

    @Test func functorIdentity() {
        for input in inputs {
            #expect(number.map(id).run(input).result == number.run(input).result)
        }
    }

    @Test func functorComposition() {
        let f: @Sendable (Int) -> Int = { $0 + 1 }
        let g: @Sendable (Int) -> String = { "\($0)" }
        for input in inputs {
            #expect(number.map(compose(f, g)).run(input).result == number.map(f).map(g).run(input).result)
        }
    }

    @Test func monadLeftIdentity() {
        let fn: @Sendable (Int) -> P<Int> = { n in digit.count(n).map(\.count) }
        for input in inputs {
            #expect(P.pure(1).flatMap(fn).run(input).result == fn(1).run(input).result)
        }
    }

    @Test func monadRightIdentity() {
        for input in inputs {
            #expect(number.flatMap(P.pure).run(input).result == number.run(input).result)
            #expect(number.flatMap(P.pure).run(input).rest == number.run(input).rest)
        }
    }

    @Test func monadAssociativity() {
        let f: @Sendable (Int) -> P<Int> = { n in comma.map(const(n)) }
        let g: @Sendable (Int) -> P<Int> = { n in number.map { n + $0 } }
        for input in inputs {
            let left = number.flatMap(f).flatMap(g).run(input)
            let right = number.flatMap { f($0).flatMap(g) }.run(input)
            #expect(left.result == right.result)
            #expect(left.rest == right.rest)
        }
    }

    @Test func applicativeMatchesMonad() {
        let pf = P<@Sendable (Int) -> Int>.pure { $0 * 2 }
        for input in inputs {
            #expect(P.apply(pf, number).run(input).result == number.map { $0 * 2 }.run(input).result)
        }
    }
}

@Suite("Parser — oneOf is the left fold of alt") struct OneOfFoldTests {
    private static let branches: [P<String>] = [
        P<Void>.literal("ab").map(const("ab")),
        P<Void>.literal("ac").attempt().map(const("ac")),
        P<Void>.literal("x").seqRight(P<Void>.literal("y")).map(const("xy")),
        P<Character>.satisfy("digit", \.isNumber).map { String($0) },
        P<Void>.literal("a").map(const("a"))
    ]

    @Test(arguments: ["ab", "ac", "a", "xy", "xz", "7", "q", ""])
    func sameResultAndRest(input: String) {
        let looped = P<String>.oneOf(Self.branches[0], Self.branches[1], Self.branches[2], Self.branches[3], Self.branches[4])
        let folded = Self.branches.dropFirst().reduce(Self.branches[0]) { acc, next in P.alt(acc, next) }
        let (loopedResult, loopedRest) = looped.run(Substring(input))
        let (foldedResult, foldedRest) = folded.run(Substring(input))
        #expect(loopedResult == foldedResult)
        #expect(loopedRest == foldedRest)
    }
}
