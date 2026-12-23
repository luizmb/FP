// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Foundation
import Testing

// Biparser laws (Xia, Orchard and Wang): a monad in the value both directions produce, and
// contravariant in what the printer consumes. Two biparsers are equal when they parse every input
// and print every value the same way: same result, same remaining input, same printed value and
// output.

private typealias B<U: Sendable, V: Sendable> = Biparser<Substring, ParseError<String.Index>, U, V>
private typealias G<A> = Gen<SplitMix64, A>

private struct Observation<V: Equatable>: Equatable {
    let parsed: Result<V, ParseError<String.Index>>
    let rest: Substring
    let printed: Result<V, ParseError<String.Index>>
    let output: Substring
}

private func observe<V: Equatable>(_ biparser: B<Int, V>, _ input: Substring, _ value: Int) -> Observation<V> {
    let (parsed, rest) = biparser.parse(input)
    let (printed, output) = biparser.printer.run(value, appendingTo: "")
    return Observation(parsed: parsed, rest: rest, printed: printed, output: output)
}

private struct NotANumber: Error {}

private let digits = PartialIso<[Character], Int, NotANumber>(
    apply: { chars in Int(String(chars)).map(Result.success) ?? .failure(NotANumber()) },
    unapply: { number in number >= 0 ? .success(Array(String(number))) : .failure(NotANumber()) }
)
private let number: B<Int, Int> = B<Character, Character>.digit.some().map(digits, expecting: "number")

/// A dependent continuation: a number, then that many `x`s (printing `x`s for the printed number).
@Sendable private func xs(_ count: Int) -> B<Int, Int> {
    B<Void, Void>.literal(Substring(String(repeating: "x", count: count % 4)))
        .comap(const(.success(())))
        .map(const(count))
}

private let characters = G<Character>.character(in: NonEmpty(head: "1", tail: Array("23x,")))
private let inputs: G<Substring> = G<String>.string(of: characters, count: G<Int>.int(in: 0 ... 6)).map { Substring($0) }
private let values = G<Int>.int(in: -3 ... 300)

@Suite("Biparser — laws") struct BiparserLawTests {
    @Test func functorIdentity() {
        forAll(inputs, values) { input, value in
            observe(number.map(CoreFP.id), input, value) == observe(number, input, value)
        }
    }

    @Test func functorComposition() {
        let double: @Sendable (Int) -> Int = { $0 * 2 }
        let describe: @Sendable (Int) -> String = { "n\($0)" }
        forAll(inputs, values) { input, value in
            observe(number.map(double).map(describe), input, value) == observe(number.map { describe(double($0)) }, input, value)
        }
    }

    @Test func monadLeftIdentity() {
        forAll(inputs, values, G<Int>.int(in: 0 ... 9)) { input, value, seed in
            observe(B<Int, Int>.pure(seed).flatMap(xs), input, value) == observe(xs(seed), input, value)
        }
    }

    @Test func monadRightIdentity() {
        forAll(inputs, values) { input, value in
            observe(number.flatMap { B<Int, Int>.pure($0) }, input, value) == observe(number, input, value)
        }
    }

    @Test func monadAssociativity() {
        let more: @Sendable (Int) -> B<Int, Int> = { count in B<Void, Void>.literal(",").comap(const(.success(()))).map(const(count + 1)) }
        forAll(inputs, values) { input, value in
            observe(number.flatMap(xs).flatMap(more), input, value) == observe(number.flatMap { xs($0).flatMap(more) }, input, value)
        }
    }

    @Test func comapIdentity() {
        forAll(inputs, values) { input, value in
            observe(number.comap { .success($0) }, input, value) == observe(number, input, value)
        }
    }

    @Test func comapComposition() {
        let positive: @Sendable (Int) -> Result<Int, ParseError<String.Index>> = {
            $0 > 0 ? .success($0) : .failure(ParseError(expected: ["positive"]))
        }
        let halved: @Sendable (Int) -> Result<Int, ParseError<String.Index>> = { .success($0 / 2) }
        forAll(inputs, values) { input, value in
            observe(number.comap(positive).comap(halved), input, value)
                == observe(number.comap { halved($0).flatMap(positive) }, input, value)
        }
    }
}

@Suite("Biparser — projections and exactly") struct BiparserProjectionTests {
    @Test func decoderReadsTheWholeInput() {
        #expect(number.decoder("42") == .success(42))
        #expect(number.decoder("42x").isFailure)
    }

    @Test func encoderPrintsIntoANewOutput() {
        #expect(number.encoder(42) == .success("42"))
        #expect(number.encoder(-1).isFailure)
    }

    @Test func exactlyPrintsOnlyItsValue() {
        let zero = B<Int, Int>.exactly(0)
        #expect(zero.parse("rest").result == .success(0))
        #expect(zero.print(0) == .success(""))
        #expect(zero.print(1) == .failure(ParseError(expected: ["0"])))
    }

    @Test func monadicPureAcceptsAnything() {
        #expect(B<Int, Int>.pure(0).print(1) == .success(""))
    }
}

@Suite("Role aliases") struct RoleAliasTests {
    @Test func byteAndStringAliasesAreTheGeneralTypes() {
        let byte: ByteCodec<UInt8, ParseError<Int>> = .token
        let encoder: ByteEncoder<UInt8, ParseError<Int>> = byte.encoder.map(Array.init)
        let decoder: ByteDecoder<UInt8, ParseError<Int>> = byte.decoder
        #expect(encoder(7) == .success([7]))
        #expect(decoder([7]) == .success(7))

        let word: StringParser<Substring, ParseError<String.Index>> = .prefix(while: get(\.isLetter))
        #expect(word.run("ab1").result == .success("ab"))
    }

    @Test func dataFactoriesBuildDecodersAndEncoders() {
        struct Echo: DataDecoderFactory, DataEncoderFactory {
            func dataDecoder<Output: Decodable & SendableMetatype>(for _: Output.Type) -> DataDecoder<Output> {
                Convert { data in .failure(.dataCorrupted(.init(codingPath: [], debugDescription: "\(data.count) bytes"))) }
            }

            func dataEncoder<Input: Encodable & SendableMetatype>(for _: Input.Type) -> DataEncoder<Input> {
                Convert(const(.success(Data([1]))))
            }
        }
        #expect((try? Echo().dataEncoder(for: Int.self)(3).get()) == Data([1]))
        #expect(Echo().dataDecoder(for: Int.self)(Data()).isFailure)
    }
}

private extension Result {
    var isFailure: Bool {
        switch self {
        case .success:
            false

        case .failure:
            true
        }
    }
}
