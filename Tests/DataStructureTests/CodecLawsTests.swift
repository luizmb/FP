// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

// The round-trip law helper reports each way a codec can break the laws.

private typealias C<A: Sendable> = Codec<Substring, ParseError<String.Index>, A>

private struct NotANumber: Error {}

private func digits(printing shown: @escaping @Sendable (Int) -> Int) -> PartialIso<[Character], Int, NotANumber> {
    PartialIso(
        apply: { chars in Int(String(chars)).map(Result.success) ?? .failure(NotANumber()) },
        unapply: { number in number >= 0 ? .success(Array(String(shown(number)))) : .failure(NotANumber()) }
    )
}

private let number = C<Character>.digit.some().map(digits(printing: { $0 }), expecting: "number")

private func kind(_ violation: RoundTripViolation<Substring, ParseError<String.Index>, Int>?) -> String {
    switch violation {
    case .none:
        "holds"

    case .unprintable:
        "unprintable"

    case .unparseable:
        "unparseable"

    case .leftover:
        "leftover"

    case .changed:
        "changed"

    case .unreprintable:
        "unreprintable"

    case .reprinted:
        "reprinted"
    }
}

@Suite("Codec round-trip laws") struct CodecLawsTests {
    @Test func aLawfulCodecHolds() {
        #expect(kind(number.printParseViolation(42)) == "holds")
        #expect(kind(number.parsePrintViolation("42 and more")) == "holds")
        #expect(kind(number.parsePrintViolation("not a number")) == "holds")
    }

    @Test func printThenParseViolations() {
        let trailing = C<Int>(parser: number.parser, printer: number.seqLeft(C<Void>.literal(";")).printer)
        let offByOne = C<Character>.digit.some().map(digits(printing: { $0 + 1 }), expecting: "number")
        let digitsOnly = C<Int>(parser: C<Void>.literal("#").seqRight(number).parser, printer: number.printer)

        #expect(kind(number.printParseViolation(-1)) == "unprintable")
        #expect(kind(digitsOnly.printParseViolation(7)) == "unparseable")
        #expect(trailing.printParseViolation(5) == .leftover(5, printed: "5;", rest: ";"))
        #expect(offByOne.printParseViolation(5) == .changed(5, printed: "6", parsedBack: 6))
    }

    @Test func parseThenPrintViolations() {
        let refusesZero = number
            .comap { (value: Int) -> Result<Int, ParseError<String.Index>> in
                value == 0 ? .failure(ParseError(expected: ["non-zero"])) : .success(value)
            }
        let offByOne = C<Character>.digit.some().map(digits(printing: { $0 + 1 }), expecting: "number")

        #expect(kind(refusesZero.parsePrintViolation("0")) == "unreprintable")
        #expect(offByOne.parsePrintViolation("5!") == .reprinted(input: "5!", parsed: 5, printed: "6"))
    }

    @Test func generatedValuesReplayFromTheSeed() {
        let offByOne = C<Character>.digit.some().map(digits(printing: { $0 + 1 }), expecting: "number")
        let values = Gen<SplitMix64, Int>.int(in: 0 ... 1_000)
        let first = offByOne.printParseViolation(forAll: values, using: SplitMix64(seed: 7))

        #expect(kind(first) == "changed")
        #expect(offByOne.printParseViolation(forAll: values, using: SplitMix64(seed: 7)) == first)
        #expect(number.printParseViolation(forAll: values, using: SplitMix64(seed: 7)) == nil)
    }
}
