// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// Prints an `A` into an `Output`, or fails with a typed `E`: a ``Convert`` read as a printer.
///
/// A printer is contravariant in what it prints (``ReaderTResult/contramap(_:)`` adapts it to a
/// larger value) and monoidal in what it writes, when `Output` is a ``Monoid``:
/// - ``ReaderTResult/combine(_:_:)`` (`<>`) prints the same value twice, appending the outputs;
/// - ``ReaderTResult/identity`` prints nothing;
/// - ``ReaderTResult/product(_:)`` prints a pair, each part with its own printer, appending the outputs;
/// - ``ReaderTResult/sum(_:)`` prints an `Either`, with the printer of the side it holds.
///
/// That is the structure of Haskell's contravariant `Divisible` (`divided`, `conquer`) and
/// `Decidable` (`chosen`) functors.
///
/// ```swift
/// let byte = Printer<UInt8, Never, [UInt8]> { .success([$0]) }
/// let header = byte.product(byte).contramap { (h: Header) in (h.version, h.flags) }
/// header.run(Header(version: 1, flags: 2))   // .success([1, 2])
/// ```
///
/// A `Printer` is the printing half of a bidirectional codec, which pairs it with a parser.
public typealias Printer<A, E: Error, Output> = Convert<A, Output, E>

// MARK: - Product (divided)

public extension ReaderTResult where A: Semigroup {
    /// Prints a pair: the first part with `self`, the second with `other`, appending the outputs
    /// left first. The first failure wins.
    /// divided :: f a -> f b -> f (a, b)
    /// - Parameter other: The printer for the second part.
    /// - Returns: A printer of pairs.
    func product<Env2>(_ other: ReaderTResult<Env2, E, A>) -> ReaderTResult<(Env, Env2), E, A> {
        ReaderTResult<(Env, Env2), E, A> { pair in
            run(pair.0).flatMap { left in other.run(pair.1).map { A.combine(left, $0) } }
        }
    }
}

// MARK: - Sum (chosen)

public extension ReaderTResult {
    /// Prints an `Either`: a left value with `self`, a right value with `other`.
    /// chosen :: f a -> f b -> f (Either a b)
    /// - Parameter other: The printer for right values.
    /// - Returns: A printer of `Either`s.
    func sum<Env2>(_ other: ReaderTResult<Env2, E, A>) -> ReaderTResult<Either<Env, Env2>, E, A> {
        ReaderTResult<Either<Env, Env2>, E, A> { $0.match(caseLeft: run, caseRight: other.run) }
    }
}
