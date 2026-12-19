// SPDX-License-Identifier: Apache-2.0

// MonadError under the naming standard (#127): the same names the stacks with an Either layer use.

public extension Either {
    /// A `left`, as a failure.
    /// throwError :: e -> Either e a
    /// - Parameter error: The left value.
    /// - Returns: `.left(error)`.
    static func throwError(_ error: A) -> Either {
        .left(error)
    }

    /// Recovers from a `left` with `handler`; a `right` is kept.
    /// catchError :: Either e a -> (e -> Either e a) -> Either e a
    /// - Parameter handler: Builds the either that replaces a `left`.
    /// - Returns: `self` when it is a `right`, otherwise `handler(left)`.
    func catchError(_ handler: (A) -> Either) -> Either {
        switch self {
        case let .left(error):
            handler(error)

        case .right:
            self
        }
    }
}
