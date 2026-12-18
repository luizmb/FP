// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// A fallible conversion from `A` to `B`: a function `A -> Result<B, E>` as a value.
///
/// `Convert` is ``ReaderTResult`` read as an arrow: the environment is the input, and the stack's
/// value is the output. It has the whole `ReaderTResult` surface (functor, applicative, monad,
/// Kleisli composition, operators), plus the input-side ``ReaderTResult/contramap(_:)``, the
/// failure-side ``ReaderTResult/mapError(_:)`` and ``ReaderTResult/embed(_:)``, and a
/// ``Monoid`` instance when the output is one.
///
/// ```swift
/// let parseInt = Convert<String, Int, ParseError> { Int($0).map(Result.success) ?? .failure(.notANumber($0)) }
/// let parseAge = parseInt.contramap { (form: Form) in form.age }
/// parseAge.run(form)   // Result<Int, ParseError>
/// ```
///
/// - SeeAlso: ``ReaderTResult``
public typealias Convert<A, B, E: Error> = ReaderTResult<A, E, B>

// MARK: - Failure side

public extension ReaderTResult {
    /// Transforms the failure, leaving the input and the output alone.
    /// withExceptT :: (e -> e') -> ExceptT e m a -> ExceptT e' m a
    /// - Parameter fn: Transformation of the failure.
    /// - Returns: The same stack, failing with `E2`.
    func mapError<E2: Error>(_ fn: @escaping @Sendable (E) -> E2) -> ReaderTResult<Env, E2, A> {
        mapReaderT { $0.mapReader { $0.mapError(fn) } }
    }

    /// Changes the failure to a larger error type that contains it, e.g. a protocol error with a
    /// `case binary(BinaryError)`: every failure goes through the prism's `review`.
    /// - Parameter prism: Focuses the larger error type on this stack's failure type.
    /// - Returns: The same stack, failing with `Outer`.
    func embed<Outer: Error>(_ prism: Prism<Outer, E>) -> ReaderTResult<Env, Outer, A> {
        mapError(prism.review)
    }
}

// MARK: - Semigroup, Monoid

extension ReaderTResult: Semigroup where A: Semigroup {
    /// Runs both stacks against the same environment and combines their values, left first.
    /// The first failure wins.
    /// - Parameters:
    ///   - lhs: The stack whose value comes first.
    ///   - rhs: The stack whose value comes second.
    /// - Returns: The combined stack.
    public static func combine(_ lhs: ReaderTResult, _ rhs: ReaderTResult) -> ReaderTResult {
        ReaderTResult { env in lhs.run(env).flatMap { left in rhs.run(env).map { A.combine(left, $0) } } }
    }
}

extension ReaderTResult: Monoid where A: Monoid {
    /// The stack that ignores its environment and succeeds with `A.identity`.
    public static var identity: ReaderTResult { ReaderTResult(const(.success(.identity))) }
}
