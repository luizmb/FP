// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

enum MtlBoom: Error, Equatable {
    case one
    case two(String)
}

@Suite struct MonadReaderLawTests {
    typealias Stack<A: Sendable> = ReaderTResult<Int, MtlBoom, A>

    @Test func askReturnsTheEnvironment() {
        #expect(Stack<Int>.ask.run(7) == .success(7))
    }

    @Test func asksProjectsTheEnvironment() {
        #expect(Stack<String>.asks { "\($0 * 2)" }.run(21) == .success("42"))
    }

    @Test func localWithIdentityChangesNothing() {
        let stack = Stack<Int>.asks { $0 + 1 }
        for env in [-3, 0, 5] {
            #expect(stack.local { $0 }.run(env) == stack.run(env))
        }
    }

    @Test func localOfAskIsAsks() {
        for env in [-3, 0, 5] {
            #expect(Stack<Int>.ask.local { $0 * 10 }.run(env) == Stack<Int>.asks { $0 * 10 }.run(env))
        }
    }

    @Test func localComposes() {
        let stack = Stack<Int>.ask
        let f: @Sendable (Int) -> Int = { $0 + 1 }
        let g: @Sendable (Int) -> Int = { $0 * 3 }
        #expect(stack.local(g).local(f).run(2) == stack.local { g(f($0)) }.run(2))
    }

    @Test func localOnlyAffectsItsOwnScope() {
        let program = Stack<Int>.ask.local { $0 * 100 }.flatMap { inner in Stack<Int>.asks { inner + $0 } }
        #expect(program.run(2) == .success(202))
    }

    @Test func readerTEitherAsk() {
        #expect(ReaderTEither<String, Int, String>.ask.run("env") == .right("env"))
    }

    @Test func readerTValidationLocal() {
        let stack = ReaderTValidation<Int, [String], Int>.asks { $0 }.local { $0 + 1 }
        #expect(stack.run(1) == .success(2))
    }
}

@Suite struct MonadStateLawTests {
    typealias Stack<A: Sendable> = StatefulTResult<Int, MtlBoom, A>

    @Test func getReturnsTheState() {
        let (value, state) = Stack<Int>.get.run(4)
        #expect(value == .success(4))
        #expect(state == 4)
    }

    @Test func putThenGetReturnsWhatWasPut() {
        let program = Stack<Void>.put(9).flatMap { Stack<Int>.get }
        let (value, state) = program.run(0)
        #expect(value == .success(9))
        #expect(state == 9)
    }

    @Test func getThenPutChangesNothing() {
        let program = Stack<Int>.get.flatMap(Stack<Void>.put)
        #expect(program.exec(5) == 5)
    }

    @Test func putTwiceKeepsTheLast() {
        let twice = Stack<Void>.put(1).flatMap { Stack<Void>.put(2) }
        #expect(twice.exec(0) == Stack<Void>.put(2).exec(0))
    }

    @Test func modifyTransformsTheState() {
        #expect(Stack<Void>.modify { $0 * 3 }.exec(4) == 12)
    }

    @Test func getsProjectsWithoutChangingState() {
        let (value, state) = Stack<String>.gets(String.init).run(8)
        #expect(value == .success("8"))
        #expect(state == 8)
    }

    @Test func stateReadsAndReplacesInOneStep() {
        let (value, state) = Stack<String>.state { ("was \($0)", $0 + 1) }.run(1)
        #expect(value == .success("was 1"))
        #expect(state == 2)
    }

    @Test func statefulTOptionalCounter() {
        let tick = StatefulTOptional<Int, Void>.modify { $0 + 1 }
        let program = tick.flatMap { tick }.flatMap { StatefulTOptional<Int, Int>.get }
        #expect(program.eval(0) == 2)
    }

    @Test func statefulTArrayPutAndGet() {
        let program = StatefulTArray<String, Void>.put("x")
        #expect(program.exec("") == "x")
    }
}

@Suite struct MonadWriterLawTests {
    @Test func tellOnWriterOuter() {
        let program = WriterTResult<[String], MtlBoom, Void>.tell(["a"])
            .flatMap { WriterTResult<[String], MtlBoom, Void>.tell(["b"]) }
        let (value, log) = program.run()
        #expect((try? value.get()) != nil)
        #expect(log == ["a", "b"])
    }

    @Test func tellIdentityLogsNothing() {
        let (_, log) = WriterTResult<[String], MtlBoom, Void>.tell([]).run()
        #expect(log.isEmpty)
    }

    @Test func listenPairsValueAndLog() {
        let program = WriterTResult<[String], MtlBoom, Int>(.success(3), log: ["x"]).listen()
        let (value, log) = program.run()
        #expect(value.map(\.0) == .success(3))
        #expect(value.map(\.1) == .success(["x"]))
        #expect(log == ["x"])
    }

    @Test func censorTransformsTheLog() {
        let program = WriterTResult<[String], MtlBoom, Int>(.success(3), log: ["x", "y"]).censor { $0.reversed() }
        #expect(program.run().log == ["y", "x"])
    }

    @Test func tellOnWriterInner() {
        let program = ArrayTWriter<[String], Void>.tell(["hi"])
        #expect(program.rawValue.map(\.log) == [["hi"]])
    }

    @Test func listenOnWriterInner() {
        let stack = ArrayTWriter<[String], Int>([Writer(1, ["a"]), Writer(2, ["b"])])
        let listened = stack.listen().rawValue
        #expect(listened.map(\.value.0) == [1, 2])
        #expect(listened.map(\.value.1) == [["a"], ["b"]])
    }

    @Test func censorOnWriterInner() {
        let stack = ArrayTWriter<[String], Int>([Writer(1, ["a"])]).censor { $0 + ["!"] }
        #expect(stack.rawValue.map(\.log) == [["a", "!"]])
    }
}

@Suite struct MonadErrorLawTests {
    typealias Reader<A: Sendable> = ReaderTResult<Int, MtlBoom, A>

    @Test func throwErrorShortCircuitsBind() {
        let program = Reader<Int>.throwError(.one).flatMap { Reader<Int>.pure($0 + 1) }
        #expect(program.run(0) == .failure(.one))
    }

    @Test func catchErrorOfThrowErrorIsTheHandler() {
        let handler: @Sendable (MtlBoom) -> Reader<Int> = const(.pure(42))
        #expect(Reader<Int>.throwError(.one).catchError(handler).run(0) == handler(.one).run(0))
    }

    @Test func catchErrorOfPureIsPure() {
        #expect(Reader<Int>.pure(1).catchError(const(.pure(2))).run(0) == .success(1))
    }

    @Test func catchErrorCanRethrow() {
        let program = Reader<Int>.throwError(.one).catchError(const(.throwError(.two("again"))))
        #expect(program.run(0) == .failure(.two("again")))
    }

    @Test func statefulCatchErrorKeepsStateFromTheFailedBranch() {
        let failing = StatefulTResult<Int, MtlBoom, Void>.modify { $0 + 1 }
            .flatMap { StatefulTResult<Int, MtlBoom, Int>.throwError(.one) }
        let recovered = failing.catchError(const(StatefulTResult<Int, MtlBoom, Int>.get))
        let (value, state) = recovered.run(0)
        #expect(value == .success(1))
        #expect(state == 1)
    }

    @Test func optionalInnerThrowAndCatch() {
        #expect(ArrayTOptional<Int>.throwError().rawValue == [nil])
        let recovered = ArrayTOptional<Int>([1, nil, 3]).catchError { ArrayTOptional<Int>([0]) }
        #expect(recovered.rawValue == [1, 0, 3])
    }

    @Test func eitherInnerThrowAndCatch() {
        let stack = ReaderTEither<Int, String, Int>.throwError("bad")
        #expect(stack.run(0) == .left("bad"))
        #expect(stack.catchError { e in .pure(e.count) }.run(0) == .right(3))
    }

    @Test func mapErrorTransformsOnlyFailures() {
        #expect(Reader<Int>.throwError(.one).mapError(const(MtlBoom.two("mapped"))).run(0) == .failure(.two("mapped")))
        #expect(Reader<Int>.pure(5).mapError(const(MtlBoom.two("mapped"))).run(0) == .success(5))
    }

    @Test func mapErrorIdentityChangesNothing() {
        let stack = StatefulTResult<Int, MtlBoom, Int>.throwError(.one)
        #expect(stack.mapError { $0 }.eval(0) == stack.eval(0))
    }

    @Test func mapLeftOnEitherInner() {
        #expect(ReaderTEither<Int, String, Int>.throwError("bad").mapLeft(\.count).run(0) == .left(3))
    }

    @Test func mapErrorOnValidationInner() {
        let stack = ReaderTValidation<Int, [String], Int>(const(.failure(["a", "b"])))
        #expect(stack.mapError { $0.map { $0.uppercased() } }.run(0) == .failure(["A", "B"]))
    }

    @Test func embedLiftsTheFailureThroughAPrism() {
        let prism = Prism<MtlWrapped, MtlBoom>(
            preview: { if case let .boom(inner) = $0 { inner } else { nil } },
            review: MtlWrapped.boom
        )
        #expect(Reader<Int>.throwError(.one).embed(prism).run(0) == .failure(.boom(.one)))
        #expect(Reader<Int>.pure(1).embed(prism).run(0) == .success(1))
    }
}

enum MtlWrapped: Error, Equatable {
    case boom(MtlBoom)
}
