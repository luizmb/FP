// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Testing

// `Convert` (= `ReaderTResult`) as an arrow, and the Reader-family members every `ReaderT*` stack gets
// from the generator: closure init, `run`, `callAsFunction`, `contramap`.

private enum ParseError: Error, Equatable {
    case notANumber(String)
}

private enum AppError: Error, Equatable {
    case parse(ParseError)
    case other
}

private struct Form: Sendable {
    let age: String
}

private let parseInt = Convert<String, Int, ParseError> { Int($0).map(Result.success) ?? .failure(.notANumber($0)) }
private let failing = Convert<String, [Int], ParseError>(const(.failure(.notANumber("x"))))
private let digits = Convert<String, [Int], ParseError> { .success($0.compactMap(\.wholeNumberValue)) }
private let length = Convert<String, [Int], ParseError> { .success([$0.count]) }

@Suite struct ConvertTests {
    // MARK: - Running

    @Test func runAndCallAsFunctionAgree() {
        #expect(parseInt.run("42") == .success(42))
        #expect(parseInt("42") == .success(42))
        #expect(parseInt.run("x") == .failure(.notANumber("x")))
    }

    @Test func closureInitMatchesReaderInit() {
        let viaReader = Convert<String, Int, ParseError>(Reader { .success($0.count) })
        let viaClosure = Convert<String, Int, ParseError> { .success($0.count) }
        #expect(viaReader.run("abc") == viaClosure.run("abc"))
    }

    // MARK: - Input side

    @Test func contramapPreprocessesTheInput() {
        let parseAge = parseInt.contramap { (form: Form) in form.age }
        #expect(parseAge.run(Form(age: "7")) == .success(7))
        #expect(parseAge.run(Form(age: "seven")) == .failure(.notANumber("seven")))
    }

    @Test func contramapCurriedMatchesMethod() {
        let adapt = Convert<String, Int, ParseError>.contramap { (form: Form) in form.age }
        #expect(adapt(parseInt).run(Form(age: "3")) == parseInt.contramap { (form: Form) in form.age }.run(Form(age: "3")))
    }

    @Test func contramapIdentityLaw() {
        #expect(parseInt.contramap(id).run("5") == parseInt.run("5"))
    }

    @Test func contramapCompositionLaw() {
        let trim: @Sendable (String) -> String = { $0.filter { $0 != " " } }
        let age: @Sendable (Form) -> String = get(\.age)
        let form = Form(age: " 12 ")
        #expect(parseInt.contramap(trim).contramap(age).run(form) == parseInt.contramap(compose(age, trim)).run(form))
    }

    // MARK: - Category

    private static let half = Convert<Int, Int, ParseError> {
        $0.isMultiple(of: 2) ? .success($0 / 2) : .failure(.notANumber("odd \($0)"))
    }

    private static let describe = Convert<Int, String, ParseError> { .success("<\($0)>") }

    @Test func andThenRunsEndToEnd() {
        let halved = parseInt.andThen(Self.half).andThen(Self.describe)
        #expect(halved.run("8") == .success("<4>"))
    }

    @Test func andThenFirstFailureWins() {
        #expect(parseInt.andThen(Self.half).run("x") == .failure(.notANumber("x")))
        #expect(parseInt.andThen(Self.half).run("3") == .failure(.notANumber("odd 3")))
    }

    @Test(arguments: ["8", "3", "x", ""])
    func andThenIdentityLaws(_ input: String) {
        let leftUnit = Convert<String, String, ParseError>(Result.success)
        let rightUnit = Convert<Int, Int, ParseError>(Result.success)
        #expect(leftUnit.andThen(parseInt).run(input) == parseInt.run(input))
        #expect(parseInt.andThen(rightUnit).run(input) == parseInt.run(input))
    }

    @Test(arguments: ["8", "3", "x", ""])
    func andThenIsAssociative(_ input: String) {
        let leftNested = parseInt.andThen(Self.half).andThen(Self.describe)
        let rightNested = parseInt.andThen(Self.half.andThen(Self.describe))
        #expect(leftNested.run(input) == rightNested.run(input))
    }

    // MARK: - Failure side

    @Test func mapErrorTransformsOnlyTheFailure() {
        let wrapped = parseInt.mapError(AppError.parse)
        #expect(wrapped.run("1") == .success(1))
        #expect(wrapped.run("x") == .failure(.parse(.notANumber("x"))))
    }

    @Test func embedReviewsThroughThePrism() {
        let parsePrism = Prism<AppError, ParseError>(
            preview: { if case let .parse(inner) = $0 { inner } else { nil } },
            review: AppError.parse
        )
        #expect(parseInt.embed(parsePrism).run("x") == .failure(.parse(.notANumber("x"))))
        #expect(parseInt.embed(parsePrism).run("9") == .success(9))
    }

    // MARK: - Semigroup, Monoid

    @Test func combineAppendsOutputsLeftFirst() {
        #expect(Convert.combine(digits, length).run("a1b2") == .success([1, 2, 4]))
    }

    @Test func combineFirstFailureWins() {
        #expect(Convert.combine(failing, digits).run("1") == .failure(.notANumber("x")))
        #expect(Convert.combine(digits, failing).run("1") == .failure(.notANumber("x")))
    }

    @Test func combineIsAssociative() {
        let lhs = Convert.combine(Convert.combine(digits, length), digits)
        let rhs = Convert.combine(digits, Convert.combine(length, digits))
        #expect(lhs.run("1a2") == rhs.run("1a2"))
    }

    @Test func identityIsNeutral() {
        let identity = Convert<String, [Int], ParseError>.identity
        #expect(Convert.combine(identity, digits).run("12") == digits.run("12"))
        #expect(Convert.combine(digits, identity).run("12") == digits.run("12"))
    }

    @Test func mconcatFoldsConversions() {
        #expect(mconcat([digits, length, digits]).run("12") == .success([1, 2, 2, 1, 2]))
    }
}

// MARK: - Every Reader-outer stack gets the Reader members

@Suite struct ReaderTReaderMembersTests {
    @Test func readerTArray() {
        let stack = ReaderTArray<Int, Int> { [$0, $0 * 2] }
        #expect(stack.run(3) == [3, 6])
        #expect(stack(3) == [3, 6])
        #expect(stack.contramap { (text: String) in text.count }.run("ab") == [2, 4])
    }

    @Test func readerTOptional() {
        let stack = ReaderTOptional<Int, Int> { $0 > 0 ? $0 : nil }
        #expect(stack.contramap { (text: String) in text.count }.run("") == nil)
        #expect(stack.contramap { (text: String) in text.count }.run("abc") == 3)
    }

    @Test func readerTEither() {
        let stack = ReaderTEither<Int, String, Int> { $0 > 0 ? .right($0) : .left("non-positive") }
        #expect(ReaderTEither<Int, String, Int>.contramap { (text: String) in text.count }(stack).run("") == .left("non-positive"))
    }

    @Test func readerTReader() {
        let stack = ReaderTReader<Int, String, String> { outer in Reader { "\($0)\(outer)" } }
        #expect(stack.contramap { (text: String) in text.count }.run("abc").run("n") == "n3")
    }
}
