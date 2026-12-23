// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// A fallible conversion from `A` to `B`: a function `A -> Result<B, E>` as a value.
///
/// `Convert` is ``ReaderTResult`` read as an arrow: the environment is the input, and the stack's
/// value is the output. Two conversions compose end to end with ``ReaderTResult/andThen(_:)``
/// (`>>>`), and `Convert(Result.success)` is the one that changes nothing.
///
/// It has the whole `ReaderTResult` surface (functor, applicative, monad, Kleisli composition,
/// operators), plus the input-side ``ReaderTResult/contramap(_:)``, the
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

// MARK: - Category

public extension ReaderTResult {
    /// Runs this conversion, then `next` on its output: arrow composition in the Kleisli category of
    /// `Result`. The first failure wins.
    /// (>>>) :: Convert a b -> Convert b c -> Convert a c
    /// - Parameter next: The conversion of this one's output.
    /// - Returns: A conversion from this one's input to `next`'s output.
    func andThen<Next>(_ next: ReaderTResult<A, E, Next>) -> ReaderTResult<Env, E, Next> {
        ReaderTResult<Env, E, Next> { input in run(input).flatMap(next.run) }
    }
}

// MARK: - Failure side

public extension ReaderTResult where Env: Sendable, A: Sendable {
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
