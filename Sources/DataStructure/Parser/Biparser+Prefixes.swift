// SPDX-License-Identifier: Apache-2.0
import CoreFP

// MARK: - Isolation and prefixes

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index> {
    /// `self` over exactly the next `count` elements, all of them consumed; prints `self` only if its
    /// printed form is exactly `count` elements long.
    /// - Parameter count: The number of elements.
    @inlinable
    func isolate(_ count: Int) -> Biparser {
        Biparser(parser: parser.isolate(count), printer: measured { written, _ in
            written == count ? .success(()) : .failure(ParseError(expected: ["\(count) elements"]))
        })
    }

    /// `self`, preceded by its length in elements: the length is parsed first and `self` must consume
    /// exactly that many; printing measures `self`'s printed form and prints its length first.
    ///
    /// ```swift
    /// typealias Bytes<A: Sendable> = Codec<ArraySlice<UInt8>, ParseError<Int>, A>
    /// // A one-byte length, then that many bytes.
    /// let blob = Bytes<ArraySlice<UInt8>>.rest.lengthPrefixed(by: Bytes<UInt8>.token)
    /// blob.print([0xCA, 0xFE])   // .success([0x02, 0xCA, 0xFE])
    /// ```
    /// - Parameter length: The codec of the length.
    @inlinable
    func lengthPrefixed<L: BinaryInteger & Sendable>(by length: Codec<Input, E, L>) -> Biparser {
        let parse = length.parser.flatMap { count in
            Int(exactly: count).map(parser.isolate) ?? Parser.throwError(ParseError(expected: ["a non-negative length"]))
        }
        return Biparser(parser: parse, printer: measured { written, output in
            L(exactly: written).map { length.printer.printInto($0, &output).map(ignore) }
                ?? .failure(ParseError(expected: ["a length that fits \(L.self)"]))
        })
    }

    /// A printer that prints `self` into a new output first, then runs `prefix` with its length (to
    /// refuse it, or to write something in front), then appends what `self` printed.
    @inlinable
    func measured(
        _ prefix: @escaping @Sendable (Int, inout Input) -> Result<Void, E>
    ) -> Printer<Input, E, U, V> {
        Printer { value, output in
            var body = Input()
            let result = printer.printInto(value, &body)
            guard case .success = result else { return result }
            if case let .failure(error) = prefix(body.count, &output) { return .failure(error) }
            output.append(contentsOf: body)
            return result
        }
    }
}

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index>, U == V {
    /// Values preceded by how many there are: the count is parsed first, then that many values;
    /// printing prints the number of values first.
    /// - Parameter count: The codec of the count.
    @inlinable
    func countPrefixed<L: BinaryInteger & Sendable>(by count: Codec<Input, E, L>) -> Codec<Input, E, [V]> {
        let parse = count.parser.flatMap { number in
            Int(exactly: number).map(parser.count) ?? Parser.throwError(ParseError(expected: ["a non-negative count"]))
        }
        let elements = printer.many()
        let print = Printer<Input, E, [V], [V]> { values, output in
            guard let number = L(exactly: values.count) else {
                return .failure(ParseError(expected: ["a count that fits \(L.self)"]))
            }
            if case let .failure(error) = count.printer.printInto(number, &output) { return .failure(error) }
            return elements.printInto(values, &output)
        }
        return Codec(parser: parse, printer: print)
    }
}
