// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

private typealias G<V> = Gen<SplitMix64, V>
private typealias Bytes<A: Sendable> = Codec<ArraySlice<UInt8>, ParseError<Int>, A>
private typealias Text<A: Sendable> = Codec<Substring, ParseError<String.Index>, A>

/// Prints `value`, then parses the whole output back.
private func roundTrips<Input, A: Equatable>(_ codec: Codec<Input, ParseError<Input.Index>, A>, _ value: A) -> Bool
where Input.Index: Sendable {
    (try? codec.print(value).flatMap(codec.parseAll).get()) == value
}

/// The failure, or `nil` on success.
private func failure<A, Position>(_ result: Result<A, ParseError<Position>>) -> ParseError<Position>? {
    switch result {
    case .success:
        nil

    case let .failure(error):
        error
    }
}

@Suite("Codec — byte primitives")
struct CodecBytePrimitivesTests {
    @Test func integersByEndianness() {
        #expect(Bytes<UInt16>.integer(.big).parseAll([0x01, 0x02]) == .success(0x0102))
        #expect(Bytes<UInt16>.integer(.little).parseAll([0x01, 0x02]) == .success(0x0201))
        #expect(Bytes<UInt32>.integer(.big).print(0xCAFE_BABE) == .success([0xCA, 0xFE, 0xBA, 0xBE]))
        #expect(Bytes<UInt32>.integer(.little).print(0xCAFE_BABE) == .success([0xBE, 0xBA, 0xFE, 0xCA]))
        #expect(Bytes<Int16>.integer(.big).parseAll([0xFF, 0xFE]) == .success(-2))
    }

    @Test func integersRoundTrip() {
        let values = G.int(in: Int(Int16.min) ... Int(Int16.max))
        forAll(values) { roundTrips(Bytes<Int16>.integer(.big), Int16($0)) && roundTrips(Bytes<Int16>.integer(.little), Int16($0)) }
        forAll(G.uint64()) { roundTrips(Bytes<UInt64>.integer(.big), $0) && roundTrips(Bytes<UInt64>.integer(.little), $0) }
    }

    @Test func shortInputFails() {
        #expect(Bytes<UInt32>.integer(.big).parseAll([0x01]) == .failure(ParseError(at: 0, expected: ["4-byte integer"])))
    }

    @Test func lengthPrefixedRoundTrips() {
        let blob = Bytes<ArraySlice<UInt8>>.rest.lengthPrefixed(by: Bytes<UInt16>.integer(.big))
        #expect(blob.print([0xCA, 0xFE]) == .success([0x00, 0x02, 0xCA, 0xFE]))
        #expect(blob.parseAll([0x00, 0x02, 0xCA, 0xFE]) == .success([0xCA, 0xFE]))
        let lengths = G.int(in: 0 ... 40)
        forAll(lengths) { count in roundTrips(blob, ArraySlice((0 ..< count).map { UInt8(truncatingIfNeeded: $0) })) }
    }

    @Test func lengthPrefixRefusesWhatDoesntFit() {
        let blob = Bytes<ArraySlice<UInt8>>.rest.lengthPrefixed(by: Bytes<UInt8>.next)
        #expect(blob.print(ArraySlice(repeating: 0, count: 256)) == .failure(ParseError(expected: ["a length that fits UInt8"])))
    }

    @Test func lengthPrefixedConsumesExactlyTheLength() {
        let pair = Bytes<UInt8>.next.lengthPrefixed(by: Bytes<UInt8>.next)
        #expect(pair.parseAll([0x02, 0x07, 0x08]) == .failure(ParseError(at: 2, expected: ["end of isolated input"])))
    }

    @Test func countPrefixedRoundTrips() {
        let shorts = Bytes<UInt16>.integer(.little).countPrefixed(by: Bytes<UInt8>.next)
        #expect(shorts.print([1, 2]) == .success([0x02, 0x01, 0x00, 0x02, 0x00]))
        #expect(shorts.parseAll([0x02, 0x01, 0x00, 0x02, 0x00]) == .success([1, 2]))
    }

    @Test func isolateChecksThePrintedLength() {
        let three = Bytes<ArraySlice<UInt8>>.rest.isolate(3)
        #expect(three.print([1, 2, 3]) == .success([1, 2, 3]))
        #expect(three.print([1, 2]) == .failure(ParseError(expected: ["3 elements"])))
    }
}

@Suite("Codec — text primitives")
struct CodecTextPrimitivesTests {
    @Test func integers() {
        #expect(Text<Int>.integer().parseAll("-42") == .success(-42))
        #expect(Text<Int>.integer().print(-42) == .success("-42"))
        #expect(Text<UInt8>.integer(radix: 16).parseAll("ff") == .success(255))
        #expect(failure(Text<UInt8>.integer().parseAll("256")) == ParseError(at: "256".startIndex, expected: ["UInt8 in range"]))
        #expect(failure(Text<UInt8>.integer().parseAll("-1")) != nil)
        forAll(G.int(in: -1_000_000 ... 1_000_000)) { roundTrips(Text<Int>.integer(), $0) }
    }

    @Test func doubles() {
        #expect(Text<Double>.double.parseAll("-1.5e-3") == .success(-0.0015))
        #expect(Text<Double>.double.parseAll("2") == .success(2))
        #expect(failure(Text<Double>.double.print(.infinity)) == ParseError(expected: ["a finite number"]))
        forAll(G.double(in: -1e12 ... 1e12)) { roundTrips(Text<Double>.double, $0) }
    }

    @Test func doubleStopsBeforeADanglingDot() {
        let (result, rest) = Text<Double>.double.parse("3.x")
        #expect(result == .success(3))
        #expect(rest == ".x")
    }

    @Test func characters() {
        #expect(Text<Character>.digit.parseAll("7") == .success("7"))
        #expect(failure(Text<Character>.letter.print("1")) == ParseError(expected: ["letter"]))
        #expect(Text<Character>.space.parseAll("\t") == .success("\t"))
    }

    @Test func separators() {
        let words = Text<String>.string(while: get(\.isLetter)).sepBy(Text<Void>.spaces1)
        #expect(words.parseAll("a  bc\tdef") == .success(["a", "bc", "def"]))
        #expect(words.print(["a", "bc", "def"]) == .success("a bc def"))
        let padded = Text<Void>.spaces.seqRight(Text<Int>.integer())
        #expect(padded.parseAll("   7") == .success(7))
        #expect(padded.print(7) == .success("7"))
    }

    @Test func lines() {
        let rows = Text<Int>.integer().sepBy(Text<Void>.newline)
        #expect(rows.parseAll("1\r\n2\n3") == .success([1, 2, 3]))
        #expect(rows.print([1, 2, 3]) == .success("1\n2\n3"))
    }

    @Test func stringRefusesWhatItCouldntParse() {
        #expect(failure(Text<String>.string(while: get(\.isLetter)).print("a1")) != nil)
    }
}
