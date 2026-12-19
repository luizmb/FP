// SPDX-License-Identifier: Apache-2.0

// MonadError under the naming standard (#127): the same names the stacks with a Result layer use.

public extension Result {
    /// A failure, as a `Result`.
    /// throwError :: e -> Either e a
    /// - Parameter error: The failure.
    /// - Returns: `.failure(error)`.
    static func throwError(_ error: Failure) -> Result {
        .failure(error)
    }

    /// Recovers from a failure with `handler`; a success is kept.
    /// catchError :: Either e a -> (e -> Either e a) -> Either e a
    /// - Parameter handler: Builds the result that replaces a failure.
    /// - Returns: `self` when it succeeded, otherwise `handler(error)`.
    func catchError(_ handler: (Failure) -> Result) -> Result {
        switch self {
        case .success:
            self

        case let .failure(error):
            handler(error)
        }
    }
}
