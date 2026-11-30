import Foundation
import XCTest
@testable import TolerantCodable

final class ISO8601DateTests: XCTestCase {
    private struct Payload: Codable, Equatable {
        let date: Date
        let optionalDate: Date?
    }

    private struct Envelope: Codable {
        let items: [Payload]
    }

    func testParsesWholeAndFractionalSecondsWithExplicitOffsets() throws {
        let whole = try LYISO8601Date.parse("2024-02-29T00:00:00Z")
        XCTAssertEqual(whole.timeIntervalSince1970, 1_709_164_800)
        XCTAssertEqual(try LYISO8601Date.parse("2024-02-29T05:30:00+05:30"), whole)
        XCTAssertEqual(try LYISO8601Date.parse("2024-02-28T19:00:00-0500"), whole)
        let fraction = try LYISO8601Date.parse("2024-02-29T00:00:00.125123456Z")
        XCTAssertEqual(fraction.timeIntervalSince(whole), 0.125123456, accuracy: 0.000_001)
        XCTAssertEqual(try LYISO8601Date.parse("2024-02-29T00:00:00.1251234569Z"), fraction)
    }

    func testFormatsUTCWithFixedMillisecondsAndCarriesAcrossYearBoundaries() throws {
        let examples = [
            ("2024-02-29T05:30:00+05:30", "2024-02-29T00:00:00.000Z"),
            ("2024-02-29T00:00:00.125Z", "2024-02-29T00:00:00.125Z"),
            ("2024-02-29T00:00:00.1254Z", "2024-02-29T00:00:00.125Z"),
            ("2024-02-29T00:00:00.1256Z", "2024-02-29T00:00:00.126Z"),
            ("2024-12-31T23:59:59.9996Z", "2025-01-01T00:00:00.000Z"),
            ("0001-01-01T00:00:00Z", "0001-01-01T00:00:00.000Z"),
            ("9999-12-31T23:59:59.999Z", "9999-12-31T23:59:59.999Z")
        ]
        for (input, expected) in examples {
            let date = try LYISO8601Date.parse(input)
            XCTAssertEqual(try LYISO8601Date.format(date), expected)
        }
    }

    func testHalfMillisecondTiesRoundAwayFromUnixEpoch() throws {
        let positive = Date(timeIntervalSince1970: 0.0625)
        let negative = Date(timeIntervalSince1970: -0.0625)
        XCTAssertEqual(try LYISO8601Date.format(positive), "1970-01-01T00:00:00.063Z")
        XCTAssertEqual(try LYISO8601Date.format(negative), "1969-12-31T23:59:59.937Z")
        let beforeEpoch = try LYISO8601Date.parse("1969-12-31T23:59:59.9998Z")
        XCTAssertEqual(try LYISO8601Date.format(beforeEpoch), "1970-01-01T00:00:00.000Z")
    }

    func testFormatsAtThePrecisionOfDateNearTheFoundationReferenceEpoch() throws {
        let belowPositiveTie = Date(timeIntervalSinceReferenceDate: 0.0625.nextDown)
        let negativeTieAfterUnixEpoch = Date(timeIntervalSinceReferenceDate: -0.0625)
        let aboveNegativeTie = Date(timeIntervalSinceReferenceDate: (-0.0625).nextUp)
        XCTAssertEqual(try LYISO8601Date.format(belowPositiveTie), "2001-01-01T00:00:00.062Z")
        XCTAssertEqual(try LYISO8601Date.format(negativeTieAfterUnixEpoch), "2000-12-31T23:59:59.938Z")
        XCTAssertEqual(try LYISO8601Date.format(aboveNegativeTie), "2000-12-31T23:59:59.938Z")
    }

    func testRejectsNonFiniteDatesAndOutOfRangeYears() throws {
        let beforeFirstYear = try LYISO8601Date.parse("0001-01-01T00:00:00Z").addingTimeInterval(-1)
        let roundsIntoYear10000 = try LYISO8601Date.parse("9999-12-31T23:59:59.9999Z")
        let invalid = [Date(timeIntervalSinceReferenceDate: .infinity), .init(timeIntervalSinceReferenceDate: .nan),
                       .init(timeIntervalSinceReferenceDate: .greatestFiniteMagnitude), beforeFirstYear, roundsIntoYear10000]
        for date in invalid {
            XCTAssertThrowsError(try LYISO8601Date.format(date)) { error in
                guard case let EncodingError.invalidValue(_, context) = error else { return XCTFail("\(error)") }
                XCTAssertTrue(context.codingPath.isEmpty)
            }
        }
    }

    func testEncodingAndDecodingStrategiesRoundTripModelsAndLocateInvalidDates() throws {
        let coder = LYJSONCoder(configuration: .init(makeDecoder: {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = LYISO8601Date.decodingStrategy
            return decoder
        }, makeEncoder: {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = LYISO8601Date.encodingStrategy
            return encoder
        }))
        let date = try LYISO8601Date.parse("2024-02-29T00:00:00.125Z")
        let payload = Payload(date: date, optionalDate: nil)
        let data = try coder.encode(payload)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"date":"2024-02-29T00:00:00.125Z"}"#)
        XCTAssertEqual(try coder.decodeExpectingNoDiagnostics(Payload.self, from: data), payload)

        let invalid = Payload(date: Date(timeIntervalSinceReferenceDate: .infinity), optionalDate: nil)
        XCTAssertThrowsError(try coder.encode(Envelope(items: [invalid]))) { error in
            guard case let EncodingError.invalidValue(_, context) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(context.codingPath.map(\.stringValue), ["items", "Index 0", "date"])
        }
    }

    func testRejectsInvalidDatesAndInexactFormats() {
        for text in [
            "2023-02-29T00:00:00Z", "2024-02-30T00:00:00Z", "2024-02-29T24:00:00Z",
            "2024-02-29T00:60:00Z", "2024-02-29T00:00:60Z", "2024-02-29T00:00:00+05:60",
            "2024-02-29T00:00:00+24:00", "2024-02-29T00:00:00.Z", "2024-02-29",
            "2024-02-29T00:00:00", "2024-02-29 00:00:00Z", " 2024-02-29T00:00:00Z",
            "2024-02-29T00:00:00Z ", "2024-02-29T00:00:00Z\n", "1709164800"
        ] {
            XCTAssertThrowsError(try LYISO8601Date.parse(text), text.debugDescription) { error in
                guard case let DecodingError.dataCorrupted(context) = error else { return XCTFail("\(error)") }
                XCTAssertTrue(context.codingPath.isEmpty)
                XCTAssertFalse(context.debugDescription.contains(text))
            }
        }
    }

    func testStrategyPreservesOptionalDatesAndProducesNoCompatibilityDiagnostics() throws {
        let coder = LYJSONCoder(configuration: .init(makeDecoder: {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = LYISO8601Date.decodingStrategy
            return decoder
        }))
        for json in [#"{"date":"2024-02-29T00:00:00Z"}"#, #"{"date":"2024-02-29T00:00:00Z","optionalDate":null}"#] {
            let payload = try coder.decodeExpectingNoDiagnostics(Payload.self, from: Data(json.utf8))
            XCTAssertEqual(payload.date.timeIntervalSince1970, 1_709_164_800)
            XCTAssertNil(payload.optionalDate)
        }
    }

    func testStrategyReportsInvalidTextAtItsFieldAndPreservesStructuralErrors() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = LYISO8601Date.decodingStrategy
        let invalidDate = #"{"items":[{"date":"yesterday"}]}"#
        XCTAssertThrowsError(try decoder.decode(Envelope.self, from: Data(invalidDate.utf8))) { error in
            guard case let DecodingError.dataCorrupted(context) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(context.codingPath.map(\.stringValue), ["items", "Index 0", "date"])
            XCTAssertFalse(context.debugDescription.contains("yesterday"))
        }
        XCTAssertThrowsError(try decoder.decode(Payload.self, from: Data(#"{"date":123}"#.utf8))) { error in
            guard case DecodingError.typeMismatch = error else { return XCTFail("\(error)") }
        }
        XCTAssertThrowsError(try decoder.decode(Payload.self, from: Data(#"{"date":null}"#.utf8))) { error in
            guard case DecodingError.valueNotFound = error else { return XCTFail("\(error)") }
        }
        XCTAssertThrowsError(try decoder.decode(Payload.self, from: Data("{}".utf8))) { error in
            guard case DecodingError.keyNotFound = error else { return XCTFail("\(error)") }
        }
    }
}
