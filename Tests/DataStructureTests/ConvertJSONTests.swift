// SPDX-License-Identifier: Apache-2.0
import CoreFP
import DataStructure
import Foundation
import Testing

// `JSONDecoder` / `JSONEncoder` as the factories of `DataDecoder` / `DataEncoder`.

private struct User: Codable, Equatable {
    let firstName: String
}

/// `Codable`, but its values aren't `Sendable`.
private final class Box: Codable {
    let value: Int
    init(_ value: Int) { self.value = value }
}

private enum Refusal: Error { case refused }

private struct Refusing: Codable {
    init() {}
    init(from _: Decoder) throws { throw Refusal.refused }
    func encode(to _: Encoder) throws { throw Refusal.refused }
}

private struct Environment: HasDataDecoderFactory, HasDataEncoderFactory {
    let dataDecoderFactory: DataDecoderFactory
    let dataEncoderFactory: DataEncoderFactory
}

@Suite("JSON factories") struct ConvertJSONTests {
    @Test func roundTrips() {
        let user = User(firstName: "Ada")
        let roundTrip = JSONEncoder().dataEncoder(for: User.self)
            .mapError { $0 as any Error as NSError }
            .andThen(JSONDecoder().dataDecoder(for: User.self).mapError { $0 as any Error as NSError })
        #expect((try? roundTrip.run(user).get()) == user)
    }

    @Test func usesTheStrategiesOfTheDecoderAndEncoder() {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let environment = Environment(dataDecoderFactory: decoder, dataEncoderFactory: encoder)
        let json = Data(#"{"first_name":"Ada"}"#.utf8)
        #expect((try? environment.dataEncoderFactory.dataEncoder(for: User.self).run(User(firstName: "Ada")).get()) == json)
        #expect((try? environment.dataDecoderFactory.dataDecoder(for: User.self).run(json).get()) == User(firstName: "Ada"))
    }

    @Test func acceptsTypesWhoseValuesAreNotSendable() {
        #expect((try? JSONDecoder().dataDecoder(for: Box.self).run(Data(#"{"value":3}"#.utf8)).get())?.value == 3)
        #expect((try? JSONEncoder().dataEncoder(for: Box.self).run(Box(3)).get()) == Data(#"{"value":3}"#.utf8))
    }

    @Test func malformedDataIsADecodingError() {
        let result = JSONDecoder().dataDecoder(for: User.self).run(Data("nope".utf8))
        guard case .failure(.dataCorrupted) = result else {
            Issue.record("expected dataCorrupted, got \(result)")
            return
        }
    }

    @Test func otherErrorsBecomeTheTypedError() {
        // An array, so decoding reaches the element's own `init(from:)`.
        let decoded = JSONDecoder().dataDecoder(for: [Refusing].self).run(Data("[{}]".utf8))
        guard case let .failure(.dataCorrupted(decodingContext)) = decoded else {
            Issue.record("expected dataCorrupted, got \(decoded)")
            return
        }
        #expect(decodingContext.underlyingError is Refusal)

        let encoded = JSONEncoder().dataEncoder(for: Refusing.self).run(Refusing())
        guard case let .failure(.invalidValue(_, encodingContext)) = encoded else {
            Issue.record("expected invalidValue, got \(encoded)")
            return
        }
        #expect(encodingContext.underlyingError is Refusal)
    }
}
