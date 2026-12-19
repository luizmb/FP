// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// A printer: turns a `U` into output, producing a `V`, or fails with an `E`.
///
/// ``Parser``'s dual, built from existing pieces:
///
/// | | reads | as | writes / produces |
/// |---|---|---|---|
/// | `Parser<Input, E, V>` | the text | `StatefulTResult<Input, E, V>` (it consumes) | `V` |
/// | `Printer<Output, E, U, V>` | the value `U` | `Reader<U, ResultTWriter<E, EndoMut<Output>, V>>` | the text and `V` |
///
/// A printer only appends: never reads or rewrites what's already printed. That's a `Writer`. Its log
/// is ``EndoMut``: each piece is an "append this in place" step, combining two is composing them
/// (nothing is copied), and the output is built once, in place, when the printer runs (``print(_:into:)``).
/// `Output` only needs to be something you can append to, not a ``Monoid``.
///
/// Two value types, as in Xia, Orchard and Wang's biparsers:
/// - **`U`, what it prints.** Contravariant: ``comap(_:)`` and ``contramap(_:)`` adapt it.
/// - **`V`, what it produces**, usually the value it just printed. Covariant: ``map(_:)``,
///   ``pure(_:)``, ``flatMap(_:)``, so a printed value can decide what's printed next.
///
/// The classic printer (`a -> output`) is the case `V == Void`: `Writer<EndoMut<Output>, Void>`
/// carries just the log, so it's a ``Convert``: ``classic`` and ``init(_:)``. Named ``ClassicPrinter``. Its `product`, `sum`
/// and `<>` are `ReaderTResult`'s, since `EndoMut` is a `Monoid`.
public struct Printer<Output: Sendable, E: Error, U: Sendable, V: Sendable>: Sendable {
    /// What a printer writes: in-place appends, composed.
    public typealias Log = EndoMut<Output>
    /// The stack one value prints into.
    public typealias Stack<A> = ResultTWriter<E, Log, A>

    /// The underlying reader of a stack.
    public let rawValue: Reader<U, Stack<V>>

    /// Wraps a reader of a stack as a printer.
    @inlinable
    public init(rawValue: Reader<U, Stack<V>>) {
        self.rawValue = rawValue
    }

    /// A printer from a function into the stack.
    /// - Parameter print: Builds, from a `U`, the stack that writes its printed form.
    @inlinable
    public init(_ print: @escaping @Sendable (U) -> Stack<V>) {
        rawValue = Reader(print)
    }

    /// The stack that prints `value`.
    @inlinable
    public func callAsFunction(_ value: U) -> Stack<V> {
        rawValue(value)
    }

    /// Prints `value`, appending to `output` in place. On failure nothing is appended.
    /// - Parameters:
    ///   - value: The value to print.
    ///   - output: The output to append to.
    /// - Returns: The produced value, or why `value` can't be printed.
    @inlinable
    public func print(_ value: U, into output: inout Output) -> Result<V, E> {
        switch rawValue(value).rawValue {
        case let .success(written):
            written.log.runEndoMut(&output)
            return .success(written.value)

        case let .failure(error):
            return .failure(error)
        }
    }

    /// Prints `value` after `initial`.
    /// - Returns: The produced value or the failure, and the output.
    @inlinable
    public func run(_ value: U, appendingTo initial: Output) -> (result: Result<V, E>, output: Output) {
        var output = initial
        let result = print(value, into: &output)
        return (result, output)
    }

    /// A stack that writes `append` and produces `value`.
    @inlinable
    public static func write(_ value: V, _ append: @escaping @Sendable (inout Output) -> Void) -> Stack<V> {
        Stack<V>(.success(Writer(value, EndoMut(append))))
    }

    /// A stack that fails with `error`.
    /// A successful step that produced `value` and writes `log`.
    @inlinable
    static func write(_ value: V, _ log: Log) -> Stack<V> {
        Stack<V>(.success(Writer(value, log)))
    }

    @inlinable
    public static func failing(_ error: E) -> Stack<V> {
        Stack<V>(.failure(error))
    }
}

// MARK: - Functor, Monad (in V)

public extension Printer {
    /// Transforms the produced value. What's printed doesn't change.
    /// fmap :: (v -> w) -> Printer u v -> Printer u w
    @inlinable
    func map<W: Sendable>(_ fn: @escaping @Sendable (V) -> W) -> Printer<Output, E, U, W> {
        Printer<Output, E, U, W> { value in
            switch self(value).rawValue {
            case let .success(written):
                Printer<Output, E, U, W>.write(fn(written.value), written.log)

            case let .failure(error):
                Printer<Output, E, U, W>.failing(error)
            }
        }
    }

    /// Curried, point-free form of ``map(_:)``.
    @inlinable
    static func fmap<W: Sendable>(_ fn: @escaping @Sendable (V) -> W) -> @Sendable (Printer) -> Printer<Output, E, U, W> {
        { $0.map(fn) }
    }

    /// Prints nothing, producing `value`.
    /// return :: v -> Printer u v
    @inlinable
    static func pure(_ value: V) -> Printer {
        Printer(const(.pure(value)))
    }

    /// Prints with `self`, then with the printer built from what it produced, the same `U` to both.
    /// (>>=) :: Printer u v -> (v -> Printer u w) -> Printer u w
    @inlinable
    func flatMap<W: Sendable>(_ fn: @escaping @Sendable (V) -> Printer<Output, E, U, W>) -> Printer<Output, E, U, W> {
        Printer<Output, E, U, W> { value in
            switch self(value).rawValue {
            case let .success(first):
                switch fn(first.value)(value).rawValue {
                case let .success(second):
                    Printer<Output, E, U, W>.write(second.value, EndoMut.combine(first.log, second.log))

                case let .failure(error):
                    Printer<Output, E, U, W>.failing(error)
                }

            case let .failure(error):
                Printer<Output, E, U, W>.failing(error)
            }
        }
    }

    /// Curried, point-free form of ``flatMap(_:)``.
    @inlinable
    static func bind<W: Sendable>(
        _ fn: @escaping @Sendable (V) -> Printer<Output, E, U, W>
    ) -> @Sendable (Printer) -> Printer<Output, E, U, W> {
        { $0.flatMap(fn) }
    }

    /// Kleisli composition, left to right.
    @inlinable
    static func kleisli<A0, W: Sendable>(
        _ fn1: @escaping @Sendable (A0) -> Printer,
        _ fn2: @escaping @Sendable (V) -> Printer<Output, E, U, W>
    ) -> @Sendable (A0) -> Printer<Output, E, U, W> {
        { fn1($0).flatMap(fn2) }
    }

    /// Kleisli composition, right to left.
    @inlinable
    static func kleisliBack<A0, W: Sendable>(
        _ fn2: @escaping @Sendable (V) -> Printer<Output, E, U, W>,
        _ fn1: @escaping @Sendable (A0) -> Printer
    ) -> @Sendable (A0) -> Printer<Output, E, U, W> {
        kleisli(fn1, fn2)
    }
}

// MARK: - Contravariant (in U)

public extension Printer {
    /// Adapts what's printed: `fn` extracts the `U` to print from a `U2`, or fails when there's none.
    /// comap :: (u' -> Maybe u) -> Printer u v -> Printer u' v
    @inlinable
    func comap<U2: Sendable>(_ fn: @escaping @Sendable (U2) -> Result<U, E>) -> Printer<Output, E, U2, V> {
        Printer<Output, E, U2, V> { value in
            switch fn(value) {
            case let .success(extracted):
                self(extracted)

            case let .failure(error):
                Printer.failing(error)
            }
        }
    }

    /// Adapts what's printed with a total function (`Reader.contramap`).
    /// contramap :: (u' -> u) -> Printer u v -> Printer u' v
    @inlinable
    func contramap<U2: Sendable>(_ fn: @escaping @Sendable (U2) -> U) -> Printer<Output, E, U2, V> {
        Printer<Output, E, U2, V>(rawValue: rawValue.contramap(fn))
    }
}

// MARK: - Errors, choice, recursion

public extension Printer {
    /// Fails with `error`, printing nothing.
    @inlinable
    static func throwError(_ error: E) -> Printer {
        Printer(const(failing(error)))
    }

    /// Recovers from a failure with the printer built from the error. The failed side's output is
    /// discarded with it.
    @inlinable
    func catchError(_ handler: @escaping @Sendable (E) -> Printer) -> Printer {
        Printer { value in
            let stack = self(value)
            return switch stack.rawValue {
            case .success:
                stack

            case let .failure(error):
                handler(error)(value)
            }
        }
    }

    /// Transforms the failure.
    @inlinable
    func mapError<E2: Error>(_ fn: @escaping @Sendable (E) -> E2) -> Printer<Output, E2, U, V> {
        Printer<Output, E2, U, V> { ResultTWriter(self($0).rawValue.mapError(fn)) }
    }

    /// Choice: prints with `lhs`, or, if it fails, with `rhs`. When both fail, the right failure wins;
    /// with a `Semigroup` error the two are combined.
    /// (<|>) :: Printer u v -> Printer u v -> Printer u v
    @inlinable
    static func alt(_ lhs: Printer, _ rhs: @autoclosure @escaping @Sendable () -> Printer) -> Printer {
        choice(lhs, rhs) { _, right in right }
    }

    /// Tries each printer in order.
    @inlinable
    static func oneOf(_ first: Printer, _ rest: Printer...) -> Printer {
        choosing(first, rest) { _, right in right }
    }

    /// A printer built only when it runs, so a format can refer to itself.
    @inlinable
    static func lazy(_ build: @escaping @Sendable () -> Printer) -> Printer {
        Printer { build()($0) }
    }

    /// The printer choice, with `merge` deciding the failure when both sides fail.
    /// `oneOf` as one loop: the first printer that succeeds wins; only when all fail are their failures
    /// merged, by running them again (a printer is a pure function of its value). Equivalent to folding
    /// ``choice(_:_:merge:)`` from the left, without merging on the success path.
    @inlinable
    internal static func choosing(
        _ first: Printer,
        _ rest: [Printer],
        merge: @escaping @Sendable (E, E) -> E
    ) -> Printer {
        Printer { value in
            let firstStack = first(value)
            guard case let .failure(firstError) = firstStack.rawValue else { return firstStack }
            for choice in rest {
                let stack = choice(value)
                guard case .failure = stack.rawValue else { return stack }
            }
            return failing(rest.reduce(firstError) { acc, choice in
                choice(value).rawValue.failure.map { merge(acc, $0) } ?? acc
            })
        }
    }

    @inlinable
    internal static func choice(
        _ lhs: Printer,
        _ rhs: @escaping @Sendable () -> Printer,
        merge: @escaping @Sendable (E, E) -> E
    ) -> Printer {
        lhs.catchError { leftError in rhs().mapError { merge(leftError, $0) } }
    }
}

public extension Printer where E: Semigroup {
    /// Choice, as ``Printer/alt(_:_:)``, combining both failures with `<>`.
    @inlinable
    static func alt(_ lhs: Printer, _ rhs: @autoclosure @escaping @Sendable () -> Printer) -> Printer {
        choice(lhs, rhs, merge: E.combine)
    }

    /// Tries each printer in order, combining the failures.
    @inlinable
    static func oneOf(_ first: Printer, _ rest: Printer...) -> Printer {
        choosing(first, rest, merge: E.combine)
    }
}

// MARK: - The classic printer (V == Void)

/// The classic printer (`a -> output`, Rendel and Ostermann; swift-parsing's): a ``Printer`` that
/// produces nothing, `V == Void`. It's a `Convert<A, EndoMut<Output>, E>` (``Printer/classic``), so its
/// `product`, `sum` and `<>` are `ReaderTResult`'s.
public typealias ClassicPrinter<Output: Sendable, E: Error, A: Sendable> = Printer<Output, E, A, Void>

public extension Printer where V == Void {
    /// The classic printer: a ``Convert`` from the value to its log. Its `product`, `sum` and `<>`
    /// are `ReaderTResult`'s.
    @inlinable
    var classic: Convert<U, Log, E> {
        Convert { self($0).rawValue.map(\.log) }
    }

    /// A printer from a classic one.
    /// - Parameter convert: Turns a value into its log.
    @inlinable
    init(_ convert: Convert<U, Log, E>) {
        self.init { value in ResultTWriter(convert.run(value).map { Writer((), $0) }) }
    }
}

// MARK: - Codec shape (U == V)

public extension Printer where U == V {
    /// Prints a pair, each part with its own printer, in order.
    @inlinable
    func zip<B: Sendable>(_ other: Printer<Output, E, B, B>) -> Printer<Output, E, (V, B), (V, B)> {
        Printer<Output, E, (V, B), (V, B)> { pair in self(pair.0).zip(other(pair.1)) }
    }

    /// Prints every element in order, as one flat log (not a chain of n compositions).
    @inlinable
    func many() -> Printer<Output, E, [V], [V]> {
        Printer<Output, E, [V], [V]> { values in printAll(values.map { (self($0), nil) }) }
    }

    /// Prints the elements with `separator` between them.
    @inlinable
    func sepBy(_ separator: Printer<Output, E, Void, Void>) -> Printer<Output, E, [V], [V]> {
        Printer<Output, E, [V], [V]> { values in
            printAll(values.enumerated().map { offset, value in (self(value), offset > 0 ? separator(()) : nil) })
        }
    }

    /// Prints nothing for `nil`.
    @inlinable
    func optional() -> Printer<Output, E, V?, V?> {
        Printer<Output, E, V?, V?> { value in
            value.map { self($0).map(Optional.some) } ?? .pure(nil)
        }
    }

    /// Prints `self`, then `other` (a `Void` printer: a separator, a terminator).
    @inlinable
    func seqLeft(_ other: Printer<Output, E, Void, Void>) -> Printer {
        Printer { value in self(value).seqLeft(other(())) }
    }

    /// Prints through a partial isomorphism: un-applies it, then prints.
    @inlinable
    func map<B: Sendable>(_ iso: PartialIso<V, B, E>) -> Printer<Output, E, B, B> {
        Printer<Output, E, B, B> { value in
            switch iso.unapply(value) {
            case let .success(inner):
                self(inner).map(const(value))

            case let .failure(error):
                Printer<Output, E, B, B>.failing(error)
            }
        }
    }

    /// Prints each element (after its separator, if any) and collects the values, into one flat log.
    @inlinable
    func printAll(_ stacks: [(element: Stack<V>, separator: Printer<Output, E, Void, Void>.Stack<Void>?)]) -> Stack<[V]> {
        var values: [V] = []
        var logs: [Log] = []
        values.reserveCapacity(stacks.count)
        logs.reserveCapacity(stacks.count * 2)
        for (element, separator) in stacks {
            if let separator {
                switch separator.rawValue {
                case let .success(written):
                    logs.append(written.log)

                case let .failure(error):
                    return Printer<Output, E, [V], [V]>.failing(error)
                }
            }
            switch element.rawValue {
            case let .success(written):
                values.append(written.value)
                logs.append(written.log)

            case let .failure(error):
                return Printer<Output, E, [V], [V]>.failing(error)
            }
        }
        let flat = logs
        return Printer<Output, E, [V], [V]>.write(values) { output in
            for log in flat {
                log.runEndoMut(&output)
            }
        }
    }
}

public extension Printer where U == Void, V == Void {
    /// Prints `self` (a `Void` printer: a literal, a separator), then `other`.
    @inlinable
    func seqRight<B: Sendable>(_ other: Printer<Output, E, B, B>) -> Printer<Output, E, B, B> {
        Printer<Output, E, B, B> { value in self(()).seqRight(other(value)) }
    }
}
