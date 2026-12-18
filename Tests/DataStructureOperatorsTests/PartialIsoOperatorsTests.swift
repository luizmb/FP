// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure
import DataStructureOperators
import Testing

private enum RangeError: Error, Equatable {
    case negative(Int)
    case odd(UInt)
}

private let positive = PartialIso<Int, UInt, RangeError>(
    apply: { UInt(exactly: $0).map(Result.success) ?? .failure(.negative($0)) },
    unapply: { .success(Int($0)) }
)

private let doubled = PartialIso<UInt, UInt, RangeError>(
    apply: { .success($0 * 2) },
    unapply: { $0.isMultiple(of: 2) ? .success($0 / 2) : .failure(.odd($0)) }
)

private let negate = Iso<Int, Int>(get: { -$0 }, reverseGet: { -$0 })

@Suite struct PartialIsoOperatorsTests {
    @Test func forwardComposition() {
        let composed = positive >>> doubled
        #expect(composed.apply.run(3) == .success(6))
        #expect(composed.unapply.run(5) == .failure(.odd(5)))
    }

    @Test func backwardCompositionMatchesForward() {
        let forward = positive >>> doubled
        let backward = doubled <<< positive
        #expect(forward.apply.run(3) == backward.apply.run(3))
        #expect(forward.unapply.run(8) == backward.unapply.run(8))
    }

    @Test func isoThenPartialIso() {
        let composed = negate >>> positive
        #expect(composed.apply.run(-3) == .success(3))
        #expect((positive <<< negate).apply.run(-3) == .success(3))
    }

    @Test func partialIsoThenIso() {
        let composed = positive.inverted >>> negate
        #expect(composed.apply.run(3) == .success(-3))
        #expect((negate <<< positive.inverted).apply.run(3) == .success(-3))
    }
}
