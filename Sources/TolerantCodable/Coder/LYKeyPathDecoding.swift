import Foundation

extension CodingUserInfoKey {
    /// LYJSONCoder 按路径解码时传入的路径段序列。
    static var lyDecodingPath: CodingUserInfoKey {
        guard let key = CodingUserInfoKey(rawValue: "TolerantCodable.decodingPath") else {
            preconditionFailure("Invalid decoding path userInfo key")
        }
        return key
    }
}

enum LYDecodingPathComponent {
    case key(String)
    case index(Int)
    case legacySegment(String)

    init(_ component: LYJSONPath.Component) {
        switch component {
        case let .key(key): self = .key(key)
        case let .index(index): self = .index(index)
        }
    }
}

/// 沿 userInfo 中的路径逐级进入嵌套节点，通过容器解码目标值并保留 codingPath。
struct LYPathDecodable<T: Decodable>: Decodable {
    let value: T

    init(from decoder: any Decoder) throws {
        guard let path = decoder.userInfo[.lyDecodingPath] as? [LYDecodingPathComponent], !path.isEmpty else {
            value = try decoder.singleValueContainer().decode(T.self)
            return
        }
        value = try Self.descend(decoder, path[...])
    }

    private static func descend(_ decoder: any Decoder, _ path: ArraySlice<LYDecodingPathComponent>) throws -> T {
        guard let segment = path.first else { return try decoder.singleValueContainer().decode(T.self) }
        let rest = path.dropFirst()
        switch segment {
        case let .key(key):
            return try descendObject(decoder, key: key, rest: rest)
        case let .index(index):
            return try descendArray(decoder.unkeyedContainer(), index: index, rest: rest)
        case let .legacySegment(text):
            if let index = lyPathIndex(text), let array = try? decoder.unkeyedContainer() {
                return try descendArray(array, index: index, rest: rest)
            }
            return try descendObject(decoder, key: text, rest: rest)
        }
    }

    private static func descendArray(
        _ container: any UnkeyedDecodingContainer,
        index: Int,
        rest: ArraySlice<LYDecodingPathComponent>
    ) throws -> T {
        var array = container
        while array.currentIndex < index, !array.isAtEnd {
            _ = try array.superDecoder()
        }
        guard index >= 0, !array.isAtEnd else {
            throw DecodingError.valueNotFound(T.self, .init(
                codingPath: array.codingPath + [LYAnyKey(index: index)],
                debugDescription: "Key path index out of range"
            ))
        }
        // 通过容器解码目标，保留 JSONDecoder 对 Date/Data 的策略拦截。
        return try rest.isEmpty ? array.decode(T.self) : descend(array.superDecoder(), rest)
    }

    private static func descendObject(
        _ decoder: any Decoder,
        key name: String,
        rest: ArraySlice<LYDecodingPathComponent>
    ) throws -> T {
        let container = try decoder.container(keyedBy: LYAnyKey.self)
        let key = LYAnyKey(name)
        if rest.isEmpty { return try container.decode(T.self, forKey: key) }
        guard container.contains(key) else {
            throw DecodingError.keyNotFound(key, .init(codingPath: container.codingPath, debugDescription: "Key path segment not found"))
        }
        return try descend(container.superDecoder(forKey: key), rest)
    }
}
