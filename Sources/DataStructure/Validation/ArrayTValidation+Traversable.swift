// SPDX-License-Identifier: Apache-2.0
import CoreFP

public extension Array {
    /// traverse :: Semigroup e => (a -> Validation e b) -> [a] -> Validation e [b]
    ///
    /// One pass: calls `f` on every element and accumulates every failure with `sconcat`.
    func traverse<E: Semigroup, B>(_ f: (Element) -> Validation<E, B>) -> Validation<E, [B]> {
        var values: [B] = []
        values.reserveCapacity(count)
        var errors: [E] = []
        for element in self {
            switch f(element) {
            case let .success(b):
                values.append(b)

            case let .failure(e):
                errors.append(e)
            }
        }
        guard let first = errors.first else { return .success(values) }
        return .failure(E.sconcat(first, errors.dropFirst()))
    }

    /// sequence :: Semigroup e => [Validation e b] -> Validation e [b]
    func sequence<E: Semigroup, B>() -> Validation<E, [B]> where Element == Validation<E, B> {
        traverse(CoreFP.id)
    }
}

public extension Optional {
    /// traverse :: (a -> Validation e b) -> Maybe a -> Validation e (Maybe b)
    func traverse<E: Semigroup, B>(_ f: (Wrapped) -> Validation<E, B>) -> Validation<E, B?> {
        switch self {
        case .none:
            .success(nil)

        case let .some(a):
            f(a).map(B?.some)
        }
    }

    /// sequence :: Maybe (Validation e b) -> Validation e (Maybe b)
    func sequence<E: Semigroup, B>() -> Validation<E, B?> where Wrapped == Validation<E, B> {
        traverse(CoreFP.id)
    }
}

public extension Either {
    /// traverse :: (b -> Validation e c) -> Either a b -> Validation e (Either a c)
    func traverse<FE: Semigroup, C>(_ f: (B) -> Validation<FE, C>) -> Validation<FE, Either<A, C>> {
        switch self {
        case let .left(a):
            .success(.left(a))

        case let .right(b):
            f(b).map(Either<A, C>.right)
        }
    }

    /// sequence :: Either a (Validation e c) -> Validation e (Either a c)
    func sequence<FE: Semigroup, C>() -> Validation<FE, Either<A, C>> where B == Validation<FE, C> {
        traverse(CoreFP.id)
    }
}

public extension Validation {
    /// traverse :: (a -> Validation e2 b) -> Validation e a -> Validation e2 (Validation e b)
    func traverse<FE: Semigroup, B>(_ f: (A) -> Validation<FE, B>) -> Validation<FE, Validation<E, B>> {
        switch self {
        case let .failure(e):
            .success(.failure(e))

        case let .success(a):
            f(a).map(Validation<E, B>.success)
        }
    }

    /// sequence :: Validation e (Validation e2 b) -> Validation e2 (Validation e b)
    func sequence<FE: Semigroup, B>() -> Validation<FE, Validation<E, B>> where A == Validation<FE, B> {
        traverse(CoreFP.id)
    }
}

public extension Writer {
    /// traverse :: (a -> Validation e b) -> Writer w a -> Validation e (Writer w b)
    func traverse<FE: Semigroup, B>(_ f: (A) -> Validation<FE, B>) -> Validation<FE, Writer<W, B>> {
        switch f(value) {
        case let .failure(e):
            .failure(e)

        case let .success(b):
            .success(Writer<W, B>(b, log))
        }
    }

    /// sequence :: Writer w (Validation e b) -> Validation e (Writer w b)
    func sequence<FE: Semigroup, B>() -> Validation<FE, Writer<W, B>> where A == Validation<FE, B> {
        traverse(CoreFP.id)
    }
}
