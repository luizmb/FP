// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure

// MARK: - PartialIso composition — left-to-right

/// Composes two partial isos left-to-right (``PartialIso/compose(_:)-(PartialIso<B,C,E>)``).
public func >>> <A, B, C, E: Error>(lhs: PartialIso<A, B, E>, rhs: PartialIso<B, C, E>) -> PartialIso<A, C, E> {
    lhs.compose(rhs)
}

/// Composes a partial iso with a total iso on its `B` side.
public func >>> <A, B, C, E: Error>(lhs: PartialIso<A, B, E>, rhs: Iso<B, C>) -> PartialIso<A, C, E> {
    lhs.compose(rhs)
}

/// Composes a total iso with a partial iso on its `A` side.
public func >>> <S, A, B, E: Error>(lhs: Iso<S, A>, rhs: PartialIso<A, B, E>) -> PartialIso<S, B, E> {
    lhs.compose(rhs)
}

// MARK: - PartialIso composition — right-to-left

/// Composes two partial isos right-to-left: `rhs` first, then `lhs`.
public func <<< <A, B, C, E: Error>(lhs: PartialIso<B, C, E>, rhs: PartialIso<A, B, E>) -> PartialIso<A, C, E> {
    rhs >>> lhs
}

/// Composes a total iso after a partial iso, right-to-left.
public func <<< <A, B, C, E: Error>(lhs: Iso<B, C>, rhs: PartialIso<A, B, E>) -> PartialIso<A, C, E> {
    rhs >>> lhs
}

/// Composes a partial iso after a total iso, right-to-left.
public func <<< <S, A, B, E: Error>(lhs: PartialIso<A, B, E>, rhs: Iso<S, A>) -> PartialIso<S, B, E> {
    rhs >>> lhs
}
