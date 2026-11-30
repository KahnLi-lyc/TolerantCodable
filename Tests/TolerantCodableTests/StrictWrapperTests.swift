import Foundation
import XCTest
@testable import TolerantCodable

final class StrictWrapperTests: XCTestCase {
    private struct Record: Codable, Hashable, Sendable {
        @LYRequired var id: String
        @LYOptional var note: Int? = nil
    }

    func testRequiredRejectsMissingNullAndWrongType() throws {
        let coder = LYJSONCoder()
        for text in ["{}", #"{"id":null}"#, #"{"id":123}"#] {
            XCTAssertThrowsError(try coder.decode(Record.self, from: text)) { error in
                XCTAssertTrue(error is DecodingError)
            }
        }
        XCTAssertEqual(try coder.decode(Record.self, from: #"{"id":"001"}"#), Record(id: "001", note: nil))
    }

    func testOptionalPreservesSynthesisRules() throws {
        let coder = LYJSONCoder()
        let value = try coder.decode(Record.self, from: #"{"id":"1","note":null}"#)
        XCTAssertNil(value.note)
        XCTAssertThrowsError(try coder.decode(Record.self, from: #"{"id":"1","note":"2"}"#))
        XCTAssertNil(try LYJSONSerialization.parseObject(coder.encode(value))["note"])
        XCTAssertEqual(try coder.decode(Record.self, from: #"{"id":"1","note":2}"#).note, 2)
    }

    func testDateAndDataStrategiesSurviveBothWrappers() throws {
        struct Payload: Codable, Equatable {
            @LYRequired var startedAt: Date
            @LYOptional var finishedAt: Date? = nil
            @LYRequired var body: Data
            @LYOptional var attachment: Data? = nil
        }
        let coder = LYJSONCoder(configuration: .init(
            makeDecoder: {
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .millisecondsSince1970
                return decoder
            },
            makeEncoder: {
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .millisecondsSince1970
                return encoder
            }
        ))
        let text = #"{"startedAt":1000,"finishedAt":2000,"body":"AQI=","attachment":"Aw=="}"#
        let value = try coder.decode(Payload.self, from: text)
        XCTAssertEqual(value, Payload(
            startedAt: Date(timeIntervalSince1970: 1),
            finishedAt: Date(timeIntervalSince1970: 2),
            body: Data([1, 2]),
            attachment: Data([3])
        ))
        XCTAssertEqual(try coder.decode(Payload.self, from: coder.encode(value)), value)
    }
}
