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
/// A printer only appends: never reads or rewrites what's already printed. That's a `Writer` whose log
/// is ``EndoMut``, "append this in place". It's stored already run against the output, as
/// `(U, inout Output) -> Result<V, E>`, so composing printers allocates nothing per field or per join;
/// ``rawValue``, ``callAsFunction(_:)`` and ``classic`` give the stack back when it's needed.
///
/// Two value types, as in Xia, Orchard and Wang's biparsers:
/// - **`U`, what it prints.** Contravariant: ``comap(_:)`` and ``contramap(_:)`` adapt it.
/// - **`V`, what it produces**, usually the value it just printed. Covariant: ``map(_:)``,
///   ``pure(_:)``, ``flatMap(_:)``, so a printed value can decide what's printed next.
///
/// The classic printer (`a -> output`) is the case `V == Void`: `Writer<EndoMut<Output>, Void>`
/// carries just the log. Named ``ClassicPrinter``, it's a ``Monoid`` with ``product(_:)`` and ``sum(_:)``,
/// and ``classic`` / ``init(_:)`` view it as a ``Convert``.
public struct Printer<Output: RangeReplaceableCollection & Sendable, E: Error, U: Sendable, V: Sendable>: Sendable {
    /// What a printer writes: in-place appends, composed.
    public typealias Log = EndoMut<Output>
    /// The stack one value prints into.
    public typealias Stack<A> = ResultTWriter<E, Log, A>

    /// Appends a value's printed form. On failure it may leave part of it behind: whoever recovers
    /// from the failure (``print(_:into:)``, a choice) removes it, see ``printOrRestore(_:_:)``.
    @usableFromInline
    let printInto: @Sendable (U, inout Output) -> Result<V, E>

    /// A printer that writes straight to the output: the cheapest form, with no log in between.
    ///
    /// ```swift
    /// let byte = Printer<[UInt8], Never, UInt8, UInt8> { value, output in
    ///     output.append(value)
    ///     return .success(value)
    /// }
    /// ```
    /// - Parameter printInto: Appends a `U`'s printed form to the output and produces a `V`, or fails.
    ///   It must only append. What it appended before failing is removed.
    @inlinable
    public init(_ printInto: @escaping @Sendable (U, inout Output) -> Result<V, E>) {
        self.printInto = printInto
    }

    /// Wraps a reader of a stack as a printer.
    @inlinable
    public init(rawValue: Reader<U, Stack<V>>) {
        self.init(rawValue.run)
    }

    /// A printer from a function into the stack.
    /// - Parameter print: Builds, from a `U`, the stack that writes its printed form.
    @inlinable
    public init(_ print: @escaping @Sendable (U) -> Stack<V>) {
        self.init { value, output in
            switch print(value).rawValue {
            case let .success(written):
                written.log.runEndoMut(&output)
                return .success(written.value)

            case let .failure(error):
                return .failure(error)
            }
        }
    }

    /// The printer as a reader of a stack.
    @inlinable
    public var rawValue: Reader<U, Stack<V>> {
        Reader { self($0) }
    }

    /// The stack that prints `value`: prints it into a new output, which the stack's log appends.
    @inlinable
    public func callAsFunction(_ value: U) -> Stack<V> {
        var body = Output()
        switch printInto(value, &body) {
        case let .success(produced):
            let printed = body
            return Self.write(produced) { $0.append(contentsOf: printed) }

        case let .failure(error):
            return Self.failing(error)
        }
    }

    /// Prints `value`, appending to `output` in place. On failure nothing is appended.
    /// - Parameters:
    ///   - value: The value to print.
    ///   - output: The output to append to.
    /// - Returns: The produced value, or why `value` can't be printed.
    @inlinable
    public func print(_ value: U, into output: inout Output) -> Result<V, E> {
        printOrRestore(value, &output)
    }

    /// Prints `value`; on failure removes whatever was appended, by cutting the output back to its
    /// previous end. Nothing is copied.
    @inlinable
    func printOrRestore(_ value: U, _ output: inout Output) -> Result<V, E> {
        let end = output.endIndex
        let result = printInto(value, &output)
        if case .failure = result, output.endIndex != end {
            output.removeSubrange(end...)
        }
        return result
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
        Printer<Output, E, U, W> { value, output in printInto(value, &output).map(fn) }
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
        Printer { (_: U, _: inout Output) in .success(value) }
    }

    /// Prints with `self`, then with the printer built from what it produced, the same `U` to both.
    /// (>>=) :: Printer u v -> (v -> Printer u w) -> Printer u w
    @inlinable
    func flatMap<W: Sendable>(_ fn: @escaping @Sendable (V) -> Printer<Output, E, U, W>) -> Printer<Output, E, U, W> {
        Printer<Output, E, U, W> { value, output in
            switch printInto(value, &output) {
            case let .success(first):
                fn(first).printInto(value, &output)

            case let .failure(error):
                .failure(error)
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
        Printer<Output, E, U2, V> { value, output in
            switch fn(value) {
            case let .success(extracted):
                printInto(extracted, &output)

            case let .failure(error):
                .failure(error)
            }
        }
    }

    /// Adapts what's printed with a total function (`Reader.contramap`).
    /// contramap :: (u' -> u) -> Printer u v -> Printer u' v
    @inlinable
    func contramap<U2: Sendable>(_ fn: @escaping @Sendable (U2) -> U) -> Printer<Output, E, U2, V> {
        Printer<Output, E, U2, V> { value, output in printInto(fn(value), &output) }
    }
}

// MARK: - Errors, choice, recursion

public extension Printer {
    /// Fails with `error`, printing nothing.
    @inlinable
    static func throwError(_ error: E) -> Printer {
        Printer { (_: U, _: inout Output) in .failure(error) }
    }

    /// Recovers from a failure with the printer built from the error. The failed side's output is
    /// discarded with it.
    @inlinable
    func catchError(_ handler: @escaping @Sendable (E) -> Printer) -> Printer {
        Printer { value, output in
            let result = printOrRestore(value, &output)
            return switch result {
            case .success:
                result

            case let .failure(error):
                handler(error).printInto(value, &output)
            }
        }
    }

    /// Transforms the failure.
    @inlinable
    func mapError<E2: Error>(_ fn: @escaping @Sendable (E) -> E2) -> Printer<Output, E2, U, V> {
        Printer<Output, E2, U, V> { value, output in printInto(value, &output).mapError(fn) }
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
        Printer { value, output in build().printInto(value, &output) }
    }

    /// `oneOf` as one loop: the first printer that succeeds wins; only when all fail are their failures
    /// merged, by running them again (a printer is a pure function of its value). Equivalent to folding
    /// ``choice(_:_:merge:)`` from the left, without merging on the success path.
    @inlinable
    internal static func choosing(
        _ first: Printer,
        _ rest: [Printer],
        merge: @escaping @Sendable (E, E) -> E
    ) -> Printer {
        Printer { value, output in
            let firstResult = first.printOrRestore(value, &output)
            guard case let .failure(firstError) = firstResult else { return firstResult }
            for choice in rest {
                let result = choice.printOrRestore(value, &output)
                guard case .failure = result else { return result }
            }
            return .failure(rest.reduce(firstError) { acc, choice in
                choice.printOrRestore(value, &output).failure.map { merge(acc, $0) } ?? acc
            })
        }
    }

    /// The printer choice, with `merge` deciding the failure when both sides fail.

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
/// produces nothing, `V == Void`. Classic printers combine with `<>` (the same value, twice),
/// ``Printer/product(_:)`` (a pair) and ``Printer/sum(_:)`` (an `Either`), all in place.
public typealias ClassicPrinter<Output: RangeReplaceableCollection & Sendable, E: Error, A: Sendable> = Printer<Output, E, A, Void>

public extension Printer where V == Void {
    /// The classic printer as a ``Convert`` from the value to its log. Every run builds a log: to
    /// combine printers, use their own ``product(_:)``, ``sum(_:)`` and `<>`, which don't.
    @inlinable
    var classic: Convert<U, Log, E> {
        Convert { self($0).rawValue.map(\.log) }
    }

    /// A printer from a classic one.
    /// - Parameter convert: Turns a value into its log.
    @inlinable
    init(_ convert: Convert<U, Log, E>) {
        self.init { value, output in convert.run(value).map { $0.runEndoMut(&output) } }
    }

    /// Prints a pair: the first part with `self`, then the second with `other`.
    /// divided :: Printer a -> Printer b -> Printer (a, b)
    /// - Parameter other: The printer of the second part.
    /// - Returns: A printer of pairs.
    @inlinable
    func product<U2: Sendable>(_ other: ClassicPrinter<Output, E, U2>) -> ClassicPrinter<Output, E, (U, U2)> {
        ClassicPrinter<Output, E, (U, U2)> { pair, output in
            switch printInto(pair.0, &output) {
            case .success:
                other.printInto(pair.1, &output)

            case let .failure(error):
                .failure(error)
            }
        }
    }

    /// Prints an `Either`: a left value with `self`, a right value with `other`.
    /// chosen :: Printer a -> Printer b -> Printer (Either a b)
    /// - Parameter other: The printer of right values.
    /// - Returns: A printer of `Either`s.
    @inlinable
    func sum<U2: Sendable>(_ other: ClassicPrinter<Output, E, U2>) -> ClassicPrinter<Output, E, Either<U, U2>> {
        ClassicPrinter<Output, E, Either<U, U2>> { value, output in
            switch value {
            case let .left(left):
                printInto(left, &output)

            case let .right(right):
                other.printInto(right, &output)
            }
        }
    }
}

extension Printer: Semigroup where V == Void {
    /// Prints the same value with `lhs`, then with `rhs`. The first failure wins.
    /// - Parameters:
    ///   - lhs: The printer whose output comes first.
    ///   - rhs: The printer whose output comes second.
    /// - Returns: The combined printer.
    @inlinable
    public static func combine(_ lhs: Printer, _ rhs: Printer) -> Printer {
        Printer { value, output in
            switch lhs.printInto(value, &output) {
            case .success:
                rhs.printInto(value, &output)

            case let .failure(error):
                .failure(error)
            }
        }
    }

    /// Prints the same value with every printer in order, as one loop. Drives `mconcat` too.
    /// - Parameters:
    ///   - first: The first printer.
    ///   - rest: The printers after it.
    /// - Returns: The combined printer.
    @inlinable
    public static func sconcat(_ first: Printer, _ rest: ArraySlice<Printer>) -> Printer {
        Printer { value, output in
            var result = first.printInto(value, &output)
            for printer in rest {
                guard case .success = result else { return result }
                result = printer.printInto(value, &output)
            }
            return result
        }
    }
}

extension Printer: Monoid where V == Void {
    /// The printer that ignores its value and prints nothing.
    @inlinable
    public static var identity: Printer { pure(()) }
}

// MARK: - Codec shape (U == V)

public extension Printer where U == V {
    /// Prints a pair, each part with its own printer, in order.
    @inlinable
    func zip<B: Sendable>(_ other: Printer<Output, E, B, B>) -> Printer<Output, E, (V, B), (V, B)> {
        Printer<Output, E, (V, B), (V, B)> { pair, output in
            switch printInto(pair.0, &output) {
            case let .success(first):
                other.printInto(pair.1, &output).map { (first, $0) }

            case let .failure(error):
                .failure(error)
            }
        }
    }

    /// Prints every element in order.
    @inlinable
    func many() -> Printer<Output, E, [V], [V]> {
        Printer<Output, E, [V], [V]> { values, output in
            var produced: [V] = []
            produced.reserveCapacity(values.count)
            for value in values {
                switch printInto(value, &output) {
                case let .success(element):
                    produced.append(element)

                case let .failure(error):
                    return .failure(error)
                }
            }
            return .success(produced)
        }
    }

    /// Prints the elements with `separator` between them.
    @inlinable
    func sepBy(_ separator: Printer<Output, E, Void, Void>) -> Printer<Output, E, [V], [V]> {
        Printer<Output, E, [V], [V]> { values, output in
            var produced: [V] = []
            produced.reserveCapacity(values.count)
            for value in values {
                if !produced.isEmpty, case let .failure(error) = separator.printInto((), &output) {
                    return .failure(error)
                }
                switch printInto(value, &output) {
                case let .success(element):
                    produced.append(element)

                case let .failure(error):
                    return .failure(error)
                }
            }
            return .success(produced)
        }
    }

    /// Prints nothing for `nil`.
    @inlinable
    func optional() -> Printer<Output, E, V?, V?> {
        Printer<Output, E, V?, V?> { value, output in
            value.map { printInto($0, &output).map(Optional.some) } ?? .success(nil)
        }
    }

    /// Prints `self`, then `other` (a `Void` printer: a separator, a terminator).
    @inlinable
    func seqLeft(_ other: Printer<Output, E, Void, Void>) -> Printer {
        Printer { value, output in
            let result = printInto(value, &output)
            guard case .success = result, case let .failure(error) = other.printInto((), &output) else { return result }
            return .failure(error)
        }
    }

    /// Prints through a partial isomorphism: un-applies it, then prints.
    @inlinable
    func map<B: Sendable>(_ iso: PartialIso<V, B, E>) -> Printer<Output, E, B, B> {
        Printer<Output, E, B, B> { value, output in
            switch iso.unapply(value) {
            case let .success(inner):
                switch printInto(inner, &output) {
                case .success:
                    .success(value)

                case let .failure(error):
                    .failure(error)
                }

            case let .failure(error):
                .failure(error)
            }
        }
    }
}

public extension Printer where U == Void, V == Void {
    /// Prints `self` (a `Void` printer: a literal, a separator), then `other`.
    @inlinable
    func seqRight<B: Sendable>(_ other: Printer<Output, E, B, B>) -> Printer<Output, E, B, B> {
        Printer<Output, E, B, B> { value, output in
            switch printInto((), &output) {
            case .success:
                other.printInto(value, &output)

            case let .failure(error):
                .failure(error)
            }
        }
    }
}
