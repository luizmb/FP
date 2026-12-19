// SPDX-License-Identifier: Apache-2.0
import CoreFP

// MARK: - One-way projections

public extension Biparser {
    /// The printing half as a one-way arrow: prints a value into a new output.
    /// - Returns: A conversion from the value to its printed form.
    var encoder: Convert<U, Input, E> {
        Convert { value in self.print(value) }
    }
}

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index> {
    /// The parsing half as a one-way arrow over a whole input: fails unless all of it is read.
    /// - Returns: A conversion from an input to the value it describes.
    var decoder: Convert<Input, V, E> {
        Convert { input in self.parseAll(input) }
    }
}

// MARK: - Accepting one value

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index>, U == V, V: Equatable {
    /// Consumes and prints nothing, produces `value`, and refuses to print any other value: Rendel
    /// and Ostermann's `pure`. ``pure(_:)`` is the monadic one, which prints nothing whatever it's
    /// given.
    /// - Parameter value: The only value this codec stands for.
    static func exactly(_ value: V) -> Biparser {
        Biparser<Input, E, V, V>.pure(value).comap { candidate in
            candidate == value ? .success(candidate) : .failure(ParseError(expected: [String(describing: value)]))
        }
    }
}
