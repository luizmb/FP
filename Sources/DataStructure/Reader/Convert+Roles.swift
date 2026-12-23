// SPDX-License-Identifier: Apache-2.0
import CoreFP
import Foundation

// Role aliases of ``Convert`` over the building-block types: bytes and `Data`. They name a use,
// add no API and duplicate no instance.

/// Decodes a value from bytes.
public typealias ByteDecoder<A, E: Error> = Convert<ArraySlice<UInt8>, A, E>

/// Encodes a value into bytes. `[UInt8]` is a `Monoid`, so encoders combine with `<>`: both
/// encode the same input and their bytes are concatenated.
public typealias ByteEncoder<A, E: Error> = Convert<A, [UInt8], E>

// MARK: - Data and Codable

/// Decodes a `Decodable` value from `Data`, failing with the standard library's `DecodingError`.
public typealias DataDecoder<Output: Decodable> = Convert<Data, Output, DecodingError>

/// Encodes an `Encodable` value into `Data`, failing with the standard library's `EncodingError`.
public typealias DataEncoder<Input: Encodable> = Convert<Input, Data, EncodingError>

/// Makes a ``DataDecoder`` for any `Decodable` type. `JSONDecoder` conforms; other formats (property
/// lists, …) conform in the libraries that use them.
///
/// The type's metatype must be `Sendable` (`SendableMetatype`), because the decoder captures it; its
/// values needn't be. Only a type whose `Decodable` conformance is isolated to an actor is left out.
public protocol DataDecoderFactory {
    /// A decoder for `type`.
    /// - Parameter type: The type to decode.
    /// - Returns: The decoder.
    func dataDecoder<Output: Decodable & SendableMetatype>(for type: Output.Type) -> DataDecoder<Output>
}

/// An environment that carries a ``DataDecoderFactory``.
public protocol HasDataDecoderFactory {
    /// The factory to decode with.
    var dataDecoderFactory: DataDecoderFactory { get }
}

/// Makes a ``DataEncoder`` for any `Encodable` type. `JSONEncoder` conforms; other formats (property
/// lists, …) conform in the libraries that use them.
///
/// The type's metatype must be `Sendable` (`SendableMetatype`), because the encoder captures it; its
/// values needn't be. Only a type whose `Encodable` conformance is isolated to an actor is left out.
public protocol DataEncoderFactory {
    /// An encoder for `type`.
    /// - Parameter type: The type to encode.
    /// - Returns: The encoder.
    func dataEncoder<Input: Encodable & SendableMetatype>(for type: Input.Type) -> DataEncoder<Input>
}

/// An environment that carries a ``DataEncoderFactory``.
public protocol HasDataEncoderFactory {
    /// The factory to encode with.
    var dataEncoderFactory: DataEncoderFactory { get }
}
