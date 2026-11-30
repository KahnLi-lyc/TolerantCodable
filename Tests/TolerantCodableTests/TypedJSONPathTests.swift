import Foundation
import XCTest
@testable import TolerantCodable

final class TypedJSONPathTests: XCTestCase {
    private let coder = LYJSONCoder()
    private let json = #"{"data":{"avatar.url":[{"":"photo","0":"key"}]},"0":[7],"empty":null}"#

    func testLiteralKeysIndicesAndRootThroughPublicEntryPoints() throws {
        let path = LYJSONPath([.key("data"), .key("avatar.url"), .index(0), .key("")])
        let source = Data(json.utf8)
        XCTAssertEqual(try coder.decode(String.self, from: source, atPath: path), "photo")
        XCTAssertEqual(try String.decode(fromJSON: source, atPath: path), "photo")
        XCTAssertEqual(try String.decode(fromJSON: json, atPath: path), "photo")
        XCTAssertEqual(try Int.decode(fromJSON: source, atPath: LYJSONPath([.key("0"), .index(0)])), 7)
        XCTAssertEqual(try Int.decode(fromJSON: "[7]", atPath: LYJSONPath([.index(0)])), 7)

        let tree = try LYJSONValue.decode(fromJSON: source)
        XCTAssertEqual(try coder.decode(LYJSONValue.self, from: source, atPath: LYJSONPath([])), tree)
        XCTAssertEqual(tree[path: LYJSONPath([])], tree)
        XCTAssertEqual(tree[path: path], .string("photo"))
        XCTAssertEqual(tree[path: LYJSONPath([.key("empty")])], .null)
        XCTAssertEqual(try tree.decode(String.self, atPath: path), "photo")
    }

    func testInvalidPathsProduceStructuralErrorsOrMissingTreeValues() throws {
        let source = Data(json.utf8)
        let tree = try LYJSONValue.decode(fromJSON: source)
        for path in [LYJSONPath([.index(0)]), LYJSONPath([.key("0"), .key("0")])] {
            XCTAssertNil(tree[path: path])
            XCTAssertThrowsError(try coder.decode(Int.self, from: source, atPath: path)) { error in
                guard case DecodingError.typeMismatch = error else { return XCTFail("\(error)") }
            }
        }
        for index in [-1, 1, Int.max] {
            let path = LYJSONPath([.key("0"), .index(index)])
            XCTAssertNil(tree[path: path])
            XCTAssertThrowsError(try coder.decode(Int.self, from: source, atPath: path)) { error in
                guard case let DecodingError.valueNotFound(_, context) = error else { return XCTFail("\(error)") }
                XCTAssertEqual(context.codingPath.map(\.stringValue), ["0", "Index \(index)"])
                XCTAssertEqual(context.codingPath.last?.intValue, index)
            }
        }
        let missing = LYJSONPath([.key("data"), .key("missing"), .key("id")])
        XCTAssertNil(tree[path: missing])
        XCTAssertThrowsError(try coder.decode(String.self, from: source, atPath: missing)) { error in
            guard case let DecodingError.keyNotFound(key, context) = error else { return XCTFail("\(error)") }
            XCTAssertEqual(key.stringValue, "missing")
            XCTAssertEqual(context.codingPath.map(\.stringValue), ["data"])
        }
    }

    func testDecoderStrategiesApplyAtKeyAndIndexTerminals() throws {
        var configuration = LYCodingConfiguration.snakeCase
        configuration.makeDecoder = {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            decoder.dateDecodingStrategy = LYISO8601Date.decodingStrategy
            decoder.dataDecodingStrategy = .base64
            return decoder
        }
        let coder = LYJSONCoder(configuration: configuration)
        let source = Data(#"{"payload_data":{"created_at":"2024-02-29T00:00:00Z","blobs":["AQID"]}}"#.utf8)
        let datePath = LYJSONPath([.key("payloadData"), .key("createdAt")])
        let blobPath = LYJSONPath([.key("payloadData"), .key("blobs"), .index(0)])
        XCTAssertEqual(try coder.decode(Date.self, from: source, atPath: datePath).timeIntervalSince1970, 1_709_164_800)
        XCTAssertEqual(try coder.decode(Data.self, from: source, atPath: blobPath), Data([1, 2, 3]))

        let tree = try coder.decode(LYJSONValue.self, from: source)
        XCTAssertNil(tree[path: datePath])
        XCTAssertEqual(tree[path: LYJSONPath([.key("payload_data"), .key("created_at")])], .string("2024-02-29T00:00:00Z"))
    }

    func testDiagnosticsAndContractChecksRetainLiteralKeyAndArrayIndex() throws {
        struct Item: Decodable { @LYDefaultInt var count: Int }

        let source = Data(#"{"rows.v1":[{"count":"bad"},{"count":9}]}"#.utf8)
        let lossy = LYJSONPath([.key("rows.v1"), .index(0)])
        let valid = LYJSONPath([.key("rows.v1"), .index(1)])
        let result = try coder.decodeWithDiagnostics(Item.self, from: source, atPath: lossy)
        XCTAssertEqual(result.value.count, 0)
        XCTAssertEqual(result.diagnostics.map(\.codingPath), [["rows.v1", "Index 0", "count"]])
        XCTAssertEqual(result.diagnostics.first?.arrayIndex, 0)
        XCTAssertEqual(try coder.decodeExpectingNoDiagnostics(Item.self, from: source, atPath: valid).count, 9)
        XCTAssertThrowsError(try coder.decodeExpectingNoDiagnostics(Item.self, from: source, atPath: lossy)) { error in
            XCTAssertEqual((error as? LYUnexpectedDiagnosticsError)?.diagnostics, result.diagnostics)
        }
    }
}
