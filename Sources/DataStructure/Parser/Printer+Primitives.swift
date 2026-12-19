// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// Printer primitives over an appendable output. They fail with a ``ParseError`` without a position:
/// a printer fails on a value, not at a place in the output.
public extension Printer where Output: RangeReplaceableCollection, Output.Index: Sendable, E == ParseError<Output.Index> {
    /// Always fails, printing nothing.
    @inlinable
    static var empty: Printer {
        throwError(ParseError(expected: []))
    }

    /// Names what this printer expects: its failures expect `label`.
    @inlinable
    func expecting(_ label: String) -> Printer {
        mapError(const(ParseError(label: label)))
    }
}

public extension Printer where Output: RangeReplaceableCollection, Output.Index: Sendable, E == ParseError<Output.Index>, U == V {
    /// Prints through a partial isomorphism with its own error type; its failures expect `label`.
    @inlinable
    func map<B: Sendable, IsoError: Error>(_ iso: PartialIso<V, B, IsoError>, expecting label: String) -> Printer<Output, E, B, B> {
        map(PartialIso(
            apply: { iso.apply($0).mapError(const(ParseError(label: label))) },
            unapply: { iso.unapply($0).mapError(const(ParseError(label: label))) }
        ))
    }

    /// Prints exactly `count` values; refuses another number of them.
    @inlinable
    func count(_ count: Int) -> Printer<Output, E, [V], [V]> {
        many().comap { values in
            values.count == count ? .success(values) : .failure(ParseError(expected: ["\(count) elements"]))
        }
    }
}

public extension Printer where Output: RangeReplaceableCollection, Output.Index: Sendable, E == ParseError<Output.Index>,
U == Void, V == Void {
    /// Prints nothing (the printing side of "end of input").
    @inlinable
    static var end: Printer {
        pure(())
    }
}

public extension Printer where Output: RangeReplaceableCollection, Output.Index: Sendable, E == ParseError<Output.Index>,
Output.Element: Equatable, U == Void, V == Void {
    /// Prints `literal`.
    @inlinable
    static func literal(_ literal: Output) -> Printer {
        Printer(const(write(()) { $0.append(contentsOf: literal) }))
    }
}

public extension Printer where Output: RangeReplaceableCollection, Output.Index: Sendable, E == ParseError<Output.Index>,
Output.Element: Sendable, U == Output.Element, V == Output.Element {
    /// Prints any one element.
    @inlinable
    static var token: Printer {
        satisfy("any element", const(true))
    }

    /// Prints one element; refuses one that doesn't satisfy `predicate`.
    @inlinable
    static func satisfy(_ label: String, _ predicate: @escaping @Sendable (Output.Element) -> Bool) -> Printer {
        Printer { element in
            predicate(element)
                ? write(element) { $0.append(element) }
                : failing(ParseError(label: label))
        }
    }
}

public extension Printer where Output: RangeReplaceableCollection, Output.Index: Sendable, E == ParseError<Output.Index>,
U == Output, V == Output {
    /// Prints the value; refuses one with an element that doesn't satisfy `predicate`.
    @inlinable
    static func prefix(while predicate: @escaping @Sendable (Output.Element) -> Bool) -> Printer {
        Printer { value in
            value.allSatisfy(predicate)
                ? write(value) { $0.append(contentsOf: value) }
                : failing(ParseError(expected: []))
        }
    }

    /// Prints the value; refuses one that isn't exactly `count` elements long.
    @inlinable
    static func prefix(_ count: Int) -> Printer {
        Printer { value in
            value.count == count
                ? write(value) { $0.append(contentsOf: value) }
                : failing(ParseError(expected: ["\(count) elements"]))
        }
    }

    /// Prints the value as is.
    @inlinable
    static var rest: Printer {
        Printer { value in write(value) { $0.append(contentsOf: value) } }
    }
}
