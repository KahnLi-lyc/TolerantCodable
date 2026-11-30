import Foundation

/// 带显式时区的 ISO 8601 日期时间解析。
public enum LYISO8601Date {
    /// 接受以 T 分隔的日期时间、可选小数秒以及 Z、±HH:mm 或 ±HHmm 时区。
    /// 无效文本抛出 DecodingError.dataCorrupted。
    public static func parse(_ text: String) throws -> Date {
        try parse(text, codingPath: [])
    }

    /// 为 Date 字段启用同一格式。必填、可选及类型检查沿用 Foundation 的容器语义。
    public static var decodingStrategy: JSONDecoder.DateDecodingStrategy {
        .custom { decoder in
            let container = try decoder.singleValueContainer()
            return try parse(container.decode(String.self), codingPath: decoder.codingPath)
        }
    }

    private static func parse(_ text: String, codingPath: [any CodingKey]) throws -> Date {
        guard let parsed = parseComponents(text), parsed.canonical else {
            throw DecodingError.dataCorrupted(.init(codingPath: codingPath, debugDescription: "Invalid ISO 8601 date"))
        }
        return parsed.date
    }

    /// 分组：年、月、日、分隔符、时、分、秒、小数秒、时区、符号、时区小时、时区分钟。
    /// 正则只编译一次；NSRegularExpression 不可变且可跨线程匹配。
    private static let pattern = try? NSRegularExpression(
        pattern: #"^([0-9]{4})-([0-9]{2})-([0-9]{2})(?:([T ])([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]+))?(Z|([+-])([0-9]{2}):?([0-9]{2}))?)?$"#
    )

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    /// 直接用正则分量计算时间：校验 Gregorian 日历分量，阻止 2 月 30 日被规范化为 3 月，不依赖 DateFormatter。
    static func parseComponents(_ text: String) -> (date: Date, canonical: Bool)? {
        guard let pattern,
              let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.range == NSRange(text.startIndex..., in: text)
        else { return nil }
        func group(_ index: Int) -> Substring? {
            Range(match.range(at: index), in: text).map { text[$0] }
        }
        func number(_ index: Int) -> Int? {
            group(index).flatMap { Int($0) }
        }
        guard let year = number(1), year >= 1, let month = number(2), let day = number(3) else { return nil }
        let hour = number(5) ?? 0, minute = number(6) ?? 0, second = number(7) ?? 0
        let offsetHour = number(11) ?? 0, offsetMinute = number(12) ?? 0
        guard (0 ... 23).contains(hour), (0 ... 59).contains(minute), (0 ... 59).contains(second),
              (0 ... 23).contains(offsetHour), (0 ... 59).contains(offsetMinute)
        else { return nil }
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard let base = utcCalendar.date(from: parts),
              utcCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: base) == parts
        else { return nil }
        // 小数秒保留到纳秒；更多位数只截断，不四舍五入。
        let fraction = group(8).map { Double("0." + $0.prefix(9)) ?? 0 } ?? 0
        let sign: Double = group(10) == "-" ? -1 : 1
        let offset = sign * Double(offsetHour * 3600 + offsetMinute * 60)
        let canonical = group(4) == "T" && group(9) != nil
        return (base.addingTimeInterval(fraction - offset), canonical)
    }
}
