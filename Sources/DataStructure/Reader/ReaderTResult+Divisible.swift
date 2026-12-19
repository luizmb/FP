// SPDX-License-Identifier: Apache-2.0
import CoreFP

// MARK: - Product (divided)

public extension ReaderTResult where A: Semigroup {
    /// Runs a pair: the first part with `self`, the second with `other`, combining the results left
    /// first. The first failure wins. Read as printers (a ``Convert`` into a monoidal output), it
    /// prints a pair.
    /// divided :: f a -> f b -> f (a, b)
    /// - Parameter other: The stack for the second part.
    /// - Returns: A stack over pairs.
    func product<Env2>(_ other: ReaderTResult<Env2, E, A>) -> ReaderTResult<(Env, Env2), E, A> {
        ReaderTResult<(Env, Env2), E, A> { pair in
            run(pair.0).flatMap { left in other.run(pair.1).map { A.combine(left, $0) } }
        }
    }
}

// MARK: - Sum (chosen)

public extension ReaderTResult {
    /// Runs an `Either`: a left value with `self`, a right value with `other`.
    /// chosen :: f a -> f b -> f (Either a b)
    /// - Parameter other: The stack for right values.
    /// - Returns: A stack over `Either`s.
    func sum<Env2>(_ other: ReaderTResult<Env2, E, A>) -> ReaderTResult<Either<Env, Env2>, E, A> {
        ReaderTResult<Either<Env, Env2>, E, A> { $0.match(caseLeft: run, caseRight: other.run) }
    }
}
