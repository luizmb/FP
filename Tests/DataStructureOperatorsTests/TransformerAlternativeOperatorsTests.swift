// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure
import DataStructureOperators
import Testing

@Suite struct TransformerAlternativeOperatorsTests {
    @Test func optionalInner() {
        let lhs = ArrayTOptional<Int>([1, nil])
        #expect((lhs <|> ArrayTOptional([0])).rawValue == [1, 0])
    }

    @Test func resultInner() {
        let stack = ReaderTResult<Int, AltOpBoom, Int>.throwError(.one) <|> .pure(3)
        #expect(stack.run(0) == .success(3))
    }

    @Test func outerLayer() {
        let stack = EitherTArray<String, Int>(.left("no")) <|> EitherTArray(.right([1]))
        #expect(stack.rawValue == .right([1]))
    }
}

enum AltOpBoom: Error, Equatable {
    case one
}
