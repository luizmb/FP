// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

// MFunctor on the stacks (#127 step 6): `hoistInner` changes the inner layer through a natural
// transformation and keeps the outer one; the lifting property wraps the result back into a stack.

private typealias G<A> = Gen<SplitMix64, A>

private struct Missing: Error, Equatable {}

private let maybeInt: G<Int?> = .frequency(NonEmpty(
    head: (3, G<Int>.int(in: -50 ... 50).map(Optional.some)),
    tail: [(1, G<Int?>.pure(nil))]
))
private let optionals: G<[Int?]> = maybeInt.array(ofCount: G<Int>.int(in: 0 ... 8))

@Sendable private func required(_ value: Int?) -> Result<Int, Missing> {
    value.map(Result.success) ?? .failure(Missing())
}

@Sendable private func asEither(_ result: Result<Int, Missing>) -> Either<Missing, Int> {
    switch result {
    case let .success(value):
        .right(value)

    case let .failure(error):
        .left(error)
    }
}

@Suite("MFunctor — hoistInner laws") struct HoistLawTests {
    @Test func identity() {
        forAll(optionals) { raw in
            ArrayTOptional(rawValue: raw).hoistInner { $0 }.arrayT.rawValue == raw
        }
    }

    @Test func composition() {
        forAll(optionals) { raw in
            let stack = ArrayTOptional(rawValue: raw)
            let inOneStep = stack.hoistInner { asEither(required($0)) }
            let inTwoSteps = stack.hoistInner(required).arrayT.hoistInner(asEither)
            return inOneStep == inTwoSteps
        }
    }

    @Test func changesTheInnerLayerKind() {
        let stack = ArrayTOptional<Int>(rawValue: [1, nil, 3])
        let results: ArrayTResult<Missing, Int> = stack.hoistInner(required).arrayT
        #expect(results.rawValue == [.success(1), .failure(Missing()), .success(3)])
        #expect(results.map { $0 * 2 }.rawValue == [.success(2), .failure(Missing()), .success(6)])
    }

    @Test func keepsTheOuterEffect() {
        let reader = ReaderTOptional<Int, Int>(rawValue: Reader { $0 > 0 ? $0 : nil })
        let hoisted: ReaderTResult<Int, Missing, Int> = reader.hoistInner(required).readerT
        #expect(hoisted(2) == .success(2))
        #expect(hoisted(0) == .failure(Missing()))
    }
}
