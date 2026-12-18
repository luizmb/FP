// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

// #127 step 2: running Stateful- and Writer-outer stacks, and lifting one layer into any stack.
// MonadTrans laws, for both directions:
//   lift . pure        == pure
//   lift (m >>= f)     == lift m >>= (lift . f)

private enum Failure: Error, Equatable {
    case odd(Int)
}

private let halve: @Sendable (Int) -> Result<Int, Failure> = { $0.isMultiple(of: 2) ? .success($0 / 2) : .failure(.odd($0)) }

@Suite("Running Stateful- and Writer-outer stacks")
struct RunningTests {
    private let countAndCheck = StatefulTResult<Int, Failure, Int> { state in
        state += 1
        return halve(state)
    }

    @Test func statefulRunReturnsValueAndFinalState() {
        let (value, state) = countAndCheck.run(1)
        #expect(value == .success(1))
        #expect(state == 2)
    }

    @Test func statefulEvalAndExecProjectTheRun() {
        #expect(countAndCheck.eval(2) == .failure(.odd(3)))
        #expect(countAndCheck.exec(2) == 3)
    }

    @Test func statefulClosureInitMatchesStatefulInit() {
        let viaStateful = StatefulTResult<Int, Failure, Int>(Stateful { state in state += 1; return halve(state) })
        #expect(viaStateful.run(5).value == countAndCheck.run(5).value)
        #expect(viaStateful.run(5).state == countAndCheck.run(5).state)
    }

    @Test func writerRunReturnsValueAndLog() {
        let logged = WriterTOptional<[String], Int>(3, log: ["start"])
        #expect(logged.run().value == 3)
        #expect(logged.run().log == ["start"])
    }

    @Test func writerRunAfterBindAppendsLogs() {
        let logged = WriterTOptional<[String], Int>(3, log: ["a"]).flatMap { WriterTOptional($0 * 2, log: ["b"]) }
        #expect(logged.run().value == 6)
        #expect(logged.run().log == ["a", "b"])
    }
}

@Suite("Lifting one layer — MonadTrans laws")
struct LiftingLawTests {
    // MARK: lift . pure == pure

    @Test func liftOfPureIsPure() {
        #expect(ReaderTResult<Int, Failure, Int>.liftInner(.success(4)).run(0) == ReaderTResult<Int, Failure, Int>.pure(4).run(0))
        #expect(ReaderTResult<Int, Failure, Int>.liftOuter(.pure(4)).run(0) == ReaderTResult<Int, Failure, Int>.pure(4).run(0))
        #expect(StatefulTResult<Int, Failure, Int>.liftOuter(.pure(4)).run(7) == (StatefulTResult<Int, Failure, Int>.pure(4).run(7)))
        #expect(ArrayTOptional<Int>.liftOuter([4]).rawValue == ArrayTOptional<Int>.pure(4).rawValue)
        #expect(ArrayTOptional<Int>.liftInner(4).rawValue == ArrayTOptional<Int>.pure(4).rawValue)
        #expect(WriterTOptional<[String], Int>.liftInner(4).run() == WriterTOptional<[String], Int>.pure(4).run())
    }

    // MARK: lift (m >>= f) == lift m >>= (lift . f)

    @Test func liftInnerDistributesOverBind() {
        // ReaderT over Result: Result is the base monad, our inner layer.
        typealias R = ReaderTResult<Int, Failure, Int>
        for start in [8, 6, 3] {
            let m: Result<Int, Failure> = .success(start)
            let lhs = R.liftInner(m.flatMap(halve))
            let rhs = R.liftInner(m).flatMap { R.liftInner(halve($0)) }
            #expect(lhs.run(0) == rhs.run(0))
        }
    }

    @Test func liftOuterDistributesOverBind() {
        // MaybeT over Array: Array is the base monad, our outer layer.
        let m = [1, 2, 3]
        let f: @Sendable (Int) -> [Int] = { [$0, $0 * 10] }
        let lhs = ArrayTOptional<Int>.liftOuter(m.flatMap(f))
        let rhs = ArrayTOptional<Int>.liftOuter(m).flatMap { ArrayTOptional<Int>.liftOuter(f($0)) }
        #expect(lhs.rawValue == rhs.rawValue)
    }

    @Test func liftOuterOfStatefulThreadsTheState() {
        // StateT over Result, lifting the state layer: the state threads, the inner layer succeeds.
        let tick = Stateful<Int, Int> { state in state += 1; return state }
        let lifted = StatefulTResult<Int, Failure, Int>.liftOuter(tick).flatMap { value in
            StatefulTResult<Int, Failure, Int>.liftInner(halve(value))
        }
        #expect(lifted.run(1).value == .success(1))
        #expect(lifted.run(1).state == 2)
        #expect(lifted.run(2).value == .failure(.odd(3)))
    }
}
