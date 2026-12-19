// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

// Traversable / Foldable on the stacks (#127 step 5). A stack traverses outer layer first, through
// both layers' own `traverse`, into the applicatives both layers support.

private typealias G<A> = Gen<SplitMix64, A>

private struct Odd: Error, Equatable {
    let value: Int
}

private let maybeInt: G<Int?> = .frequency(NonEmpty(
    head: (3, G<Int>.int(in: -50 ... 50).map(Optional.some)),
    tail: [(1, G<Int?>.pure(nil))]
))
private let optionals: G<[Int?]> = maybeInt.array(ofCount: G<Int>.int(in: 0 ... 8))

private func evenOrFail(_ value: Int) -> Result<Int, Odd> {
    value.isMultiple(of: 2) ? .success(value) : .failure(Odd(value: value))
}

@Suite("Traversable stacks — laws") struct TraversableStackLawTests {
    @Test func identity() {
        forAll(optionals) { raw in
            ArrayTOptional(rawValue: raw).traverse { Optional.some($0) }.map(\.rawValue) == .some(raw)
        }
    }

    @Test func sequenceIsTraverseOfIdentity() {
        forAll(optionals) { raw in
            let wrapped = ArrayTOptional(rawValue: raw.map { $0.map(evenOrFail) })
            return wrapped.sequence().map(\.rawValue) == wrapped.traverse { $0 }.map(\.rawValue)
        }
    }

    @Test func traverseMapsEveryValueWhenNothingFails() {
        forAll(optionals) { raw in
            ArrayTOptional(rawValue: raw).traverse { Result<Int, Odd>.success($0 * 2) }.map(\.rawValue)
                == .success(raw.map { $0.map { $0 * 2 } })
        }
    }

    @Test func traverseStopsAtTheFirstFailureOuterLayerFirst() {
        let stack = ArrayTOptional<Int>(rawValue: [2, nil, 3, 5])
        #expect(stack.traverse(evenOrFail).map(\.rawValue) == .failure(Odd(value: 3)))
    }

    @Test func foldMapVisitsValuesInTraversalOrder() {
        forAll(optionals) { raw in
            ArrayTOptional(rawValue: raw).foldMap { [$0] } == raw.compactMap(CoreFP.id)
        }
    }
}

@Suite("Traversable stacks — targets") struct TraversableStackTargetTests {
    @Test func intoArrayGivesEveryCombination() {
        let stack = OptionalTArray<Int>(rawValue: [1, 2])
        let combinations = stack.traverse { [$0, $0 * 10] }.map(\.rawValue)
        #expect(combinations == [[1, 2], [1, 20], [10, 2], [10, 20]])
    }

    @Test func intoValidationAccumulatesEveryFailure() {
        let values = NonEmpty<Result<Int, Odd>>(head: .success(1), tail: [.failure(Odd(value: 0)), .success(3), .success(4)])
        let stack = NonEmptyTResult(rawValue: values)
        let validated = stack.traverse { value in
            value.isMultiple(of: 2) ? Validation<[Int], Int>.success(value) : .failure([value])
        }
        #expect(validated.map(\.rawValue).failure == [1, 3])
    }

    @Test func intoEitherKeepsTheInnerFailures() {
        let stack = NonEmptyTResult<Odd, Int>(rawValue: NonEmpty(head: .success(2), tail: [.failure(Odd(value: 9))]))
        let traversed = stack.traverse { Either<String, Int>.right($0 + 1) }.map(\.rawValue)
        #expect(traversed.right.map(\.toArray) == [.success(3), .failure(Odd(value: 9))])
    }

    @Test func writerOuterTraversesItsValueAndKeepsTheLog() {
        let stack = WriterTOptional<[String], Int>(rawValue: Writer(4, ["logged"]))
        let traversed = stack.traverse { Result<Int, Odd>.success($0 + 1) }
        #expect(traversed.map(\.rawValue.value) == .success(5))
        #expect(traversed.map(\.rawValue.log) == .success(["logged"]))
        #expect(stack.foldMap { [$0] } == [4])
    }

    @Test func emptyLayersFoldToTheIdentity() {
        #expect(ArrayTOptional<Int>(rawValue: []).foldMap { [$0] } == [])
        #expect(OptionalTArray<Int>(rawValue: nil).foldMap { [$0] } == [])
        #expect(EitherTArray<String, Int>(rawValue: .left("no")).foldMap { [$0] } == [])
    }
}
