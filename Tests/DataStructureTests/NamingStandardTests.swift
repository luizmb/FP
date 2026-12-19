// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

// The naming standard on the base types (#127): run / state, throwError / catchError, and traverse
// into every target applicative.

private struct Odd: Error, Equatable {
    let value: Int
}

private func even(_ value: Int) -> Either<Odd, Int> {
    value.isMultiple(of: 2) ? .right(value) : .left(Odd(value: value))
}

private func evenValidated(_ value: Int) -> Validation<[Int], Int> {
    value.isMultiple(of: 2) ? .success(value) : .failure([value])
}

@Suite("Naming standard — running and state") struct RunningNamingTests {
    @Test func runOnEveryLayer() {
        #expect(Reader<Int, Int> { $0 + 1 }.run(1) == 2)
        let counted = Stateful<Int, String>.state { ("n\($0)", $0 + 1) }.run(4)
        #expect(counted.value == "n4")
        #expect(counted.state == 5)
        let written = Writer(3, ["three"]).run()
        #expect(written.value == 3)
        #expect(written.log == ["three"])
    }

    @Test func stateIsGetThenPut() {
        let viaState = Stateful<Int, Int>.state { ($0 * 2, $0 + 1) }
        let viaGetPut = Stateful<Int, Int>.get.flatMap { s in Stateful<Int, Void>.put(s + 1).map(const(s * 2)) }
        #expect(viaState.run(5) == viaGetPut.run(5))
    }
}

@Suite("Naming standard — errors") struct ErrorNamingTests {
    @Test func throwThenCatchIsTheHandler() {
        #expect(Either<Odd, Int>.throwError(Odd(value: 1)).catchError { .right($0.value * 10) } == .right(10))
        #expect(Result<Int, Odd>.throwError(Odd(value: 1)).catchError { .success($0.value * 10) } == .success(10))
        #expect(Int?.throwError().catchError { 7 } == 7)
    }

    @Test func catchKeepsASuccess() {
        #expect(Either<Odd, Int>.right(2).catchError { .right($0.value) } == .right(2))
        #expect(Result<Int, Odd>.success(2).catchError { .success($0.value) } == .success(2))
        #expect(Int?.some(2).catchError { 7 } == 2)
    }
}

@Suite("Naming standard — traversals") struct TraversalNamingTests {
    @Test func intoEitherStopsAtTheFirstLeft() {
        #expect([2, 3, 5].traverse(even) == .left(Odd(value: 3)))
        #expect([2, 4].traverse(even) == .right([2, 4]))
        #expect(Int?.none.traverse(even) == .right(nil))
        #expect(Writer(4, ["w"]).traverse(even).right?.value == 4)
        #expect(Validation<[Int], Int>.failure([9]).traverse(even) == .right(.failure([9])))
        #expect(Either<String, Int>.left("l").traverse(even) == .right(.left("l")))
    }

    @Test func intoValidationAccumulates() {
        #expect([1, 2, 3].traverse(evenValidated) == .failure([1, 3]))
        #expect([2, 4].traverse(evenValidated) == .success([2, 4]))
        #expect(Int?.some(3).traverse(evenValidated) == .failure([3]))
        #expect(Writer(3, ["w"]).traverse(evenValidated).failure == [3])
        #expect(Either<String, Int>.right(2).traverse(evenValidated) == .success(.right(2)))
        #expect(Validation<[Int], Int>.success(5).traverse(evenValidated) == .failure([5]))
    }

    @Test func resultIntoResultKeepsTheInnerFailure() {
        let failed = Result<Int, Odd>.failure(Odd(value: 1)).traverse { Result<Int, Odd>.success($0) }
        #expect(failed == .success(.failure(Odd(value: 1))))
        #expect(Result<Int, Odd>.success(3).traverse { Result<Int, Odd>.failure(Odd(value: $0)) } == .failure(Odd(value: 3)))
    }

    @Test func nonEmptyIntoArrayGivesEveryCombination() {
        let combinations = NonEmpty(head: 1, tail: [2]).traverse { [$0, $0 * 10] }.map(\.toArray)
        #expect(combinations == [[1, 2], [1, 20], [10, 2], [10, 20]])
    }

    @Test func coreStacksTraverseIntoDataStructureTargets() {
        let stack = ArrayTOptional<Int>(rawValue: [2, nil, 4])
        #expect(stack.traverse(even).map(\.rawValue) == .right([2, nil, 4]))
        #expect(ArrayTOptional<Int>(rawValue: [1, nil, 3]).traverse(evenValidated).failure == [1, 3])
    }
}
