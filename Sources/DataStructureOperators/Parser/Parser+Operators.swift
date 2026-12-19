// SPDX-License-Identifier: Apache-2.0
import CoreFP
import CoreFPOperators
import DataStructure

/// (<$>) :: (a -> b) -> Parser a -> Parser b
public func <£> <Input, E: Error, A: Sendable, B: Sendable>(
    _ fn: @escaping @Sendable (A) -> B,
    _ parser: Parser<Input, E, A>
) -> Parser<Input, E, B> {
    parser.map(fn)
}

/// (<&>) :: Parser a -> (a -> b) -> Parser b
public func <&> <Input, E: Error, A: Sendable, B: Sendable>(
    _ parser: Parser<Input, E, A>,
    _ fn: @escaping @Sendable (A) -> B
) -> Parser<Input, E, B> {
    fn <£> parser
}

/// ($>) :: Parser a -> b -> Parser b
public func £> <Input, E: Error, A: Sendable, B: Sendable>(
    _ parser: Parser<Input, E, A>,
    _ value: B
) -> Parser<Input, E, B> {
    parser.map(const(value))
}

/// (<$) :: b -> Parser a -> Parser b
public func <£ <Input, E: Error, A: Sendable, B: Sendable>(
    _ value: B,
    _ parser: Parser<Input, E, A>
) -> Parser<Input, E, B> {
    parser £> value
}

/// (<*>) :: Parser (a -> b) -> Parser a -> Parser b
public func <*> <Input, E: Error, A: Sendable, B: Sendable>(
    _ ff: Parser<Input, E, @Sendable (A) -> B>,
    _ fa: Parser<Input, E, A>
) -> Parser<Input, E, B> {
    Parser<Input, E, B>.apply(ff, fa)
}

/// (*>) :: Parser a -> Parser b -> Parser b
public func *> <Input, E: Error, A: Sendable, B: Sendable>(
    _ lhs: Parser<Input, E, A>,
    _ rhs: Parser<Input, E, B>
) -> Parser<Input, E, B> {
    lhs.seqRight(rhs)
}

/// (<*) :: Parser a -> Parser b -> Parser a
public func <* <Input, E: Error, A: Sendable, B: Sendable>(
    _ lhs: Parser<Input, E, A>,
    _ rhs: Parser<Input, E, B>
) -> Parser<Input, E, A> {
    lhs.seqLeft(rhs)
}

/// (>>=) :: Parser a -> (a -> Parser b) -> Parser b
public func >>- <Input, E: Error, A: Sendable, B: Sendable>(
    _ parser: Parser<Input, E, A>,
    _ fn: @escaping @Sendable (A) -> Parser<Input, E, B>
) -> Parser<Input, E, B> {
    parser.flatMap(fn)
}

/// (=<<) :: (a -> Parser b) -> Parser a -> Parser b
public func -<< <Input, E: Error, A: Sendable, B: Sendable>(
    _ fn: @escaping @Sendable (A) -> Parser<Input, E, B>,
    _ parser: Parser<Input, E, A>
) -> Parser<Input, E, B> {
    parser >>- fn
}

/// (>=>) :: (a0 -> Parser a) -> (a -> Parser b) -> a0 -> Parser b
public func >=> <Input, E: Error, A0, A: Sendable, B: Sendable>(
    _ fn1: @escaping @Sendable (A0) -> Parser<Input, E, A>,
    _ fn2: @escaping @Sendable (A) -> Parser<Input, E, B>
) -> @Sendable (A0) -> Parser<Input, E, B> {
    Parser<Input, E, A>.kleisli(fn1, fn2)
}

/// (<=<) :: (a -> Parser b) -> (a0 -> Parser a) -> a0 -> Parser b
public func <=< <Input, E: Error, A0, A: Sendable, B: Sendable>(
    _ fn2: @escaping @Sendable (A) -> Parser<Input, E, B>,
    _ fn1: @escaping @Sendable (A0) -> Parser<Input, E, A>
) -> @Sendable (A0) -> Parser<Input, E, B> {
    fn1 >=> fn2
}

/// (<|>) :: Parser a -> Parser a -> Parser a. Parsec choice: the right side runs only when the left
/// one failed without consuming input.
public func <|> <Input, E: Error, A: Sendable>(
    _ lhs: Parser<Input, E, A>,
    _ rhs: @autoclosure @escaping @Sendable () -> Parser<Input, E, A>
) -> Parser<Input, E, A> {
    Parser.alt(lhs, rhs())
}

/// (<|>) :: Parser a -> Parser a -> Parser a. Parsec choice, combining both failures with `<>` when
/// neither side consumed input.
public func <|> <Input, E: Error, A: Sendable>(
    _ lhs: Parser<Input, E, A>,
    _ rhs: @autoclosure @escaping @Sendable () -> Parser<Input, E, A>
) -> Parser<Input, E, A> where E: Semigroup {
    Parser.alt(lhs, rhs())
}
