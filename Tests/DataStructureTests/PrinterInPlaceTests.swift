// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Foundation
import Testing

// Printers write straight to the output. A failure part way must still leave no trace, over every kind
// of output, and the classic printer's own `product` / `sum` / `combine` must obey the laws that hold
// through `Convert`.

private enum PrintError: Error, Equatable {
    case negative(Int)
}

private typealias G<V> = Gen<SplitMix64, V>
private let intGen = G.int(in: -20...20)

/// Appends one element, then fails.
private func half<Output: RangeReplaceableCollection & Sendable>(_ element: Output.Element) -> Printer<Output, PrintError, Int, Int>
where Output.Element: Sendable {
    Printer { value, output in
        output.append(element)
        return .failure(.negative(value))
    }
}

private func whole<Output: RangeReplaceableCollection & Sendable>(_ element: Output.Element) -> Printer<Output, PrintError, Int, Int>
where Output.Element: Sendable {
    Printer { value, output in
        output.append(element)
        return .success(value)
    }
}

/// Checks that a failed print, and a failed branch of a choice, leave `initial` as it was.
private func leavesNoTrace<Output: RangeReplaceableCollection & Sendable & Equatable>(_ initial: Output, _ element: Output.Element) -> Bool
where Output.Element: Sendable {
    typealias P = Printer<Output, PrintError, Int, Int>
    let partial: P = whole(element).flatMap(const(half(element)))
    let good: P = whole(element)
    let expected = initial + CollectionOfOne(element)
    var output = initial
    let failure = partial.print(1, into: &output)
    return failure == .failure(.negative(1))
        && output == initial
        && P.alt(partial, good).run(1, appendingTo: initial).output == expected
        && P.oneOf(partial, partial, good).run(1, appendingTo: initial).output == expected
        && P.oneOf(partial, partial).run(1, appendingTo: initial).output == initial
        && partial.catchError(const(good)).run(1, appendingTo: initial).output == expected
}

@Suite("Printer — a failure leaves no trace") struct PrinterRestoreTests {
    @Test func overArraysAndData() {
        #expect(leavesNoTrace([1, 2, 3], 9))
        #expect(leavesNoTrace([Int](), 9))
        #expect(leavesNoTrace(ContiguousArray([1, 2]), 9))
        #expect(leavesNoTrace(Data([1, 2]), 9))
    }

    @Test func overSlices() {
        #expect(leavesNoTrace([1, 2, 3, 4, 5][1 ..< 3], 9))
        #expect(leavesNoTrace(Data([1, 2, 3, 4])[1 ..< 3], 9))
        #expect(leavesNoTrace("héllo wörld".dropFirst(2).dropLast(3), "x"))
    }

    @Test(arguments: ["", "abc", "é🇵🇹👩‍👩‍👧"])
    func overStrings(_ initial: String) {
        #expect(leavesNoTrace(initial, "x"))
        #expect(leavesNoTrace(Substring(initial), "🇱🇺"))
    }

    @Test func whenTheAppendedCharacterJoinsTheLastOne() {
        // The accent becomes part of the "e" while it's there.
        #expect(leavesNoTrace("cafe", "\u{301}"))
        #expect(leavesNoTrace(Substring("cafe"), "\u{301}"))
        #expect(leavesNoTrace("\r", "\n"))
    }

    @Test func theStackCarriesOnlyWhatWasPrinted() {
        let stack = Printer<String, PrintError, Int, Int>.alt(half("x"), whole("y"))(4)
        var output = ">"
        if case let .success(written) = stack.rawValue { written.log.runEndoMut(&output) }
        #expect(output == ">y")
    }
}

@Suite("Printer — repetition and prefixes") struct PrinterRepetitionTests {
    private typealias Bytes<A: Sendable> = Codec<ArraySlice<UInt8>, ParseError<Int>, A>
    private let small = Bytes<UInt8>.satisfy("small") { $0 < 100 }

    @Test func separatorsGoBetweenElements() {
        let list = small.sepBy(Bytes<Void>.literal([0xFF]))
        #expect(list.print([]) == .success([]))
        #expect(list.print([1]) == .success([1]))
        #expect(list.print([1, 2, 3]) == .success([1, 0xFF, 2, 0xFF, 3]))
    }

    @Test func aRefusedElementFailsTheWholeList() {
        var output: ArraySlice<UInt8> = [7]
        #expect(small.many().printer.print([1, 2, 200], into: &output) == .failure(ParseError(expected: ["small"])))
        #expect(output == [7])
        #expect(small.sepBy(Bytes<Void>.literal([0])).printer.print([1, 200], into: &output) == .failure(ParseError(expected: ["small"])))
        #expect(output == [7])
    }

    @Test func prefixesMeasureTheBodyAlone() {
        let blob = Bytes<ArraySlice<UInt8>>.rest.lengthPrefixed(by: small)
        var output: ArraySlice<UInt8> = [7]
        #expect(blob.printer.print([8, 9], into: &output) == .success([8, 9]))
        #expect(output == [7, 2, 8, 9])
        #expect(blob.print(ArraySlice(repeating: 0, count: 100)) == .failure(ParseError(expected: ["small"])))
        #expect(small.many().countPrefixed(by: small).print([[1, 2], [3]]) == .success([2, 1, 2, 3]))
        #expect(small.many().isolate(2).print([1]) == .failure(ParseError(expected: ["2 elements"])))
    }
}

// MARK: - The classic printer's own combinators

private typealias Classic<U: Sendable> = ClassicPrinter<String, PrintError, U>

private func classic(_ text: @escaping @Sendable (Int) -> String?) -> Classic<Int> {
    Classic<Int> { value, output in
        output += "#"
        guard let text = text(value) else { return .failure(.negative(value)) }
        output += text
        return .success(())
    }
}

private let natural = classic { $0 < 0 ? nil : "\($0)" }
private let binary = classic { String($0, radix: 2) }
private let sign = classic { $0 < 0 ? "-" : "+" }

private func printed<U>(_ printer: Classic<U>, _ value: U) -> Result<String, PrintError> {
    let (result, output) = printer.run(value, appendingTo: "")
    return result.map(const(output))
}

@Suite("Printer — classic combinators in place") struct PrinterClassicInPlaceTests {
    @Test func productIsAssociative() {
        let leftNested = natural.product(binary).product(sign).contramap { (t: (Int, (Int, Int))) in ((t.0, t.1.0), t.1.1) }
        let rightNested = natural.product(binary.product(sign))
        forAll(intGen, intGen, intGen) { a, b, c in printed(leftNested, (a, (b, c))) == printed(rightNested, (a, (b, c))) }
    }

    @Test func combineIsAssociativeWithIdentity() {
        let leftNested = Classic<Int>.combine(.combine(natural, binary), sign)
        let rightNested = Classic<Int>.combine(natural, .combine(binary, sign))
        forAll(intGen) { a in printed(leftNested, a) == printed(rightNested, a) }
        forAll(intGen) { a in printed(Classic<Int>.combine(.identity, natural), a) == printed(natural, a) }
        forAll(intGen) { a in printed(Classic<Int>.combine(natural, .identity), a) == printed(natural, a) }
    }

    @Test func mconcatIsTheFoldOfCombine() {
        let folded = Classic<Int>.combine(.combine(natural, binary), sign)
        forAll(intGen) { a in printed(mconcat([natural, binary, sign]), a) == printed(folded, a) }
        #expect(printed(mconcat([Classic<Int>]()), 1) == .success(""))
    }

    @Test func combineIsProductOnTheDiagonal() {
        let diagonal = natural.product(binary).contramap { (a: Int) in (a, a) }
        forAll(intGen) { a in printed(Classic<Int>.combine(natural, binary), a) == printed(diagonal, a) }
    }

    @Test func sumPrintsWithTheSideItHolds() {
        let chosen = natural.sum(binary)
        forAll(intGen) { a in
            printed(chosen, .left(a)) == printed(natural, a) && printed(chosen, .right(a)) == printed(binary, a)
        }
    }

    @Test func agreesWithTheConvertView() {
        forAll(intGen, intGen) { a, b in
            printed(natural.product(binary), (a, b)) == printed(Classic<(Int, Int)>(natural.classic.product(binary.classic)), (a, b))
        }
        forAll(intGen) { a in
            printed(Classic<Int>.combine(natural, sign), a) == printed(Classic<Int>(Convert.combine(natural.classic, sign.classic)), a)
        }
    }
}
