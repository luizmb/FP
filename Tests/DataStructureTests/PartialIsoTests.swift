// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

// Partial-iso laws (Rendel and Ostermann 2010), checked over generated inputs:
//   apply(a) == .success(b)  ⇒  unapply(b) == .success(a)
//   unapply(b) == .success(a)  ⇒  apply(a) == .success(b)
// Inputs include values where a direction fails, so the laws are checked on both sides of the domain.

private typealias G<V> = Gen<SplitMix64, V>

private enum RangeError: Error, Equatable {
    case negative(Int)
    case tooLarge(UInt)
    case mismatch
}

private let intGen = G.int(in: -50...50)
private let uintGen = G.int(in: 0...100).map { UInt($0) }
private let eitherGen: G<Either<Int, String>> = G.one(of: NonEmpty(
    head: intGen.map { Either<Int, String>.left($0) },
    tail: [G.string(of: .letter(), count: G.int(in: 0...3)).map { Either<Int, String>.right($0) }]
))

/// `Int` ↔ `UInt`: fails on negative ints and on uints past `Int.max`.
private let positive = PartialIso<Int, UInt, RangeError>(
    apply: { UInt(exactly: $0).map(Result.success) ?? .failure(.negative($0)) },
    unapply: { Int(exactly: $0).map(Result.success) ?? .failure(.tooLarge($0)) }
)

/// `UInt` ↔ `UInt`, doubling: fails on odd values backwards.
private let doubled = PartialIso<UInt, UInt, RangeError>(
    apply: { .success($0 * 2) },
    unapply: { $0.isMultiple(of: 2) ? .success($0 / 2) : .failure(.tooLarge($0)) }
)

private let negate = Iso<Int, Int>(get: { -$0 }, reverseGet: { -$0 })

private func succeeds<V: Equatable>(_ result: Result<V, some Error>, with value: V) -> Bool {
    switch result {
    case let .success(found):
        found == value

    case .failure:
        false
    }
}

private func lawsHold<A: Equatable, B: Equatable>(
    _ iso: PartialIso<A, B, some Error>,
    _ ga: G<A>,
    _ gb: G<B>,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    forAll(ga, sourceLocation: sourceLocation) { a in
        switch iso.apply(a) {
        case let .success(b):
            succeeds(iso.unapply(b), with: a)

        case .failure:
            true
        }
    }
    forAll(gb, sourceLocation: sourceLocation) { b in
        switch iso.unapply(b) {
        case let .success(a):
            succeeds(iso.apply(a), with: b)

        case .failure:
            true
        }
    }
}

@Suite("PartialIso — laws")
struct PartialIsoLawTests {
    @Test func handWritten() {
        lawsHold(positive, intGen, uintGen)
    }

    @Test func inverted() {
        lawsHold(positive.inverted, uintGen, intGen)
    }

    @Test func composed() {
        lawsHold(positive.compose(doubled), intGen, uintGen)
    }

    @Test func composedWithIso() {
        lawsHold(negate.compose(positive), intGen, uintGen)
        lawsHold(positive.inverted.compose(negate), uintGen, intGen)
    }

    @Test func identity() {
        lawsHold(PartialIso<Int, Int, RangeError>.identity, intGen, intGen)
    }

    @Test func liftedIso() {
        let lifted: PartialIso<Int, Int, RangeError> = negate.partial()
        lawsHold(lifted, intGen, intGen)
    }

    @Test func liftedPrism() {
        let left: PartialIso<Int, Either<Int, String>, RangeError> = Either<Int, String>.prism.left.partial(mismatch: const(.mismatch))
        lawsHold(left, intGen, eitherGen)
    }

    @Test func mapErrorKeepsTheLaws() {
        lawsHold(positive.mapError(const(RangeError.mismatch)), intGen, uintGen)
    }

    @Test func sum() {
        let summed = positive.sum(doubled)
        let leftGen: G<Either<Int, UInt>> = G.one(of: NonEmpty(head: intGen.map(Either.left), tail: [uintGen.map(Either.right)]))
        let rightGen: G<Either<UInt, UInt>> = G.one(of: NonEmpty(head: uintGen.map(Either.left), tail: [uintGen.map(Either.right)]))
        lawsHold(summed, leftGen, rightGen)
    }

    @Test func product() {
        let paired = positive.product(doubled)
        forAll(intGen, uintGen) { a, c in
            switch paired.apply((a, c)) {
            case let .success((b, d)):
                paired.unapply((b, d)).map { $0 == a && $1 == c } == .success(true)

            case .failure:
                true
            }
        }
        forAll(uintGen, uintGen) { b, d in
            switch paired.unapply((b, d)) {
            case let .success((a, c)):
                paired.apply((a, c)).map { $0 == b && $1 == d } == .success(true)

            case .failure:
                true
            }
        }
    }
}

@Suite("PartialIso — behaviour")
struct PartialIsoTests {
    @Test func directionsFailWithTheirOwnErrors() {
        #expect(positive.apply(-1) == .failure(.negative(-1)))
        #expect(positive.unapply(UInt.max) == .failure(.tooLarge(.max)))
    }

    @Test func compositionFailsAtTheFirstFailingStep() {
        let composed = positive.compose(doubled)
        #expect(composed.apply(-2) == .failure(.negative(-2)))
        #expect(composed.unapply(3) == .failure(.tooLarge(3)))
        #expect(composed.unapply(8) == .success(4))
    }

    @Test func liftedPrismReviewsForwardAndPreviewsBackward() {
        let left = Either<Int, String>.prism.left.partial(mismatch: const(RangeError.mismatch))
        #expect(left.apply(3) == .success(.left(3)))
        #expect(left.unapply(.left(3)) == .success(3))
        #expect(left.unapply(.right("x")) == .failure(.mismatch))
    }

    @Test func productFailsOnTheLeftFirst() {
        let paired = positive.product(positive)
        #expect(paired.apply((-1, -2)).map(const(true)) == .failure(.negative(-1)))
        #expect(paired.apply((1, -2)).map(const(true)) == .failure(.negative(-2)))
    }

    @Test func sumPicksTheBranch() {
        let summed = positive.sum(doubled)
        #expect(summed.apply(.left(2)) == .success(.left(2)))
        #expect(summed.apply(.right(2)) == .success(.right(4)))
        #expect(summed.unapply(.right(3)) == .failure(.tooLarge(3)))
    }

    @Test func mapErrorChangesBothDirections() {
        let collapsed = positive.mapError(const(RangeError.mismatch))
        #expect(collapsed.apply(-1) == .failure(.mismatch))
        #expect(collapsed.unapply(.max) == .failure(.mismatch))
    }
}

@Suite("PartialIso — CaseMismatch")
struct CaseMismatchTests {
    @Test func defaultPartialCarriesTheUnmatchedValue() {
        let left = Either<Int, String>.prism.left.partial()
        #expect(left.apply(1) == .success(.left(1)))
        #expect(left.unapply(.left(1)) == .success(1))
        #expect(left.unapply(.right("x")) == .failure(CaseMismatch(value: .right("x"))))
    }

    @Test func defaultPartialKeepsTheLaws() {
        lawsHold(Either<Int, String>.prism.left.partial(), intGen, eitherGen)
    }

    @Test func mapErrorIntoADomainError() {
        let left = Either<Int, String>.prism.left.partial().mapError(const(RangeError.mismatch))
        #expect(left.unapply(.right("x")) == .failure(.mismatch))
    }
}
