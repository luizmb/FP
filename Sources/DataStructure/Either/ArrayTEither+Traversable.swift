// SPDX-License-Identifier: Apache-2.0
import CoreFP

public extension Array {
    /// traverse :: (a -> Either l b) -> [a] -> Either l [b]
    ///
    /// O(n): appends into one buffer and stops calling `f` at the first `left`.
    func traverse<L, B>(_ f: (Element) -> Either<L, B>) -> Either<L, [B]> {
        var result: [B] = []
        result.reserveCapacity(count)
        for element in self {
            switch f(element) {
            case let .right(b):
                result.append(b)

            case let .left(l):
                return .left(l)
            }
        }
        return .right(result)
    }

    /// sequence :: [Either l b] -> Either l [b]
    /// sequence = traverse id
    func sequence<L, B>() -> Either<L, [B]> where Element == Either<L, B> {
        traverse(CoreFP.id)
    }
}

public extension Optional {
    /// traverse :: (a -> Either l b) -> Maybe a -> Either l (Maybe b)
    func traverse<L, B>(_ f: (Wrapped) -> Either<L, B>) -> Either<L, B?> {
        switch self {
        case .none:
            .right(nil)

        case let .some(a):
            f(a).map(B?.some)
        }
    }

    /// sequence :: Maybe (Either l b) -> Either l (Maybe b)
    func sequence<L, B>() -> Either<L, B?> where Wrapped == Either<L, B> {
        traverse(CoreFP.id)
    }
}

public extension Either {
    /// traverse :: (b -> Either l c) -> Either a b -> Either l (Either a c)
    func traverse<FL, C>(_ f: (B) -> Either<FL, C>) -> Either<FL, Either<A, C>> {
        switch self {
        case let .left(a):
            .right(.left(a))

        case let .right(b):
            f(b).map(Either<A, C>.right)
        }
    }

    /// sequence :: Either a (Either l c) -> Either l (Either a c)
    func sequence<FL, C>() -> Either<FL, Either<A, C>> where B == Either<FL, C> {
        traverse(CoreFP.id)
    }
}

public extension Validation {
    /// traverse :: (a -> Either l b) -> Validation e a -> Either l (Validation e b)
    func traverse<L, B>(_ f: (A) -> Either<L, B>) -> Either<L, Validation<E, B>> {
        switch self {
        case let .failure(e):
            .right(.failure(e))

        case let .success(a):
            f(a).map(Validation<E, B>.success)
        }
    }

    /// sequence :: Validation e (Either l b) -> Either l (Validation e b)
    func sequence<L, B>() -> Either<L, Validation<E, B>> where A == Either<L, B> {
        traverse(CoreFP.id)
    }
}

public extension Writer {
    /// traverse :: (a -> Either l b) -> Writer w a -> Either l (Writer w b)
    func traverse<L, B>(_ f: (A) -> Either<L, B>) -> Either<L, Writer<W, B>> {
        switch f(value) {
        case let .left(l):
            .left(l)

        case let .right(b):
            .right(Writer<W, B>(b, log))
        }
    }

    /// sequence :: Writer w (Either l b) -> Either l (Writer w b)
    func sequence<L, B>() -> Either<L, Writer<W, B>> where A == Either<L, B> {
        traverse(CoreFP.id)
    }
}
