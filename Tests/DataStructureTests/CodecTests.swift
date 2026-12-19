// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

private typealias C<A: Sendable> = Codec<Substring, ParseError<String.Index>, A>
private typealias Bytes<A: Sendable> = Codec<ArraySlice<UInt8>, ParseError<Int>, A>

private struct NotANumber: Error {}

private let digits = PartialIso<[Character], Int, NotANumber>(
    apply: { chars in Int(String(chars)).map(Result.success) ?? .failure(NotANumber()) },
    unapply: { number in number >= 0 ? .success(Array(String(number))) : .failure(NotANumber()) }
)
private let digit = C<Character>.satisfy("digit", \.isNumber)
private let int = digit.some().map(digits, expecting: "non-negative number")
private let comma = C<Void>.literal(",")

private enum Route: Equatable {
    case home
    case episode(Int)
    case search(Substring)
}

private let homePrism = Prism<Route, Void>(
    preview: { if case .home = $0 { () } else { nil } },
    review: const(.home)
)
private let episodePrism = Prism<Route, Int>(
    preview: { if case let .episode(id) = $0 { id } else { nil } },
    review: Route.episode
)
private let searchPrism = Prism<Route, Substring>(
    preview: { if case let .search(query) = $0 { query } else { nil } },
    review: Route.search
)

private let router = C<Route>.oneOf(
    C<Void>.literal("/home").map(homePrism.partial(), expecting: "home"),
    C<Void>.literal("/episodes/").seqRight(int).map(episodePrism.partial(), expecting: "episode"),
    C<Void>.literal("/search?q=").seqRight(C<Substring>.rest).map(searchPrism.partial(), expecting: "search")
)

private func printed<A>(_ result: Result<Substring, ParseError<A>>) -> String? {
    (try? result.get()).map(String.init)
}

@Suite struct CodecRoundTripTests {
    @Test func intRoundTrips() {
        forAll(Gen<SplitMix64, Int>.int(in: 0 ... 1_000_000)) { value in
            int.print(value).flatMap(int.parseAll) == .success(value)
        }
    }

    @Test func listRoundTripsBothWays() {
        let list = int.sepBy(comma)
        forAll(Gen<SplitMix64, Int>.int(in: 0 ... 999).array(ofCount: Gen<SplitMix64, Int>.int(in: 0 ... 6))) { values in
            list.print(values).flatMap(list.parseAll) == .success(values)
        }
        for text in ["", "1", "1,22,333"] {
            #expect(printed(list.parseAll(Substring(text)).flatMap(list.print)) == text)
        }
    }

    @Test func routerParsesAndPrints() {
        #expect(router.parseAll("/episodes/42") == .success(.episode(42)))
        #expect(router.parseAll("/home") == .success(.home))
        #expect(router.parseAll("/search?q=swift") == .success(.search("swift")))
        #expect(printed(router.print(.episode(7))) == "/episodes/7")
        #expect(printed(router.print(.search("fp"))) == "/search?q=fp")
        for route in [Route.home, .episode(0), .episode(123), .search("a b")] {
            #expect(router.print(route).flatMap(router.parseAll) == .success(route))
        }
    }

    @Test func routerReportsEveryExpectedPrefix() {
        guard case let .failure(error) = router.parseAll("/nope") else {
            Issue.record("expected a failure")
            return
        }
        #expect(error.expected == ["/home", "/episodes/", "/search?q="])
    }

    @Test func printingFailureIsReported() {
        guard case let .failure(error) = router.print(.episode(-1)) else {
            Issue.record("expected a failure")
            return
        }
        #expect(error.expected.contains("non-negative number"))
    }

    @Test func lengthPrefixedBytesWithComapAndFlatMap() {
        let field = Bytes<UInt8>.token
            .comap { (bytes: ArraySlice<UInt8>) in
                UInt8(exactly: bytes.count).map(Result.success) ?? .failure(ParseError(at: 0, expected: ["at most 255 bytes"]))
            }
            .flatMap { count in Bytes<ArraySlice<UInt8>>.prefix(Int(count)) }
        #expect(field.print([0xCA, 0xFE]).map(Array.init) == .success([2, 0xCA, 0xFE]))
        let (result, rest) = field.parse([2, 0xCA, 0xFE, 9])
        #expect(result.map(Array.init) == .success([0xCA, 0xFE]))
        #expect(rest == [9])
        #expect(field.print(ArraySlice(repeating: 0, count: 300)).map(Array.init) != .success([]))
    }

    @Test func recursiveFormatThroughLazy() {
        let deeper = PartialIso<Int, Int, ParseError<String.Index>>(
            apply: { .success($0 + 1) },
            unapply: { $0 > 0 ? .success($0 - 1) : .failure(ParseError(at: "".startIndex)) }
        )
        @Sendable func nested() -> C<Int> {
            C.alt(
                C<Void>.literal("(").seqRight(C.lazy(nested)).seqLeft(C<Void>.literal(")")).map(deeper),
                .pure(0)
            )
        }
        #expect(nested().parseAll("((()))") == .success(3))
        #expect(printed(nested().print(3)) == "((()))")
        #expect(printed(nested().print(0)) == "")
    }
}

@Suite struct CodecCombinatorTests {
    @Test func zipPrintsBothHalves() {
        let pair = int.seqLeft(C<Void>.literal("x")).zip(int)
        let result = pair.parseAll("3x4")
        #expect(result.map(\.0) == .success(3))
        #expect(result.map(\.1) == .success(4))
        #expect(printed(pair.print((3, 4))) == "3x4")
    }

    @Test func optionalPrintsNothingForNil() {
        let sign = C<Void>.literal("-").optional()
        #expect(printed(sign.print(nil)) == "")
        #expect(printed(sign.print(())) == "-")
        #expect(sign.parseAll("").map { $0 == nil } == .success(true))
    }

    @Test func countPrintsExactly() {
        #expect(printed(digit.count(2).print(["1", "2"])) == "12")
        #expect(printed(digit.count(2).print(["1"])) == nil)
    }

    @Test func satisfyRefusesToPrintAMismatch() {
        #expect(printed(digit.print("a")) == nil)
        #expect(printed(digit.many().print(["1", "2"])) == "12")
        #expect(printed(digit.some().print([])) == "")
    }

    @Test func prefixPrimitives() {
        let word = C<Substring>.prefix(while: \.isLetter)
        #expect(printed(word.print("abc")) == "abc")
        #expect(printed(word.print("ab1")) == nil)
        #expect(printed(C<Substring>.prefix(2).print("ab")) == "ab")
        #expect(printed(C<Substring>.prefix(2).print("abc")) == nil)
    }

    @Test func altPrintsTheFirstBranchThatAccepts() {
        let letterOrDigit = C.alt(C<Character>.satisfy("letter", \.isLetter), digit)
        #expect(printed(letterOrDigit.print("7")) == "7")
        #expect(printed(letterOrDigit.print("!")) == nil)
    }

    @Test func emptyAndEnd() {
        #expect(printed(C<Int>.empty.print(1)) == nil)
        #expect(printed(C<Void>.end.print(())) == "")
        #expect((try? C<Void>.end.parseAll("").get()) != nil)
    }

    @Test func mapAndMapErrorOnTheValueSide() {
        let doubled = int.map { $0 * 2 }
        #expect(doubled.parseAll("21") == .success(42))
        #expect(doubled.print(21).map(String.init) == .success("21"))
        struct Wrapped: Error {}
        #expect((try? int.mapError(const(Wrapped())).parse("x").result.get()) == nil)
    }

    @Test func expectingRelabelsBothDirections() {
        // Not `guard case let` over both failures: the Windows 6.3 compiler's SIL verifier crashes on it.
        let labelled = digit.expecting("a digit")
        #expect(expectations(labelled.parse("x").result) == ["a digit"])
        #expect(expectations(labelled.print("x")) == ["a digit"])
    }

    @Test func throwErrorFailsBothDirections() {
        let failing = C<Int>.throwError(ParseError(at: "".startIndex, expected: ["nothing"]))
        #expect(printed(failing.print(1)) == nil)
        #expect((try? failing.parse("1").result.get()) == nil)
    }
}

/// What a failure expected; nothing on success.
private func expectations<A>(_ result: Result<A, ParseError<String.Index>>) -> [String] {
    switch result {
    case .success:
        []

    case let .failure(error):
        error.expected
    }
}
