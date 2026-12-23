// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure

/// Composes two conversions left to right: `lhs` first, then `rhs` on its output.
/// (>>>) :: Convert a b -> Convert b c -> Convert a c
public func >>> <A, B, C, E: Error>(lhs: Convert<A, B, E>, rhs: Convert<B, C, E>) -> Convert<A, C, E> {
    lhs.andThen(rhs)
}

/// Composes two conversions right to left: `rhs` first, then `lhs` on its output.
/// (<<<) :: Convert b c -> Convert a b -> Convert a c
public func <<< <A, B, C, E: Error>(lhs: Convert<B, C, E>, rhs: Convert<A, B, E>) -> Convert<A, C, E> {
    rhs >>> lhs
}
