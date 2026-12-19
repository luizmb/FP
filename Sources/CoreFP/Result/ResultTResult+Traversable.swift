// SPDX-License-Identifier: Apache-2.0

public extension Result {
    /// traverse :: (a -> Either e2 b) -> Either e a -> Either e2 (Either e b)
    /// A failure is kept inside; only `f`'s failure fails the traversal.
    func traverse<B, E2: Error>(_ f: (Success) -> Result<B, E2>) -> Result<Result<B, Failure>, E2> {
        switch self {
        case let .failure(e):
            .success(.failure(e))

        case let .success(a):
            f(a).map(Result<B, Failure>.success)
        }
    }

    /// sequence :: Either e (Either e2 b) -> Either e2 (Either e b)
    func sequence<B, E2: Error>() -> Result<Result<B, Failure>, E2> where Success == Result<B, E2> {
        traverse(id)
    }
}
