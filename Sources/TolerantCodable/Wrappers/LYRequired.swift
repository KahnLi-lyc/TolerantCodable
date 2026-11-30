/// 保留 Codable 必填字段的严格解码语义。
@propertyWrapper
public struct LYRequired<Value> {
    /// 字段的原始类型和取值。
    public var wrappedValue: Value

    /// 使用给定值构造字段。
    public init(wrappedValue: Value) {
        self.wrappedValue = wrappedValue
    }
}

extension LYRequired: Decodable where Value: Decodable {
    public init(from decoder: any Decoder) throws {
        wrappedValue = try decoder.singleValueContainer().decode(Value.self)
    }
}

extension LYRequired: Encodable where Value: Encodable {
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

extension LYRequired: Equatable where Value: Equatable {}
extension LYRequired: Hashable where Value: Hashable {}
extension LYRequired: Sendable where Value: Sendable {}

public extension KeyedDecodingContainer {
    /// 直接解码字段值，保留键路径和解码器配置的类型策略。
    func decode<Value: Decodable>(_ type: LYRequired<Value>.Type, forKey key: Key) throws -> LYRequired<Value> {
        try LYRequired(wrappedValue: decode(Value.self, forKey: key))
    }
}

public extension KeyedEncodingContainer {
    /// 按原值类型编码，保留编码器配置的类型策略。
    mutating func encode(_ value: LYRequired<some Encodable>, forKey key: Key) throws {
        try encode(value.wrappedValue, forKey: key)
    }
}
