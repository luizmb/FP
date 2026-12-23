// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure
import DataStructureOperators
import Testing

private enum ParseError: Error, Equatable {
    case broken
}

@Suite struct ConvertOperatorsTests {
    private let digits = Convert<String, [Int], ParseError> { .success($0.compactMap(\.wholeNumberValue)) }
    private let length = Convert<String, [Int], ParseError> { .success([$0.count]) }
    private let failing = Convert<String, [Int], ParseError>(const(.failure(.broken)))

    @Test func appendRunsBothAndAppendsOutputs() {
        #expect((digits <> length).run("a1b2") == .success([1, 2, 4]))
    }

    @Test func composeLeftToRight() {
        let sum = Convert<[Int], Int, ParseError> { .success($0.reduce(0, +)) }
        #expect((digits >>> sum).run("a1b2") == .success(3))
        #expect((failing >>> sum).run("1") == .failure(.broken))
    }

    @Test func composeRightToLeft() {
        let sum = Convert<[Int], Int, ParseError> { .success($0.reduce(0, +)) }
        #expect((sum <<< digits).run("a1b2") == (digits >>> sum).run("a1b2"))
    }

    @Test func appendFirstFailureWins() {
        #expect((failing <> digits).run("1") == .failure(.broken))
        #expect((digits <> failing).run("1") == .failure(.broken))
    }
}
