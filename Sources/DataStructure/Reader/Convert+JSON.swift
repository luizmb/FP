// SPDX-License-Identifier: Apache-2.0
import CoreFP
import Foundation

extension JSONDecoder: DataDecoderFactory {
    /// A JSON decoder for `type`, with this decoder's strategies.
    /// - Parameter type: The type to decode.
    /// - Returns: The decoder. An error that isn't a `DecodingError` (thrown by a custom
    ///   `init(from:)`) becomes a `dataCorrupted` with that error underneath.
    public func dataDecoder<Output: Decodable & SendableMetatype>(for type: Output.Type = Output.self) -> DataDecoder<Output> {
        Convert { data in
            Result { try self.decode(type, from: data) }.mapError { error in
                error as? DecodingError ?? .dataCorrupted(.init(
                    codingPath: [],
                    debugDescription: "Unknown decoding error: \(error)",
                    underlyingError: error
                ))
            }
        }
    }
}

extension JSONEncoder: DataEncoderFactory {
    /// A JSON encoder for `type`, with this encoder's strategies.
    /// - Parameter type: The type to encode.
    /// - Returns: The encoder. An error that isn't an `EncodingError` (thrown by a custom
    ///   `encode(to:)`) becomes an `invalidValue` with that error underneath.
    public func dataEncoder<Input: Encodable & SendableMetatype>(for _: Input.Type = Input.self) -> DataEncoder<Input> {
        Convert { value in
            Result { try self.encode(value) }.mapError { error in
                error as? EncodingError ?? .invalidValue(value, .init(
                    codingPath: [],
                    debugDescription: "Unknown encoding error: \(error)",
                    underlyingError: error
                ))
            }
        }
    }
}
