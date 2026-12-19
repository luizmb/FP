// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// The byte order of a multi-byte integer.
public enum Endianness: Sendable, Equatable {
    /// Most significant byte first (network order).
    case big
    /// Least significant byte first.
    case little
}

// MARK: - Integers

public extension Biparser
where Input.Element == UInt8, Input.Index: Sendable, E == ParseError<Input.Index>, V: FixedWidthInteger, U == V {
    /// A fixed-width integer in `endianness`, `V.bitWidth / 8` bytes.
    ///
    /// ```swift
    /// typealias Bytes<A: Sendable> = Codec<ArraySlice<UInt8>, ParseError<Int>, A>
    /// Bytes<UInt16>.integer(.big).parseAll([0x01, 0x02])   // .success(258)
    /// Bytes<UInt16>.integer(.little).print(258)            // .success([0x02, 0x01])
    /// ```
    /// - Parameter endianness: The byte order.
    /// - Returns: A codec for one `V`.
    static func integer(_ endianness: Endianness) -> Biparser {
        let size = V.bitWidth / 8
        let parser = Parser<Input, E, Input>.prefix(size)
            .map { bytes in
                let ordered: [UInt8] = endianness == .big ? Array(bytes) : bytes.reversed()
                return ordered.reduce(V.zero) { acc, byte in acc << 8 | V(truncatingIfNeeded: byte) }
            }
            .expecting("\(size)-byte integer")
        let printer = Printer<Input, E, V, V> { value in
            let littleFirst = (0 ..< size).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
            let ordered = endianness == .little ? littleFirst : littleFirst.reversed()
            return Printer<Input, E, V, V>.write(value) { $0.append(contentsOf: ordered) }
        }
        return Biparser(parser: parser, printer: printer)
    }
}

// MARK: - Isolation and prefixes

public extension Biparser where Input.Index: Sendable, E == ParseError<Input.Index> {
    /// `self` over exactly the next `count` elements, all of them consumed; prints `self` only if its
    /// printed form is exactly `count` elements long.
    /// - Parameter count: The number of elements.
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
    /// // A 16-bit big-endian length, then that many bytes.
    /// let blob = Bytes<ArraySlice<UInt8>>.rest.lengthPrefixed(by: Bytes<UInt16>.integer(.big))
    /// blob.print([0xCA, 0xFE])   // .success([0x00, 0x02, 0xCA, 0xFE])
    /// ```
    /// - Parameter length: The codec of the length.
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
