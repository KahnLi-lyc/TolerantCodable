import Foundation

/// 带显式时区的 ISO 8601 日期时间编解码。
public enum LYISO8601Date {
    /// 接受以 T 分隔的日期时间、可选小数秒以及 Z、±HH:mm 或 ±HHmm 时区。
    /// 无效文本抛出 DecodingError.dataCorrupted。
    public static func parse(_ text: String) throws -> Date {
        try parse(text, codingPath: [])
    }

    /// 输出 UTC 日期时间和固定三位毫秒。半毫秒向远离 Unix epoch 的方向舍入。
    public static func format(_ date: Date) throws -> String {
        try format(date, codingPath: [])
    }

    /// 将 Date 字段编码为 UTC ISO 8601 文本。非法日期的错误携带字段路径。
    public static var encodingStrategy: JSONEncoder.DateEncodingStrategy {
        .custom { date, encoder in
            let text = try format(date, codingPath: encoder.codingPath)
            var container = encoder.singleValueContainer()
            try container.encode(text)
        }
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

    private static let utcSecondRange: Range<TimeInterval>? = {
        guard let start = utcCalendar.date(from: DateComponents(year: 1, month: 1, day: 1)),
              let end = utcCalendar.date(from: DateComponents(year: 10000, month: 1, day: 1))
        else { return nil }
        return start.timeIntervalSinceReferenceDate ..< end.timeIntervalSinceReferenceDate
    }()

    private static func format(_ date: Date, codingPath: [any CodingKey]) throws -> String {
        let seconds = date.timeIntervalSinceReferenceDate
        guard seconds.isFinite else { throw invalidDate(date, codingPath: codingPath) }

        // 先分离小数秒，避免平移到 Unix epoch 或乘整个时间戳时丢失 Date 的精度。
        let wholeSecond = seconds.rounded(.towardZero)
        let milliseconds = (seconds - wholeSecond) * 1000
        let lower = milliseconds.rounded(.down)
        let roundedMilliseconds: Int
        if milliseconds == lower + 0.5 {
            let beforeUnixEpoch = seconds < -Date.timeIntervalBetween1970AndReferenceDate
            roundedMilliseconds = Int(beforeUnixEpoch ? lower : lower + 1)
        } else {
            roundedMilliseconds = Int(milliseconds.rounded())
        }
        let remainder = (roundedMilliseconds + 1000) % 1000
        let utcSecond = wholeSecond + Double((roundedMilliseconds - remainder) / 1000)
        guard let utcSecondRange, utcSecondRange.contains(utcSecond) else { throw invalidDate(date, codingPath: codingPath) }

        let parts = utcCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second],
                                               from: Date(timeIntervalSinceReferenceDate: utcSecond))
        guard let year = parts.year, let month = parts.month, let day = parts.day,
              let hour = parts.hour, let minute = parts.minute, let second = parts.second
        else { throw invalidDate(date, codingPath: codingPath) }
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ", year, month, day, hour, minute, second, remainder)
    }

    private static func invalidDate(_ date: Date, codingPath: [any CodingKey]) -> EncodingError {
        .invalidValue(date, .init(codingPath: codingPath, debugDescription: "Date must be finite and within ISO 8601 years 0001 through 9999"))
    }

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
