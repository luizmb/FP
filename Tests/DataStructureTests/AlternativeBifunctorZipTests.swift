// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Foundation
import Testing

enum AltBoom: Error, Equatable {
    case one
    case two
}

@Suite struct StackAlternativeTests {
    typealias Parser<A: Sendable> = StatefulTResult<Int, AltBoom, A>

    @Test func optionalInnerTakesTheFirstValuePerElement() {
        let lhs = ArrayTOptional<Int>([1, nil, 3])
        let rhs = ArrayTOptional<Int>([0])
        #expect(ArrayTOptional.alt(lhs, rhs).rawValue == [1, 0, 3])
    }

    @Test func optionalInnerEmptyIsIdentity() {
        let stack = ReaderTOptional<Int, Int> { $0 > 0 ? $0 : nil }
        for env in [-1, 0, 4] {
            #expect(ReaderTOptional.alt(.empty, stack).run(env) == stack.run(env))
            #expect(ReaderTOptional.alt(stack, .empty).run(env) == stack.run(env))
        }
    }

    @Test func altIsAssociative() {
        let a = ReaderTOptional<Int, String> { $0 == 1 ? "a" : nil }
        let b = ReaderTOptional<Int, String> { $0 <= 2 ? "b" : nil }
        let c = ReaderTOptional<Int, String>(const("c"))
        for env in 0 ... 3 {
            let left = ReaderTOptional.alt(ReaderTOptional.alt(a, b), c)
            let right = ReaderTOptional.alt(a, ReaderTOptional.alt(b, c))
            #expect(left.run(env) == right.run(env))
        }
    }

    @Test func rhsIsNotBuiltWhenLhsSucceeds() {
        let built = AltCallCounter()
        let fallback: @Sendable () -> ReaderTResult<Int, AltBoom, Int> = {
            built.tick()
            return .pure(0)
        }
        let result = ReaderTResult.alt(.pure(1), fallback())
        #expect(result.run(0) == .success(1))
        #expect(built.ticks == 0)
    }

    @Test func resultInnerFallsBackOnFailure() {
        let failing = ReaderTResult<Int, AltBoom, Int>.throwError(.one)
        #expect(ReaderTResult.alt(failing, .pure(2)).run(0) == .success(2))
        #expect(ReaderTResult.alt(failing, .throwError(.two)).run(0) == .failure(.two))
    }

    @Test func eitherInnerFallsBackOnLeft() {
        let stack = ReaderTEither<Int, String, Int>.alt(.throwError("no"), .pure(5))
        #expect(stack.run(0) == .right(5))
    }

    @Test func validationInnerAccumulatesFailures() {
        let lhs = ReaderTValidation<Int, [String], Int>(const(.failure(["a"])))
        let rhs = ReaderTValidation<Int, [String], Int>(const(.failure(["b"])))
        #expect(ReaderTValidation.alt(lhs, rhs).run(0) == .failure(["a", "b"]))
    }

    @Test func arrayInnerConcatenates() {
        let lhs = ReaderTArray<Int, Int> { [$0] }
        let rhs = ReaderTArray<Int, Int> { [$0 * 10] }
        #expect(ReaderTArray.alt(lhs, rhs).run(2) == [2, 20])
        #expect(ReaderTArray.alt(.empty, lhs).run(2) == [2])
    }

    /// `StatefulTResult` is `s -> (Result, s)`: Haskell's `ExceptT e (State s)`. The state threads
    /// through a failed left side; there's no backtracking.
    @Test func statefulInnerThreadsStateThroughFailure() {
        let consumeThenFail = Parser<Void>.modify { $0 + 1 }.flatMap { Parser<Int>.throwError(.one) }
        let (value, state) = Parser.alt(consumeThenFail, Parser<Int>.get).run(0)
        #expect(value == .success(1))
        #expect(state == 1)
    }

    @Test func outerAlternativeUsesTheOuterLayer() {
        let lhs = EitherTArray<String, Int>(.left("no"))
        let rhs = EitherTArray<String, Int>(.right([1, 2]))
        #expect(EitherTArray.alt(lhs, rhs).rawValue == .right([1, 2]))
        let writers = ArrayTWriter<[String], Int>([Writer(1, ["a"])])
        #expect(ArrayTWriter.alt(writers, writers).rawValue.map(\.value) == [1, 1])
        #expect(ArrayTWriter<[String], Int>.empty.rawValue.isEmpty)
    }
}

@Suite struct StackBifunctorTests {
    @Test func resultInnerKeepsResultArgumentOrder() {
        let ok = ReaderTResult<Int, AltBoom, Int>.pure(2).bimap(String.init, const(AltBoom.two))
        #expect(ok.run(0) == .success("2"))
        let failed = ReaderTResult<Int, AltBoom, Int>.throwError(.one).bimap(String.init, const(AltBoom.two))
        #expect(failed.run(0) == .failure(.two))
    }

    @Test func eitherInnerMapsLeftThenRight() {
        let stack = ReaderTEither<Int, String, Int>.throwError("bad").bimap(\.count, String.init)
        #expect(stack.run(0) == .left(3))
    }

    @Test func validationInnerMapsErrorsThenValue() {
        let stack = ReaderTValidation<Int, [String], Int>(const(.failure(["x"])))
            .bimap({ $0.map { $0.uppercased() } }, String.init)
        #expect(stack.run(0) == .failure(["X"]))
    }

    @Test func bimapIdentityChangesNothing() {
        let stack = StatefulTEither<Int, String, Int>.pure(4)
        #expect(stack.bimap(id, id).eval(0) == stack.eval(0))
    }

    @Test func bimapComposes() {
        let stack = EitherTResult<String, AltBoom, Int>(.right(.success(3)))
        let f: @Sendable (Int) -> Int = { $0 + 1 }
        let g: @Sendable (Int) -> String = { "\($0)" }
        let keep: @Sendable (AltBoom) -> AltBoom = id
        let composed = stack.bimap(compose(f, g), keep)
        let separate = stack.bimap(f, keep).bimap(g, keep)
        #expect(composed.rawValue == separate.rawValue)
    }
}

@Suite struct StackZipTests {
    @Test func zipPairsValues() {
        let pair = ReaderTResult<Int, AltBoom, Int>.asks { $0 }.zip(.asks { "\($0)" })
        #expect(pair.run(7).map(\.0) == .success(7))
        #expect(pair.run(7).map(\.1) == .success("7"))
    }

    @Test func zipWithIsLiftA2() {
        let lhs = ArrayTOptional<Int>([1, 2])
        let rhs = ArrayTOptional<Int>([10, nil])
        #expect(lhs.zipWith(rhs, +).rawValue == ArrayTOptional<Int>.liftA2(+)(lhs, rhs).rawValue)
    }

    @Test func zipRunsLeftToRight() {
        let first = StatefulTResult<[String], AltBoom, Int>.state { (1, $0 + ["first"]) }
        let second = StatefulTResult<[String], AltBoom, Int>.state { (2, $0 + ["second"]) }
        #expect(first.zipWith(second, +).exec([]) == ["first", "second"])
    }

    @Test func zipShortCircuitsOnFailure() {
        let failing = ReaderTResult<Int, AltBoom, Int>.throwError(.one)
        #expect(failing.zipWith(.pure(1), +).run(0) == .failure(.one))
    }

    @Test func validationInnerZipAccumulates() {
        let lhs = ReaderTValidation<Int, [String], Int>(const(.failure(["a"])))
        let rhs = ReaderTValidation<Int, [String], Int>(const(.failure(["b"])))
        #expect(lhs.zipWith(rhs, +).run(0) == .failure(["a", "b"]))
    }
}

// Test-only invocation counter. `@unchecked Sendable` is sound: every access goes
// through `lock`.
private final class AltCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0

    var ticks: Int { lock.withLock { calls } }
    func tick() { lock.withLock { calls += 1 } }
}
