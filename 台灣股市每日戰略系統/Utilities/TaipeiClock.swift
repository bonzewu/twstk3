import Foundation

/// 台北時區相關的時間工具（全部為純函式）
enum TaipeiClock {
    static let timeZone = TimeZone(identifier: "Asia/Taipei")!

    static var calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }()

    /// 轉為 yyyyMMdd
    static func dateKey(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 由 yyyyMMdd 轉回當日 00:00（台北）
    static func date(fromKey key: String) -> Date? {
        guard key.count == 8,
              let y = Int(key.prefix(4)),
              let m = Int(key.dropFirst(4).prefix(2)),
              let d = Int(key.suffix(2)) else { return nil }
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }

    /// 當日的「分鐘數」（例：9:30 → 570）
    static func minuteOfDay(_ date: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func hm(_ hour: Int, _ minute: Int) -> Int { hour * 60 + minute }

    static func isWeekday(_ date: Date) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        return weekday != 1 && weekday != 7
    }

    /// 顯示用 HH:mm
    static func timeString(_ date: Date) -> String {
        let f = DateFormatter()
        f.timeZone = timeZone
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    /// 顯示用 yyyy/MM/dd
    static func displayDate(_ key: String) -> String {
        guard key.count == 8 else { return key }
        return "\(key.prefix(4))/\(key.dropFirst(4).prefix(2))/\(key.suffix(2))"
    }

    /// 是否在盤中輪詢時段（週一至週五 8:30–14:00）
    static func isPollingWindow(_ date: Date) -> Bool {
        let m = minuteOfDay(date)
        return isWeekday(date) && m >= hm(8, 30) && m <= hm(14, 0)
    }
}

/// 數字解析工具（處理 TWSE 的千分位、"--" 等格式）
enum NumberParsing {
    static func double(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let cleaned = raw
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned != "--", cleaned != "-" else { return nil }
        return Double(cleaned)
    }

    /// TWSE 漲跌符號欄位可能是 HTML，例如 `<p style= color:red>+</p>`
    static func sign(_ raw: String?) -> Double {
        guard let raw else { return 1 }
        if raw.contains("-") { return -1 }
        return 1
    }
}

extension Double {
    /// 百分比顯示（帶正負號）
    var pctString: String { String(format: "%+.2f%%", self) }
    /// 價格顯示
    var priceString: String { self >= 100 ? String(format: "%.1f", self) : String(format: "%.2f", self) }
    /// 張數顯示
    var lotsString: String {
        self >= 10_000 ? String(format: "%.1f萬張", self / 10_000) : String(format: "%.0f張", self)
    }
    /// 億元顯示
    var yiString: String { String(format: "%.1f億", self / 100_000_000) }
}
