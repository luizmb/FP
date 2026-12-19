// SPDX-License-Identifier: Apache-2.0

// MonadError under the naming standard (#127): `Optional`'s error is `()`, as on the stacks with an
// Optional layer.

public extension Optional {
    /// The absent value, as a failure.
    /// throwError :: () -> Maybe a
    /// - Returns: `nil`.
    static func throwError() -> Wrapped? {
        nil
    }

    /// Recovers from `nil` with `handler`; a value is kept.
    /// catchError :: Maybe a -> (() -> Maybe a) -> Maybe a
    /// - Parameter handler: Builds the optional that replaces `nil`.
    /// - Returns: `self` when it holds a value, otherwise `handler()`.
    func catchError(_ handler: () -> Wrapped?) -> Wrapped? {
        self ?? handler()
    }
}
