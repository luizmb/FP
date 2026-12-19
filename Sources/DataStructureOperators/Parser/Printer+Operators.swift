// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure

/// (<$>) :: (v -> w) -> Printer u v -> Printer u w
public func <£> <Output, E: Error, U: Sendable, V: Sendable, W: Sendable>(
    _ fn: @escaping @Sendable (V) -> W,
    _ printer: Printer<Output, E, U, V>
) -> Printer<Output, E, U, W> {
    printer.map(fn)
}

/// (<&>) :: Printer u v -> (v -> w) -> Printer u w
public func <&> <Output, E: Error, U: Sendable, V: Sendable, W: Sendable>(
    _ printer: Printer<Output, E, U, V>,
    _ fn: @escaping @Sendable (V) -> W
) -> Printer<Output, E, U, W> {
    fn <£> printer
}

/// (<$>) :: PartialIso a b -> Printer a a -> Printer b b. Prints through the iso's inverse.
public func <£> <Output, E: Error, A: Sendable, B: Sendable>(
    _ iso: PartialIso<A, B, E>,
    _ printer: Printer<Output, E, A, A>
) -> Printer<Output, E, B, B> {
    printer.map(iso)
}

/// (<&>) :: Printer a a -> PartialIso a b -> Printer b b
public func <&> <Output, E: Error, A: Sendable, B: Sendable>(
    _ printer: Printer<Output, E, A, A>,
    _ iso: PartialIso<A, B, E>
) -> Printer<Output, E, B, B> {
    iso <£> printer
}

/// (>>=) :: Printer u v -> (v -> Printer u w) -> Printer u w
public func >>- <Output, E: Error, U: Sendable, V: Sendable, W: Sendable>(
    _ printer: Printer<Output, E, U, V>,
    _ fn: @escaping @Sendable (V) -> Printer<Output, E, U, W>
) -> Printer<Output, E, U, W> {
    printer.flatMap(fn)
}

/// (=<<) :: (v -> Printer u w) -> Printer u v -> Printer u w
public func -<< <Output, E: Error, U: Sendable, V: Sendable, W: Sendable>(
    _ fn: @escaping @Sendable (V) -> Printer<Output, E, U, W>,
    _ printer: Printer<Output, E, U, V>
) -> Printer<Output, E, U, W> {
    printer >>- fn
}

/// (>=>) :: (a0 -> Printer u v) -> (v -> Printer u w) -> a0 -> Printer u w
public func >=> <Output, E: Error, A0, U: Sendable, V: Sendable, W: Sendable>(
    _ fn1: @escaping @Sendable (A0) -> Printer<Output, E, U, V>,
    _ fn2: @escaping @Sendable (V) -> Printer<Output, E, U, W>
) -> @Sendable (A0) -> Printer<Output, E, U, W> {
    Printer<Output, E, U, V>.kleisli(fn1, fn2)
}

/// (<=<) :: (v -> Printer u w) -> (a0 -> Printer u v) -> a0 -> Printer u w
public func <=< <Output, E: Error, A0, U: Sendable, V: Sendable, W: Sendable>(
    _ fn2: @escaping @Sendable (V) -> Printer<Output, E, U, W>,
    _ fn1: @escaping @Sendable (A0) -> Printer<Output, E, U, V>
) -> @Sendable (A0) -> Printer<Output, E, U, W> {
    fn1 >=> fn2
}

/// (*>) :: Printer () () -> Printer a a -> Printer a a
public func *> <Output, E: Error, A: Sendable>(
    _ lhs: Printer<Output, E, Void, Void>,
    _ rhs: Printer<Output, E, A, A>
) -> Printer<Output, E, A, A> {
    lhs.seqRight(rhs)
}

/// (<*) :: Printer a a -> Printer () () -> Printer a a
public func <* <Output, E: Error, A: Sendable>(
    _ lhs: Printer<Output, E, A, A>,
    _ rhs: Printer<Output, E, Void, Void>
) -> Printer<Output, E, A, A> {
    lhs.seqLeft(rhs)
}

/// (<|>) :: Printer u v -> Printer u v -> Printer u v. Left, else right on the output as it was.
public func <|> <Output, E: Error, U: Sendable, V: Sendable>(
    _ lhs: Printer<Output, E, U, V>,
    _ rhs: @autoclosure @escaping @Sendable () -> Printer<Output, E, U, V>
) -> Printer<Output, E, U, V> {
    Printer.alt(lhs, rhs())
}

/// (<|>) :: Printer u v -> Printer u v -> Printer u v, combining both failures with `<>`.
public func <|> <Output, E: Error, U: Sendable, V: Sendable>(
    _ lhs: Printer<Output, E, U, V>,
    _ rhs: @autoclosure @escaping @Sendable () -> Printer<Output, E, U, V>
) -> Printer<Output, E, U, V> where E: Semigroup {
    Printer.alt(lhs, rhs())
}
