/// 保留 Codable 可选字段的语义，缺键或 null 为 nil，其他值严格解码。
@propertyWrapper
public struct LYOptional<Value> {
    /// 字段的可选值。
    public var wrappedValue: Value?

    /// 使用给定值构造字段，默认值为 nil。
    public init(wrappedValue: Value? = nil) {
        self.wrappedValue = wrappedValue
    }
}

extension LYOptional: Decodable where Value: Decodable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        wrappedValue = try container.decodeNil() ? nil : container.decode(Value.self)
    }
}

extension LYOptional: Encodable where Value: Encodable {
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        if let wrappedValue {
            try container.encode(wrappedValue)
        } else {
            try container.encodeNil()
        }
    }
}

extension LYOptional: Equatable where Value: Equatable {}
extension LYOptional: Hashable where Value: Hashable {}
extension LYOptional: Sendable where Value: Sendable {}

public extension KeyedDecodingContainer {
    /// 缺键和 null 得到 nil，其余值使用解码器原有的严格策略。
    func decode<Value: Decodable>(_ type: LYOptional<Value>.Type, forKey key: Key) throws -> LYOptional<Value> {
        try LYOptional(wrappedValue: decodeIfPresent(Value.self, forKey: key))
    }
}

public extension KeyedEncodingContainer {
    /// 按 Codable 可选字段的规则省略 nil 键。
    mutating func encode(_ value: LYOptional<some Encodable>, forKey key: Key) throws {
        try encodeIfPresent(value.wrappedValue, forKey: key)
    }
}
