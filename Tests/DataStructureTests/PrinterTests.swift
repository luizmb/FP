// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

// Printer = Convert read as a printer: contravariant in its input, monoidal in its output.
// Divisible / Decidable laws, checked over generated inputs.

private typealias G<V> = Gen<SplitMix64, V>

private enum PrintError: Error, Equatable {
    case negative(Int)
}

private let intGen = G.int(in: -20...20)

/// Prints an `Int` in decimal, failing on negatives.
private let natural = Printer<Int, PrintError, String> { $0 < 0 ? .failure(.negative($0)) : .success("\($0)") }
/// Prints an `Int` in binary, never failing.
private let binary = Printer<Int, PrintError, String> { .success(String($0, radix: 2)) }
/// Prints an `Int` as a sign, never failing.
private let sign = Printer<Int, PrintError, String> { .success($0 < 0 ? "-" : "+") }

@Suite("Printer — laws")
struct PrinterLawTests {
    @Test func productIsAssociative() {
        let leftNested = natural.product(binary).product(sign).contramap { (t: (Int, (Int, Int))) in ((t.0, t.1.0), t.1.1) }
        let rightNested = natural.product(binary.product(sign))
        forAll(intGen, intGen, intGen) { a, b, c in leftNested.run((a, (b, c))) == rightNested.run((a, (b, c))) }
    }

    @Test func identityIsNeutralForProduct() {
        let empty = Printer<Void, PrintError, String>.identity
        let leftUnit = empty.product(natural).contramap { (a: Int) in ((), a) }
        let rightUnit = natural.product(empty).contramap { (a: Int) in (a, ()) }
        forAll(intGen) { a in leftUnit.run(a) == natural.run(a) && rightUnit.run(a) == natural.run(a) }
    }

    @Test func appendIsProductOnTheDiagonal() {
        let diagonal = natural.product(binary).contramap { (a: Int) in (a, a) }
        forAll(intGen) { a in Printer.combine(natural, binary).run(a) == diagonal.run(a) }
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

@Suite("Printer — behaviour")
struct PrinterTests {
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
