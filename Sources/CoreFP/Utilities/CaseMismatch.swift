// SPDX-License-Identifier: Apache-2.0

/// The failure of a prism's partial iso when the whole isn't the prism's case.
///
/// Carries the value that didn't match, so the caller can report what it got. Convert it to a
/// domain error with `mapError`, or with `embed` when that error has a case for it.
///
/// ```swift
/// enum Route { case home; case episode(id: Int) }
/// let episode = Route.prism.episode.partial()     // PartialIso<Int, Route, CaseMismatch<Route>>
/// episode.unapply(.home)                      // .failure(CaseMismatch(value: .home))
/// ```
public struct CaseMismatch<S: Sendable>: Error {
    /// The whole that isn't the expected case.
    public let value: S

    /// Wraps the value that didn't match.
    /// - Parameter value: The whole that isn't the expected case.
    public init(value: S) {
        self.value = value
    }
}

extension CaseMismatch: Equatable where S: Equatable {}

public extension Prism where S: Sendable {
    /// This prism as a partial iso from the case's value to the whole, failing with
    /// ``CaseMismatch`` when the whole isn't this case. `apply` is `review` (it never fails),
    /// `unapply` is `preview`.
    /// - Returns: A partial iso from `A` to `S`.
    func partial() -> PartialIso<A, S, CaseMismatch<S>> {
        partial(mismatch: CaseMismatch.init)
    }
}
