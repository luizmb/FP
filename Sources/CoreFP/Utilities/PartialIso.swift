// SPDX-License-Identifier: Apache-2.0

/// A pair of fallible conversions that undo each other where they succeed.
///
/// `apply` goes from `A` to `B` and `unapply` comes back; either may fail with a typed `E`. Where
/// they succeed, they are inverses:
///
/// ```
/// apply(a)   == .success(b)  ⇔  unapply(b) == .success(a)
/// ```
///
/// This is the partial isomorphism of Rendel and Ostermann, *Invertible Syntax Descriptions:
/// Unifying Parsing and Pretty Printing* (Haskell Symposium 2010): the building block that lets
/// one description both parse and print. A failed `unapply` says why a value can't be printed.
///
/// Optics lift into it:
/// - `Iso.partial()`: both directions total.
/// - `Prism.partial(mismatch:)`: `apply` is `review` (total), `unapply` is `preview`,
///   failing with the given error when the case doesn't match.
///
/// ```swift
/// let positive = PartialIso<Int, UInt, RangeError>(
///     apply: { UInt(exactly: $0).map(Result.success) ?? .failure(.negative($0)) },
///     unapply: { Int(exactly: $0).map(Result.success) ?? .failure(.tooLarge($0)) }
/// )
/// positive.apply(3)            // .success(3)
/// positive.inverted.apply(3)   // .success(3)
/// ```
///
/// Each direction is a plain `(A) -> Result<B, E>`; DataStructure's `Convert(iso.apply)` wraps one
/// as a composable arrow.
///
/// - SeeAlso: ``Iso``, ``Prism``
public struct PartialIso<A, B, E: Error>: Sendable {
    /// The forward conversion.
    public let apply: @Sendable (A) -> Result<B, E>
    /// The backward conversion.
    public let unapply: @Sendable (B) -> Result<A, E>

    /// Pairs two fallible functions. They must undo each other where they succeed.
    /// - Parameters:
    ///   - apply: The forward conversion.
    ///   - unapply: The backward conversion.
    public init(
        apply: @escaping @Sendable (A) -> Result<B, E>,
        unapply: @escaping @Sendable (B) -> Result<A, E>
    ) {
        self.apply = apply
        self.unapply = unapply
    }

    /// The same partial iso, read the other way.
    public var inverted: PartialIso<B, A, E> {
        PartialIso<B, A, E>(apply: unapply, unapply: apply)
    }

    /// Transforms the failure of both directions.
    /// - Parameter fn: Transformation of the failure.
    /// - Returns: The same partial iso, failing with `E2`.
    public func mapError<E2: Error>(_ fn: @escaping @Sendable (E) -> E2) -> PartialIso<A, B, E2> {
        PartialIso<A, B, E2>(apply: { apply($0).mapError(fn) }, unapply: { unapply($0).mapError(fn) })
    }
}

// MARK: - Identity

public extension PartialIso where A == B {
    /// The partial iso that changes nothing and never fails.
    static var identity: PartialIso<A, A, E> {
        PartialIso(apply: Result.success, unapply: Result.success)
    }
}

// MARK: - Composition

public extension PartialIso {
    /// Composes two partial isos left-to-right: `apply` runs `self` then `other`, `unapply` runs
    /// `other` then `self`. The first failure wins in either direction.
    /// - Parameter other: The partial iso to run after this one.
    /// - Returns: The composed partial iso.
    func compose<C>(_ other: PartialIso<B, C, E>) -> PartialIso<A, C, E> {
        PartialIso<A, C, E>(
            apply: { apply($0).flatMap(other.apply) },
            unapply: { other.unapply($0).flatMap(unapply) }
        )
    }

    /// Composes with a total iso on the `B` side.
    /// - Parameter other: The iso to run after this partial iso.
    /// - Returns: The composed partial iso.
    func compose<C>(_ other: Iso<B, C>) -> PartialIso<A, C, E> {
        compose(other.partial())
    }
}

public extension Iso {
    /// Composes a total iso with a partial iso on its `A` side.
    /// - Parameter other: The partial iso to run after this iso.
    /// - Returns: The composed partial iso.
    func compose<B, E: Error>(_ other: PartialIso<A, B, E>) -> PartialIso<S, B, E> {
        partial().compose(other)
    }
}

// MARK: - Product

public extension PartialIso {
    /// Runs two partial isos side by side on the parts of a pair. The left part fails first.
    /// - Parameter other: The partial iso for the second part.
    /// - Returns: A partial iso between the pairs.
    func product<C, D>(_ other: PartialIso<C, D, E>) -> PartialIso<(A, C), (B, D), E> {
        PartialIso<(A, C), (B, D), E>(
            apply: { pair in apply(pair.0).flatMap { b in other.apply(pair.1).map { (b, $0) } } },
            unapply: { pair in unapply(pair.0).flatMap { a in other.unapply(pair.1).map { (a, $0) } } }
        )
    }
}

// MARK: - Lifting optics

public extension Iso {
    /// This iso as a partial iso whose directions never fail.
    /// - Returns: A partial iso failing with any `E` (it never does).
    func partial<E: Error>() -> PartialIso<S, A, E> {
        PartialIso<S, A, E>(apply: { .success(get($0)) }, unapply: { .success(reverseGet($0)) })
    }
}

public extension Prism {
    /// This prism as a partial iso from the case's value to the whole: `apply` is `review` (it
    /// never fails), `unapply` is `preview`, failing with `mismatch` when the case doesn't match.
    /// - Parameter mismatch: The failure for a whole that isn't this case.
    /// - Returns: A partial iso from `A` to `S`.
    func partial<E: Error>(mismatch: @escaping @Sendable (S) -> E) -> PartialIso<A, S, E> {
        PartialIso<A, S, E>(
            apply: { .success(review($0)) },
            unapply: { whole in preview(whole).map(Result.success) ?? .failure(mismatch(whole)) }
        )
    }
}
