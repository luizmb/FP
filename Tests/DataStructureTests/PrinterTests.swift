// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

// ReaderTResult's product / sum (Divisible / Decidable over a monoidal output), and the classic
// Printer (V == Void) built from the same Converts. Laws checked over generated inputs.

private typealias G<V> = Gen<SplitMix64, V>

private enum PrintError: Error, Equatable {
    case negative(Int)
}

private let intGen = G.int(in: -20...20)

/// Prints an `Int` in decimal, failing on negatives.
private let natural = Convert<Int, String, PrintError> { $0 < 0 ? .failure(.negative($0)) : .success("\($0)") }
/// Prints an `Int` in binary, never failing.
private let binary = Convert<Int, String, PrintError> { .success(String($0, radix: 2)) }
/// Prints an `Int` as a sign, never failing.
private let sign = Convert<Int, String, PrintError> { .success($0 < 0 ? "-" : "+") }

@Suite("Convert — divisible laws")
struct ConvertDivisibleLawTests {
    @Test func productIsAssociative() {
        let leftNested = natural.product(binary).product(sign).contramap { (t: (Int, (Int, Int))) in ((t.0, t.1.0), t.1.1) }
        let rightNested = natural.product(binary.product(sign))
        forAll(intGen, intGen, intGen) { a, b, c in leftNested.run((a, (b, c))) == rightNested.run((a, (b, c))) }
    }

    @Test func identityIsNeutralForProduct() {
        let empty = Convert<Void, String, PrintError>.identity
        let leftUnit = empty.product(natural).contramap { (a: Int) in ((), a) }
        let rightUnit = natural.product(empty).contramap { (a: Int) in (a, ()) }
        forAll(intGen) { a in leftUnit.run(a) == natural.run(a) && rightUnit.run(a) == natural.run(a) }
    }

    @Test func appendIsProductOnTheDiagonal() {
        let diagonal = natural.product(binary).contramap { (a: Int) in (a, a) }
        forAll(intGen) { a in Convert.combine(natural, binary).run(a) == diagonal.run(a) }
    }

    @Test func sumPrintsWithTheSideItHolds() {
        let either: G<Either<Int, Int>> = G.one(of: NonEmpty(head: intGen.map(Either.left), tail: [intGen.map(Either.right)]))
        let chosen = natural.sum(binary)
        forAll(either) { value in
            chosen.run(value) == value.match(caseLeft: natural.run, caseRight: binary.run)
        }
    }

    @Test func contramapIdentity() {
        forAll(intGen) { a in natural.contramap(id).run(a) == natural.run(a) }
    }
}

@Suite("Convert — divisible behaviour")
struct ConvertDivisibleTests {
    @Test func productAppendsLeftFirst() {
        #expect(natural.product(binary).run((3, 5)) == .success("3101"))
    }

    @Test func productFailsOnTheLeftFirst() {
        #expect(natural.product(natural).run((-1, -2)) == .failure(.negative(-1)))
        #expect(natural.product(natural).run((1, -2)) == .failure(.negative(-2)))
    }

    @Test func sumPicksTheBranch() {
        let chosen = natural.sum(binary)
        #expect(chosen.run(.left(-3)) == .failure(.negative(-3)))
        #expect(chosen.run(.right(-3)) == .success("-11"))
    }

    @Test func productThenContramapPrintsAStruct() {
        struct Header { let version: Int; let flags: Int }
        let header = natural.product(binary).contramap { (h: Header) in (h.version, h.flags) }
        #expect(header.run(Header(version: 1, flags: 6)) == .success("1110"))
    }
}

// MARK: - Printer (the struct)

private typealias Log = EndoMut<String>
private typealias Classic<U: Sendable> = ClassicPrinter<String, PrintError, U>

/// The classic form of a `Convert` into `String`: a `Convert` into the log that appends it.
private func appending(_ convert: Convert<Int, String, PrintError>) -> Convert<Int, Log, PrintError> {
    convert.map { piece in Log { $0 += piece } }
}

private let naturalPrinter = Classic<Int>(appending(natural))
private let binaryPrinter = Classic<Int>(appending(binary))
private let signPrinter = Classic<Int>(appending(sign))

private func printed<U>(_ printer: Classic<U>, _ value: U) -> Result<String, PrintError> {
    let (result, output) = printer.run(value, appendingTo: "")
    return result.map(const(output))
}

@Suite("Printer — classic (V == Void) through Convert")
struct PrinterClassicLawTests {
    @Test func matchesTheConvertItWasBuiltFrom() {
        forAll(intGen) { a in printed(naturalPrinter, a) == natural.run(a) }
    }

    @Test func classicRoundTrips() {
        forAll(intGen) { a in printed(Classic<Int>(naturalPrinter.classic), a) == printed(naturalPrinter, a) }
    }

    @Test func productIsAssociative() {
        let leftNested = Classic<((Int, Int), Int)>(naturalPrinter.classic.product(binaryPrinter.classic).product(signPrinter.classic))
            .contramap { (t: (Int, (Int, Int))) in ((t.0, t.1.0), t.1.1) }
        let rightNested = Classic<(Int, (Int, Int))>(naturalPrinter.classic.product(binaryPrinter.classic.product(signPrinter.classic)))
        forAll(intGen, intGen, intGen) { a, b, c in printed(leftNested, (a, (b, c))) == printed(rightNested, (a, (b, c))) }
    }

    @Test func identityIsNeutral() {
        let leftUnit = Classic<Int>(Convert.combine(.identity, naturalPrinter.classic))
        let rightUnit = Classic<Int>(Convert.combine(naturalPrinter.classic, .identity))
        forAll(intGen) { a in printed(leftUnit, a) == printed(naturalPrinter, a) }
        forAll(intGen) { a in printed(rightUnit, a) == printed(naturalPrinter, a) }
    }

    @Test func appendPrintsWithBoth() {
        let both = Classic<Int>(Convert.combine(naturalPrinter.classic, binaryPrinter.classic))
        forAll(intGen) { a in printed(both, a) == natural.run(a).flatMap { left in binary.run(a).map { left + $0 } } }
    }

    @Test func sumPrintsWithTheSideItHolds() {
        let either: G<Either<Int, Int>> = G.one(of: NonEmpty(head: intGen.map(Either.left), tail: [intGen.map(Either.right)]))
        let chosen = Classic<Either<Int, Int>>(naturalPrinter.classic.sum(binaryPrinter.classic))
        forAll(either) { value in
            printed(chosen, value) == value.match(caseLeft: natural.run, caseRight: binary.run)
        }
    }
}

@Suite("Printer — value side")
struct PrinterValueTests {
    private typealias P<U: Sendable, V: Sendable> = Printer<String, PrintError, U, V>

    /// Prints an Int in decimal and produces it.
    private let decimal = P<Int, Int> { value in
        value >= 0 ? P<Int, Int>.write(value) { $0 += "\(value)" } : P<Int, Int>.failing(.negative(value))
    }

    private func stars(_ count: Int) -> P<Int, Int> {
        P<Int, Int>(const(P<Int, Int>.write(count * 2) { $0 += String(repeating: "*", count: Swift.max(count, 0)) }))
    }

    @Test func functorIdentity() {
        forAll(intGen) { a in
            let mapped = decimal.map(id).run(a, appendingTo: "")
            let direct = decimal.run(a, appendingTo: "")
            return mapped.result == direct.result && mapped.output == direct.output
        }
    }

    @Test func functorComposition() {
        let f: @Sendable (Int) -> Int = { $0 + 1 }
        let g: @Sendable (Int) -> String = { "\($0)" }
        forAll(intGen) { a in
            let composed: Result<String, PrintError> = decimal.map(compose(f, g)).run(a, appendingTo: "").result
            let separate: Result<String, PrintError> = decimal.map(f).map(g).run(a, appendingTo: "").result
            return composed == separate
        }
    }

    @Test func monadLeftIdentity() {
        forAll(intGen) { a in
            let bound = P<Int, Int>.pure(a).flatMap(stars).run(0, appendingTo: "")
            let direct = stars(a).run(0, appendingTo: "")
            return bound.result == direct.result && bound.output == direct.output
        }
    }

    @Test func monadRightIdentity() {
        forAll(intGen) { a in
            let bound = decimal.flatMap { P<Int, Int>.pure($0) }.run(a, appendingTo: "")
            let direct = decimal.run(a, appendingTo: "")
            return bound.result == direct.result && bound.output == direct.output
        }
    }

    @Test func flatMapUsesTheProducedValue() {
        #expect(decimal.flatMap(stars).run(3, appendingTo: ">").output == ">3***")
    }

    @Test func comapCanRefuse() {
        let onlyEven = decimal.comap { (value: Int) in value.isMultiple(of: 2) ? .success(value) : .failure(.negative(value)) }
        #expect(onlyEven.run(4, appendingTo: "").output == "4")
        #expect(onlyEven.run(3, appendingTo: "").result == .failure(.negative(3)))
    }

    @Test func failedPrintAppendsNothing() {
        let partial = decimal.flatMap(const(P<Int, Int>.throwError(.negative(0))))
        let (result, output) = partial.run(5, appendingTo: "x")
        #expect(result == .failure(.negative(0)))
        #expect(output == "x")
    }

    @Test func altDiscardsTheFailedSide() {
        let partial = decimal.flatMap(const(P<Int, Int>.throwError(.negative(0))))
        let (result, output) = P<Int, Int>.alt(partial, decimal).run(5, appendingTo: "")
        #expect(result == .success(5))
        #expect(output == "5")
    }

    @Test func theStackIsAWriter() {
        let stack = decimal(7)
        #expect(stack.listen().rawValue.map(get(\.value.0)) == .success(7))
        var output = ""
        if case let .success(written) = stack.rawValue { written.log.runEndoMut(&output) }
        #expect(output == "7")
    }
}
