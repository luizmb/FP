// SPDX-License-Identifier: Apache-2.0
import CoreFP

// Role aliases over the building-block inputs: bytes and text. They name a use, add no API and
// duplicate no instance. Formats (JSON, property lists, protocols) live in the libraries that
// define them.

/// A parser over bytes.
public typealias ByteParser<A: Sendable, E: Error> = Parser<ArraySlice<UInt8>, E, A>

/// A format over bytes: one description that parses and prints.
public typealias ByteCodec<A: Sendable, E: Error> = Codec<ArraySlice<UInt8>, E, A>

/// A parser over text.
public typealias StringParser<A: Sendable, E: Error> = Parser<Substring, E, A>

/// A format over text: one description that parses and prints.
public typealias StringCodec<A: Sendable, E: Error> = Codec<Substring, E, A>
