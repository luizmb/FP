// SPDX-License-Identifier: Apache-2.0
#if canImport(Combine)
    import Combine
    import CoreFP
    import DataStructure
    import Testing

    @MainActor
    @Suite struct PublisherTransformerTests {
        enum TestError: Error, Equatable {
            case test
        }

        // MARK: - PublisherTStateful (AnyPublisher<Stateful<S, A>, E>)

        @Test func publisherTStatefulMap() {
            var cancellables = Set<AnyCancellable>()
            let stateful = Stateful<Int, Int> { s in
                s += 1
                return s * 2
            }
            let publisher = Just(stateful).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let mapped = publisher.publisherT.map { $0 + 100 }.rawValue

            var capturedValue: Int?
            var capturedState: Int?
            mapped.sink(
                receiveCompletion: ignore,
                receiveValue: { stateful in
                    let (value, state) = stateful.run(10)
                    capturedValue = value
                    capturedState = state
                }
            )
            .store(in: &cancellables)

            #expect(capturedValue == 122)
            #expect(capturedState == 11)
        }

        @Test func publisherTStatefulFmapStatic() {
            var cancellables = Set<AnyCancellable>()
            let stateful = Stateful<Int, Int> { s in
                s += 1
                return s
            }
            let publisher = Just(stateful).setFailureType(to: TestError.self).eraseToAnyPublisher()

            var capturedValue: Int?
            // Generation and application are kept in a single expression: `fmap`'s S/Failure
            // generic parameters aren't tied to the closure, only to the publisher it's applied to.
            PublisherTStateful<TestError, Int, Int>.fmap { (value: Int) in value * 3 }(publisher.publisherT).rawValue
                .sink(
                    receiveCompletion: ignore,
                    receiveValue: { stateful in capturedValue = stateful.eval(1) }
                )
                .store(in: &cancellables)

            #expect(capturedValue == 6)
        }

        @Test func publisherTStatefulLiftA2() {
            var cancellables = Set<AnyCancellable>()
            let pubA = Just(Stateful<Int, Int> { s in s + 1 }).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let pubB = Just(Stateful<Int, Int> { s in s * 2 }).setFailureType(to: TestError.self).eraseToAnyPublisher()

            var capturedValue: Int?
            let add = PublisherTStateful<TestError, Int, Int>.liftA2 { (a: Int, b: Int) in a + b }
            add(pubA.publisherT, pubB.publisherT).rawValue.sink(
                receiveCompletion: ignore,
                receiveValue: { stateful in capturedValue = stateful.eval(10) }
            )
            .store(in: &cancellables)

            #expect(capturedValue == 31) // (10 + 1) + (10 * 2)
        }

        @Test func publisherTStatefulSeqRight() {
            var cancellables = Set<AnyCancellable>()
            let pubA = Just(Stateful<Int, Int> { s in s + 1 }).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let pubB = Just(Stateful<Int, Int> { s in s * 2 }).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let result = pubA.publisherT.seqRight(pubB.publisherT).rawValue

            var capturedValue: Int?
            result.sink(
                receiveCompletion: ignore,
                receiveValue: { stateful in capturedValue = stateful.eval(10) }
            )
            .store(in: &cancellables)

            #expect(capturedValue == 20)
        }

        @Test func publisherTStatefulSeqLeft() {
            var cancellables = Set<AnyCancellable>()
            let pubA = Just(Stateful<Int, Int> { s in s + 1 }).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let pubB = Just(Stateful<Int, Int> { s in s * 2 }).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let result = pubA.publisherT.seqLeft(pubB.publisherT).rawValue

            var capturedValue: Int?
            result.sink(
                receiveCompletion: ignore,
                receiveValue: { stateful in capturedValue = stateful.eval(10) }
            )
            .store(in: &cancellables)

            #expect(capturedValue == 11)
        }

        // MARK: - StatefulTPublisher (Stateful<S, any Publisher<A, E>>)

        @Test func statefulTPublisherMap() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            let stateful = Stateful<Int, any Publisher<Int, TestError>> { s in
                s += 1
                return Just(s).setFailureType(to: TestError.self).eraseToAnyPublisher()
            }

            let mapped = StatefulTPublisher(stateful).map { $0 * 10 }

            var state = 5
            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            mapped.rawValue.runInPlace(&state)
                .eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 60)
            #expect(state == 6)
        }

        @Test func statefulTPublisherFmapStatic() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            let stateful = Stateful<Int, any Publisher<Int, TestError>> { s in
                Just(s).setFailureType(to: TestError.self).eraseToAnyPublisher()
            }
            let fmap = StatefulTPublisher<Int, TestError, Int>.fmap { $0 + 1 }

            var state = 5
            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            fmap(StatefulTPublisher(stateful)).rawValue.runInPlace(&state)
                .eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 6)
        }

        @Test func statefulTPublisherApply() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            let sf = Stateful<Int, any Publisher<@Sendable (Int) -> Int, TestError>> { s in
                let offset = s
                let addOffset: @Sendable (Int) -> Int = { $0 + offset }
                return Just(addOffset).setFailureType(to: TestError.self).eraseToAnyPublisher()
            }
            // `_` is inout S — `const` takes (T) -> A not (inout T) -> A
            // swiftlint:disable:next closure_ignoring_args
            let sa = Stateful<Int, any Publisher<Int, TestError>> { _ in
                Just(10).setFailureType(to: TestError.self).eraseToAnyPublisher()
            }

            let result = StatefulTPublisher.apply(StatefulTPublisher(sf), StatefulTPublisher(sa)).rawValue

            var state = 5
            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            result.runInPlace(&state)
                .eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 15)
        }

        @Test func statefulTPublisherLiftA2() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            let sa = Stateful<Int, any Publisher<Int, TestError>> { s in
                Just(s).setFailureType(to: TestError.self).eraseToAnyPublisher()
            }
            // `_` is inout S — `const` takes (T) -> A not (inout T) -> A
            // swiftlint:disable:next closure_ignoring_args
            let sb = Stateful<Int, any Publisher<Int, TestError>> { _ in
                Just(100).setFailureType(to: TestError.self).eraseToAnyPublisher()
            }

            let result = StatefulTPublisher.liftA2 { (a: Int, b: Int) in a + b }(StatefulTPublisher(sa), StatefulTPublisher(sb)).rawValue

            var state = 5
            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            result.runInPlace(&state)
                .eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 105)
        }

        @Test func statefulTPublisherSeqRight() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            // `_` is inout S — `const` takes (T) -> A not (inout T) -> A
            // swiftlint:disable:next closure_ignoring_args
            let sa = Stateful<Int, any Publisher<Int, TestError>> { _ in
                Just(1).setFailureType(to: TestError.self).eraseToAnyPublisher()
            }
            // swiftlint:disable:next closure_ignoring_args
            let sb = Stateful<Int, any Publisher<Int, TestError>> { _ in
                Just(2).setFailureType(to: TestError.self).eraseToAnyPublisher()
            }

            let result = StatefulTPublisher(sa).seqRight(StatefulTPublisher(sb)).rawValue

            var state = 5
            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            result.runInPlace(&state)
                .eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 2)
        }

        @Test func statefulTPublisherSeqLeft() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            // `_` is inout S — `const` takes (T) -> A not (inout T) -> A
            // swiftlint:disable:next closure_ignoring_args
            let sa = Stateful<Int, any Publisher<Int, TestError>> { _ in
                Just(1).setFailureType(to: TestError.self).eraseToAnyPublisher()
            }
            // swiftlint:disable:next closure_ignoring_args
            let sb = Stateful<Int, any Publisher<Int, TestError>> { _ in
                Just(2).setFailureType(to: TestError.self).eraseToAnyPublisher()
            }

            let result = StatefulTPublisher(sa).seqLeft(StatefulTPublisher(sb)).rawValue

            var state = 5
            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            result.runInPlace(&state)
                .eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 1)
        }

        // Note: StatefulTPublisher has no flatMap/Monad — Combine's flatMap takes an
        // @escaping closure, which cannot capture an `inout` state parameter.

        // MARK: - PublisherTWriter (AnyPublisher<Writer<W, A>, E>)

        @Test func publisherTWriterMap() {
            var cancellables = Set<AnyCancellable>()
            let writer = Writer<[String], Int>(5, ["created"])
            let publisher = Just(writer).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let mapped = publisher.publisherT.map { $0 * 10 }.rawValue

            var capturedValue: Int?
            var capturedLog: [String] = []
            mapped.sink(
                receiveCompletion: ignore,
                receiveValue: { writer in
                    capturedValue = writer.value
                    capturedLog = writer.log
                }
            )
            .store(in: &cancellables)

            #expect(capturedValue == 50)
            #expect(capturedLog == ["created"])
        }

        @Test func publisherTWriterFmapStatic() {
            var cancellables = Set<AnyCancellable>()
            let writer = Writer<[String], Int>(5, ["created"])
            let publisher = Just(writer).setFailureType(to: TestError.self).eraseToAnyPublisher()

            var capturedValue: Int?
            // Kept as one expression: `fmap`'s W/Failure generic parameters aren't tied to
            // the closure, only to the publisher it's applied to.
            PublisherTWriter<TestError, [String], Int>.fmap { (value: Int) in value + 1 }(publisher.publisherT).rawValue
                .sink(
                    receiveCompletion: ignore,
                    receiveValue: { writer in capturedValue = writer.value }
                )
                .store(in: &cancellables)

            #expect(capturedValue == 6)
        }

        @Test func publisherTWriterLiftA2() {
            var cancellables = Set<AnyCancellable>()
            let pubA = Just(Writer<[String], Int>(2, ["a"])).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let pubB = Just(Writer<[String], Int>(3, ["b"])).setFailureType(to: TestError.self).eraseToAnyPublisher()

            var capturedValue: Int?
            var capturedLog: [String] = []
            let multiply = PublisherTWriter<TestError, [String], Int>.liftA2 { (a: Int, b: Int) in a * b }
            multiply(pubA.publisherT, pubB.publisherT).rawValue.sink(
                receiveCompletion: ignore,
                receiveValue: { writer in
                    capturedValue = writer.value
                    capturedLog = writer.log
                }
            )
            .store(in: &cancellables)

            #expect(capturedValue == 6)
            #expect(capturedLog == ["a", "b"])
        }

        @Test func publisherTWriterSeqRight() {
            var cancellables = Set<AnyCancellable>()
            let pubA = Just(Writer<[String], Int>(2, ["a"])).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let pubB = Just(Writer<[String], Int>(3, ["b"])).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let result = pubA.publisherT.seqRight(pubB.publisherT).rawValue

            var capturedValue: Int?
            var capturedLog: [String] = []
            result.sink(
                receiveCompletion: ignore,
                receiveValue: { writer in
                    capturedValue = writer.value
                    capturedLog = writer.log
                }
            )
            .store(in: &cancellables)

            #expect(capturedValue == 3)
            #expect(capturedLog == ["a", "b"])
        }

        @Test func publisherTWriterSeqLeft() {
            var cancellables = Set<AnyCancellable>()
            let pubA = Just(Writer<[String], Int>(2, ["a"])).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let pubB = Just(Writer<[String], Int>(3, ["b"])).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let result = pubA.publisherT.seqLeft(pubB.publisherT).rawValue

            var capturedValue: Int?
            var capturedLog: [String] = []
            result.sink(
                receiveCompletion: ignore,
                receiveValue: { writer in
                    capturedValue = writer.value
                    capturedLog = writer.log
                }
            )
            .store(in: &cancellables)

            #expect(capturedValue == 2)
            #expect(capturedLog == ["a", "b"])
        }

        @Test func publisherTWriterFlatMap() {
            var cancellables = Set<AnyCancellable>()
            let writer = Writer<[String], Int>(2, ["outer"])
            let publisher = Just(writer).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let bound = publisher.publisherT.flatMap { (value: Int) in
                [Writer<[String], String>("\(value * 10)", ["inner1"]), Writer<[String], String>("\(value)", ["inner2"])]
                    .publisher
                    .setFailureType(to: TestError.self)
                    .publisherT
            }
            .rawValue

            var captured: [Writer<[String], String>] = []
            bound.sink(
                receiveCompletion: ignore,
                receiveValue: { writer in captured.append(writer) }
            )
            .store(in: &cancellables)

            // full-stack bind: every inner emission is kept, each log is outer <> inner
            #expect(captured.map(\.value) == ["20", "2"])
            #expect(captured.map(\.log) == [["outer", "inner1"], ["outer", "inner2"]])
        }

        @Test func publisherTWriterBindStatic() {
            var cancellables = Set<AnyCancellable>()
            let writer = Writer<[String], Int>(2, ["outer"])
            let publisher = Just(writer).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let bind = PublisherTWriter<TestError, [String], Int>.bind { (value: Int) in
                Just(Writer<[String], Int>(value + 1, ["inner"])).setFailureType(to: TestError.self).publisherT
            }

            var captured: Writer<[String], Int>?
            bind(publisher.publisherT).rawValue.sink(
                receiveCompletion: ignore,
                receiveValue: { writer in captured = writer }
            )
            .store(in: &cancellables)

            #expect(captured?.value == 3)
            #expect(captured?.log == ["outer", "inner"])
        }

        // MARK: - WriterTPublisher (Writer<W, any Publisher<A, E>>)

        @Test func writerTPublisherMap() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            let writer = Writer<[String], any Publisher<Int, TestError>>(
                Just(5).setFailureType(to: TestError.self).eraseToAnyPublisher(),
                ["created"]
            )

            let mapped = WriterTPublisher(writer).map { $0 * 10 }.rawValue

            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            mapped.value.eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 50)
            #expect(mapped.log == ["created"])
        }

        @Test func writerTPublisherFmapStatic() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            let writer = Writer<[String], any Publisher<Int, TestError>>(
                Just(5).setFailureType(to: TestError.self).eraseToAnyPublisher(),
                ["created"]
            )
            let fmap = WriterTPublisher<[String], TestError, Int>.fmap { $0 + 1 }
            let mapped = fmap(WriterTPublisher(writer)).rawValue

            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            mapped.value.eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 6)
        }

        @Test func writerTPublisherApply() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            let wf = Writer<[String], any Publisher<@Sendable (Int) -> Int, TestError>>(
                Just<@Sendable (Int) -> Int> { $0 + 1 }.setFailureType(to: TestError.self).eraseToAnyPublisher(),
                ["fn"]
            )
            let wa = Writer<[String], any Publisher<Int, TestError>>(
                Just(10).setFailureType(to: TestError.self).eraseToAnyPublisher(),
                ["arg"]
            )

            let result = WriterTPublisher.apply(WriterTPublisher(wf), WriterTPublisher(wa)).rawValue

            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            result.value.eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 11)
            #expect(result.log == ["fn", "arg"])
        }

        @Test func writerTPublisherLiftA2() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            let wa = Writer<[String], any Publisher<Int, TestError>>(
                Just(2).setFailureType(to: TestError.self).eraseToAnyPublisher(),
                ["a"]
            )
            let wb = Writer<[String], any Publisher<Int, TestError>>(
                Just(3).setFailureType(to: TestError.self).eraseToAnyPublisher(),
                ["b"]
            )

            let result = WriterTPublisher.liftA2 { (a: Int, b: Int) in a * b }(WriterTPublisher(wa), WriterTPublisher(wb)).rawValue

            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            result.value.eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 6)
            #expect(result.log == ["a", "b"])
        }

        @Test func writerTPublisherSeqRight() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            let lhs = Writer<[String], any Publisher<Int, TestError>>(
                Just(2).setFailureType(to: TestError.self).eraseToAnyPublisher(),
                ["a"]
            )
            let rhs = Writer<[String], any Publisher<Int, TestError>>(
                Just(3).setFailureType(to: TestError.self).eraseToAnyPublisher(),
                ["b"]
            )

            let result = WriterTPublisher(lhs).seqRight(WriterTPublisher(rhs)).rawValue

            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            result.value.eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 3)
            #expect(result.log == ["a", "b"])
        }

        @Test func writerTPublisherSeqLeft() {
            guard #available(iOS 16, macOS 13, tvOS 16, watchOS 9, *) else { return }
            let lhs = Writer<[String], any Publisher<Int, TestError>>(
                Just(2).setFailureType(to: TestError.self).eraseToAnyPublisher(),
                ["a"]
            )
            let rhs = Writer<[String], any Publisher<Int, TestError>>(
                Just(3).setFailureType(to: TestError.self).eraseToAnyPublisher(),
                ["b"]
            )

            let result = WriterTPublisher(lhs).seqLeft(WriterTPublisher(rhs)).rawValue

            var cancellables = Set<AnyCancellable>()
            var capturedValue: Int?
            result.value.eraseToAnyPublisher()
                .sink(receiveCompletion: ignore, receiveValue: { capturedValue = $0 })
                .store(in: &cancellables)

            #expect(capturedValue == 2)
            #expect(result.log == ["a", "b"])
        }

        // MARK: - PublisherTEither (AnyPublisher<Either<L, A>, E>)

        @Test func publisherTEitherMap() {
            var cancellables = Set<AnyCancellable>()
            let right: Either<String, Int> = .right(5)
            let publisher = Just(right).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let mapped = publisher.publisherT.map { $0 * 10 }.rawValue

            var captured: Either<String, Int>?
            mapped.sink(receiveCompletion: ignore, receiveValue: { captured = $0 })
                .store(in: &cancellables)

            #expect(captured == .right(50))
        }

        @Test func publisherTEitherMapLeftPassesThrough() {
            var cancellables = Set<AnyCancellable>()
            let left: Either<String, Int> = .left("boom")
            let publisher = Just(left).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let mapped = publisher.publisherT.map { $0 * 10 }.rawValue

            var captured: Either<String, Int>?
            mapped.sink(receiveCompletion: ignore, receiveValue: { captured = $0 })
                .store(in: &cancellables)

            #expect(captured == .left("boom"))
        }

        @Test func publisherTEitherFmapCurried() {
            var cancellables = Set<AnyCancellable>()
            let right: Either<String, Int> = .right(5)
            let publisher = Just(right).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let increment = PublisherTEither<TestError, String, Int>.fmap { (value: Int) in value + 1 }
            let mapped = increment(publisher.publisherT).rawValue

            var captured: Either<String, Int>?
            mapped.sink(receiveCompletion: ignore, receiveValue: { captured = $0 })
                .store(in: &cancellables)

            #expect(captured == .right(6))
        }

        @Test func publisherTEitherLiftA2() {
            var cancellables = Set<AnyCancellable>()
            let pubA = Just(Either<String, Int>.right(2)).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let pubB = Just(Either<String, Int>.right(3)).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let add = PublisherTEither<TestError, String, Int>.liftA2 { (a: Int, b: Int) in a + b }
            let result = add(pubA.publisherT, pubB.publisherT).rawValue

            var captured: Either<String, Int>?
            result.sink(receiveCompletion: ignore, receiveValue: { captured = $0 })
                .store(in: &cancellables)

            #expect(captured == .right(5))
        }

        @Test func publisherTEitherSeqRight() {
            var cancellables = Set<AnyCancellable>()
            let pubA = Just(Either<String, Int>.right(2)).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let pubB = Just(Either<String, Int>.right(3)).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let result = pubA.publisherT.seqRight(pubB.publisherT).rawValue

            var captured: Either<String, Int>?
            result.sink(receiveCompletion: ignore, receiveValue: { captured = $0 })
                .store(in: &cancellables)

            #expect(captured == .right(3))
        }

        @Test func publisherTEitherSeqLeft() {
            var cancellables = Set<AnyCancellable>()
            let pubA = Just(Either<String, Int>.right(2)).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let pubB = Just(Either<String, Int>.right(3)).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let result = pubA.publisherT.seqLeft(pubB.publisherT).rawValue

            var captured: Either<String, Int>?
            result.sink(receiveCompletion: ignore, receiveValue: { captured = $0 })
                .store(in: &cancellables)

            #expect(captured == .right(2))
        }

        @Test func publisherTEitherFlatMap() {
            var cancellables = Set<AnyCancellable>()
            let right: Either<String, Int> = .right(2)
            let publisher = Just(right).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let bound = publisher.publisherT.flatMap { value in
                Just(Either<String, Int>.right(value * 10)).setFailureType(to: TestError.self).publisherT
            }
            .rawValue

            var captured: Either<String, Int>?
            bound.sink(receiveCompletion: ignore, receiveValue: { captured = $0 })
                .store(in: &cancellables)

            #expect(captured == .right(20))
        }

        @Test func publisherTEitherFlatMapLeftShortCircuits() {
            var cancellables = Set<AnyCancellable>()
            let left: Either<String, Int> = .left("boom")
            let publisher = Just(left).setFailureType(to: TestError.self).eraseToAnyPublisher()

            let bound = publisher.publisherT.flatMap { value in
                Just(Either<String, Int>.right(value * 10)).setFailureType(to: TestError.self).publisherT
            }
            .rawValue

            var captured: Either<String, Int>?
            bound.sink(receiveCompletion: ignore, receiveValue: { captured = $0 })
                .store(in: &cancellables)

            #expect(captured == .left("boom"))
        }

        @Test func publisherTEitherBindCurried() {
            var cancellables = Set<AnyCancellable>()
            let right: Either<String, Int> = .right(2)
            let publisher = Just(right).setFailureType(to: TestError.self).eraseToAnyPublisher()
            let bind = PublisherTEither<TestError, String, Int>.bind { (value: Int) in
                Just(Either<String, Int>.right(value + 1)).setFailureType(to: TestError.self).publisherT
            }

            var captured: Either<String, Int>?
            bind(publisher.publisherT).rawValue.sink(receiveCompletion: ignore, receiveValue: { captured = $0 })
                .store(in: &cancellables)

            #expect(captured == .right(3))
        }
    }
#endif
