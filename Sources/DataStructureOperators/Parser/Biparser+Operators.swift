// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure

/// (<$>) :: (v -> w) -> Biparser u v -> Biparser u w
public func <£> <Input, E: Error, U: Sendable, V: Sendable, W: Sendable>(
    _ fn: @escaping @Sendable (V) -> W,
    _ biparser: Biparser<Input, E, U, V>
) -> Biparser<Input, E, U, W> {
    biparser.map(fn)
}

/// (<&>) :: Biparser u v -> (v -> w) -> Biparser u w
public func <&> <Input, E: Error, U: Sendable, V: Sendable, W: Sendable>(
    _ biparser: Biparser<Input, E, U, V>,
    _ fn: @escaping @Sendable (V) -> W
) -> Biparser<Input, E, U, W> {
    fn <£> biparser
}

/// (<$>) :: PartialIso a b -> Codec a -> Codec b. Maps both directions through the iso.
public func <£> <Input, E: Error, A: Sendable, B: Sendable>(
    _ iso: PartialIso<A, B, E>,
    _ codec: Codec<Input, E, A>
) -> Codec<Input, E, B> {
    codec.map(iso)
}

/// (<&>) :: Codec a -> PartialIso a b -> Codec b
public func <&> <Input, E: Error, A: Sendable, B: Sendable>(
    _ codec: Codec<Input, E, A>,
    _ iso: PartialIso<A, B, E>
) -> Codec<Input, E, B> {
    iso <£> codec
}

/// (>>=) :: Biparser u v -> (v -> Biparser u w) -> Biparser u w
public func >>- <Input, E: Error, U: Sendable, V: Sendable, W: Sendable>(
    _ biparser: Biparser<Input, E, U, V>,
    _ fn: @escaping @Sendable (V) -> Biparser<Input, E, U, W>
) -> Biparser<Input, E, U, W> {
    biparser.flatMap(fn)
}

/// (=<<) :: (v -> Biparser u w) -> Biparser u v -> Biparser u w
public func -<< <Input, E: Error, U: Sendable, V: Sendable, W: Sendable>(
    _ fn: @escaping @Sendable (V) -> Biparser<Input, E, U, W>,
    _ biparser: Biparser<Input, E, U, V>
) -> Biparser<Input, E, U, W> {
    biparser >>- fn
}

/// (*>) :: Codec () -> Codec a -> Codec a
public func *> <Input, E: Error, A: Sendable>(
    _ lhs: Codec<Input, E, Void>,
    _ rhs: Codec<Input, E, A>
) -> Codec<Input, E, A> {
    lhs.seqRight(rhs)
}

/// (<*) :: Codec a -> Codec () -> Codec a
public func <* <Input, E: Error, A: Sendable>(
    _ lhs: Codec<Input, E, A>,
    _ rhs: Codec<Input, E, Void>
) -> Codec<Input, E, A> {
    lhs.seqLeft(rhs)
}

/// (<|>) :: Biparser u v -> Biparser u v -> Biparser u v. Parsec choice when parsing; left, else
/// right when printing.
public func <|> <Input, E: Error, U: Sendable, V: Sendable>(
    _ lhs: Biparser<Input, E, U, V>,
    _ rhs: @autoclosure @escaping @Sendable () -> Biparser<Input, E, U, V>
) -> Biparser<Input, E, U, V> {
    Biparser.alt(lhs, rhs())
}

/// (<|>) :: Biparser u v -> Biparser u v -> Biparser u v, combining both failures with `<>`.
public func <|> <Input, E: Error, U: Sendable, V: Sendable>(
    _ lhs: Biparser<Input, E, U, V>,
    _ rhs: @autoclosure @escaping @Sendable () -> Biparser<Input, E, U, V>
) -> Biparser<Input, E, U, V> where E: Semigroup {
    Biparser.alt(lhs, rhs())
}
