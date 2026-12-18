// SPDX-License-Identifier: Apache-2.0
import CoreFP

// MARK: - Sum

public extension PartialIso {
    /// Runs one of two partial isos, picked by the side of an `Either`.
    /// - Parameter other: The partial iso for the right side.
    /// - Returns: A partial iso between the `Either`s.
    func sum<C, D>(_ other: PartialIso<C, D, E>) -> PartialIso<Either<A, C>, Either<B, D>, E> {
        PartialIso<Either<A, C>, Either<B, D>, E>(
            apply: { $0.match(caseLeft: { apply($0).map(Either.left) }, caseRight: { other.apply($0).map(Either.right) }) },
            unapply: { $0.match(caseLeft: { unapply($0).map(Either.left) }, caseRight: { other.unapply($0).map(Either.right) }) }
        )
    }
}
