// SPDX-License-Identifier: Apache-2.0
import CoreFP

// MARK: - Isolation and prefixes

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index> {
    /// `self` over exactly the next `count` elements, all of them consumed; prints `self` only if its
    /// printed form is exactly `count` elements long.
    /// - Parameter count: The number of elements.
    @inlinable
    func isolate(_ count: Int) -> Biparser {
        Biparser(parser: parser.isolate(count), printer: measured { written, value, body in
            written == count
                ? Printer<Input, E, U, V>.write(value) { $0.append(contentsOf: body) }
                : Printer<Input, E, U, V>.failing(ParseError(expected: ["\(count) elements"]))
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
        return Biparser(parser: parse, printer: measured { written, value, body in
            guard let count = L(exactly: written) else {
                return Printer<Input, E, U, V>.failing(ParseError(expected: ["a length that fits \(L.self)"]))
            }
            return length.printer(count).seqRight(Printer<Input, E, U, V>.write(value) { $0.append(contentsOf: body) })
        })
    }

    /// A printer that prints `self` into a fresh output first, then decides what to write from its
    /// length, its produced value and the printed elements.
    @inlinable
    func measured(
        _ decide: @escaping @Sendable (Int, V, Input) -> Printer<Input, E, U, V>.Stack<V>
    ) -> Printer<Input, E, U, V> {
        Printer { value in
            let (result, body) = printer.run(value, appendingTo: Input())
            return switch result {
            case let .success(produced):
                decide(body.count, produced, body)

            case let .failure(error):
                Printer<Input, E, U, V>.failing(error)
            }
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
        let print = Printer<Input, E, [V], [V]> { values in
            guard let number = L(exactly: values.count) else {
                return Printer<Input, E, [V], [V]>.failing(ParseError(expected: ["a count that fits \(L.self)"]))
            }
            return count.printer(number).seqRight(printer.many()(values))
        }
        return Codec(parser: parse, printer: print)
    }
}
