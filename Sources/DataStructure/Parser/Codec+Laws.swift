// SPDX-License-Identifier: Apache-2.0
import CoreFP

/// A broken round-trip law of a ``Codec``, with the value or input that broke it.
///
/// The two laws come from Xia, Orchard and Wang's monadic biparsers ("Composing bidirectional
/// programs monadically", ESOP 2019), restricted to a ``Codec``, where the printer consumes the value
/// the parser produces:
///
/// - **print, then parse:** whatever `value` prints to parses back to `value`, using all of it.
///   Every codec should obey it.
/// - **parse, then print:** whatever an input parses to prints back to the part of the input that
///   was read. Only *canonical* formats obey it: a format that skips any amount of whitespace, or
///   accepts `007` for `7`, reprints those inputs differently, and that's expected.
public enum RoundTripViolation<Input: Sendable, E: Error, A: Sendable>: Sendable {
    /// The value can't be printed.
    case unprintable(A, E)

    /// What the value printed to doesn't parse.
    case unparseable(A, printed: Input, E)

    /// What the value printed to parses without reading all of it; `rest` is what was left.
    case leftover(A, printed: Input, rest: Input)

    /// What the value printed to parses back to a different value.
    case changed(A, printed: Input, parsedBack: A)

    /// The input parsed to a value that can't be printed.
    case unreprintable(input: Input, parsed: A, E)

    /// The input parsed to a value that prints to something other than what was read.
    case reprinted(input: Input, parsed: A, printed: Input)
}

extension RoundTripViolation: Equatable where Input: Equatable, E: Equatable, A: Equatable {}

public extension Biparser where U == V, V: Equatable, Input: Equatable {
    /// Checks print-then-parse for one value.
    /// - Parameter value: The value to print and parse back.
    /// - Returns: How the law breaks for `value`, or `nil` when it holds.
    func printParseViolation(_ value: V) -> RoundTripViolation<Input, E, V>? {
        switch print(value) {
        case let .failure(error):
            .unprintable(value, error)

        case let .success(printed):
            parsedBack(value, printed: printed, parse(printed))
        }
    }

    /// Checks parse-then-print for one input. Inputs that don't parse say nothing about the law.
    /// - Parameter input: The input to parse and print back.
    /// - Returns: How the law breaks for `input`, or `nil` when it holds or `input` doesn't parse.
    func parsePrintViolation(_ input: Input) -> RoundTripViolation<Input, E, V>? {
        let (result, rest) = parse(input)
        return switch result {
        case .failure:
            nil

        case let .success(value):
            reprinted(input, parsed: value, rest: rest, print(value))
        }
    }

    /// Checks print-then-parse for `count` values drawn from `values`.
    /// - Parameters:
    ///   - values: Generates the values to check.
    ///   - count: How many values to check.
    ///   - generator: The random generator, seeded by the caller so a failure replays.
    /// - Returns: The first violation found, or `nil`.
    func printParseViolation<R>(
        forAll values: Gen<R, V>,
        count: Int = 100,
        using generator: R
    ) -> RoundTripViolation<Input, E, V>? {
        values.array(ofCount: count).eval(generator).lazy.compactMap(printParseViolation).first
    }

    /// Checks parse-then-print for `count` inputs drawn from `inputs`.
    /// - Parameters:
    ///   - inputs: Generates the inputs to check.
    ///   - count: How many inputs to check.
    ///   - generator: The random generator, seeded by the caller so a failure replays.
    /// - Returns: The first violation found, or `nil`.
    func parsePrintViolation<R>(
        forAll inputs: Gen<R, Input>,
        count: Int = 100,
        using generator: R
    ) -> RoundTripViolation<Input, E, V>? {
        inputs.array(ofCount: count).eval(generator).lazy.compactMap(parsePrintViolation).first
    }
}

private extension Biparser where U == V, V: Equatable, Input: Equatable {
    func parsedBack(_ value: V, printed: Input, _ parsed: (result: Result<V, E>, rest: Input)) -> RoundTripViolation<Input, E, V>? {
        switch parsed.result {
        case let .failure(error):
            .unparseable(value, printed: printed, error)

        case let .success(back):
            parsed.rest.isEmpty
                ? (back == value ? nil : .changed(value, printed: printed, parsedBack: back))
                : .leftover(value, printed: printed, rest: parsed.rest)
        }
    }

    func reprinted(_ input: Input, parsed value: V, rest: Input, _ printed: Result<Input, E>) -> RoundTripViolation<Input, E, V>? {
        switch printed {
        case let .failure(error):
            .unreprintable(input: input, parsed: value, error)

        case let .success(output):
            output + rest == input ? nil : .reprinted(input: input, parsed: value, printed: output)
        }
    }
}
