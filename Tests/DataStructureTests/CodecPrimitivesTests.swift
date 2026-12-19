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

@Suite("Codec — prefixes and isolation")
struct CodecPrefixTests {
    @Test func lengthPrefixedRoundTrips() {
        let blob = Bytes<ArraySlice<UInt8>>.rest.lengthPrefixed(by: Bytes<UInt8>.token)
        #expect(blob.print([0xCA, 0xFE]) == .success([0x02, 0xCA, 0xFE]))
        #expect(blob.parseAll([0x02, 0xCA, 0xFE]) == .success([0xCA, 0xFE]))
        let lengths = G.int(in: 0 ... 40)
        forAll(lengths) { count in roundTrips(blob, ArraySlice((0 ..< count).map { UInt8(truncatingIfNeeded: $0) })) }
    }

    @Test func lengthPrefixRefusesWhatDoesntFit() {
        let blob = Bytes<ArraySlice<UInt8>>.rest.lengthPrefixed(by: Bytes<UInt8>.token)
        #expect(blob.print(ArraySlice(repeating: 0, count: 256)) == .failure(ParseError(expected: ["a length that fits UInt8"])))
    }

    @Test func lengthPrefixedConsumesExactlyTheLength() {
        let pair = Bytes<UInt8>.token.lengthPrefixed(by: Bytes<UInt8>.token)
        #expect(pair.parseAll([0x02, 0x07, 0x08]) == .failure(ParseError(at: 2, expected: ["end of isolated input"])))
    }

    @Test func countPrefixedRoundTrips() {
        let pairs = Bytes<UInt8>.token.countPrefixed(by: Bytes<UInt8>.token)
        #expect(pairs.print([7, 8]) == .success([0x02, 0x07, 0x08]))
        #expect(pairs.parseAll([0x02, 0x07, 0x08]) == .success([7, 8]))
        #expect(failure(pairs.parseAll([0x03, 0x07])) != nil)
    }

    @Test func isolateChecksThePrintedLength() {
        let three = Bytes<ArraySlice<UInt8>>.rest.isolate(3)
        #expect(three.print([1, 2, 3]) == .success([1, 2, 3]))
        #expect(three.print([1, 2]) == .failure(ParseError(expected: ["3 elements"])))
    }
}

@Suite("Codec — text primitives")
struct CodecTextPrimitivesTests {
    @Test func characters() {
        #expect(Text<Character>.digit.parseAll("7") == .success("7"))
        #expect(failure(Text<Character>.letter.print("1")) == ParseError(expected: ["letter"]))
        #expect(Text<Character>.space.parseAll("\t") == .success("\t"))
    }

    @Test func separators() {
        let words = Text<String>.string(while: get(\.isLetter)).sepBy(Text<Void>.spaces1)
        #expect(words.parseAll("a  bc\tdef") == .success(["a", "bc", "def"]))
        #expect(words.print(["a", "bc", "def"]) == .success("a bc def"))
        let padded = Text<Void>.spaces.seqRight(Text<Character>.digit)
        #expect(padded.parseAll("   7") == .success("7"))
        #expect(padded.print("7") == .success("7"))
    }

    @Test func lines() {
        let rows = Text<Character>.digit.sepBy(Text<Void>.newline)
        #expect(rows.parseAll("1\r\n2\n3") == .success(["1", "2", "3"]))
        #expect(rows.print(["1", "2", "3"]) == .success("1\n2\n3"))
    }

    @Test func stringRefusesWhatItCouldntParse() {
        #expect(failure(Text<String>.string(while: get(\.isLetter)).print("a1")) != nil)
    }
}
