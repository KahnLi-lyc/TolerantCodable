import Foundation

/// 兼容秒/毫秒时间戳及常用 UTC/ISO8601 日期格式，非法值回退 Unix epoch。
@propertyWrapper
public struct LYFlexibleDate: Codable, Equatable, Hashable, Sendable {
    /// 解码后的绝对时间。
    public var wrappedValue: Date

    /// 默认值为 1970-01-01 00:00:00 UTC。
    public init(wrappedValue: Date = Date(timeIntervalSince1970: 0)) {
        self.wrappedValue = wrappedValue
    }

    /// 数字绝对值达到 1e12 时按毫秒解释；无时区文本使用 UTC。
    /// 只有非标准输入（数字、纯日期、空格分隔或无时区）才记录 conversion，标准 ISO8601 静默。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let parsed: (date: Date, canonical: Bool)?
        if let number = try? container.decode(Double.self) {
            parsed = Self.timestamp(number).map { ($0, false) }
        } else if let text = try? container.decode(String.self) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let number = Double(trimmed) {
                parsed = Self.timestamp(number).map { ($0, false) }
            } else {
                parsed = LYISO8601Date.parseComponents(trimmed)
            }
        } else {
            parsed = nil
        }
        wrappedValue = parsed?.date ?? Date(timeIntervalSince1970: 0)
        if let parsed {
            if !parsed.canonical { decoder.lyRecord(.conversion, target: Date.self, reason: "compatible_date") }
        } else {
            decoder.lyRecord(.fallback, target: Date.self, reason: "invalid_date")
        }
    }

    /// 统一输出 ISO8601 UTC 文本，与 decoder 的全局 Date 策略无关。
    public func encode(to encoder: any Encoder) throws {
        guard wrappedValue.timeIntervalSince1970.isFinite else {
            throw EncodingError.invalidValue(
                wrappedValue,
                .init(codingPath: encoder.codingPath, debugDescription: "Date must be finite")
            )
        }
        var container = encoder.singleValueContainer()
        let seconds = wrappedValue.timeIntervalSince1970
        let hasFraction = seconds.rounded(.towardZero) != seconds
        try container.encode(Self.formatter(fractional: hasFraction).string(from: wrappedValue))
    }

    private static func timestamp(_ value: Double) -> Date? {
        guard value.isFinite else { return nil }
        let seconds = abs(value) >= 1e12 ? value / 1000 : value
        let date = Date(timeIntervalSince1970: seconds)
        return date.timeIntervalSinceReferenceDate.isFinite ? date : nil
    }

    /// 独立 formatter 避免跨线程共享可变 Foundation 格式器；仅编码使用。
    private static func formatter(fractional: Bool = false) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = fractional ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return formatter
    }
}

public extension KeyedDecodingContainer {
    /// 合成 Decodable 缺少日期字段时回退 Unix epoch。
    func decode(_ type: LYFlexibleDate.Type, forKey key: Key) throws -> LYFlexibleDate {
        guard contains(key) else {
            if let decoder = try? superDecoder(forKey: key) {
                decoder.lyRecord(.fallback, target: Date.self, reason: "missing_key")
            }
            return LYFlexibleDate()
        }
        return try LYFlexibleDate(from: superDecoder(forKey: key))
    }
}
