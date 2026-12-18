import Foundation
@testable import TWStockStrategy

/// 測試用資料產生器
enum Fixture {
    static func date(_ key: String, _ hour: Int, _ minute: Int) -> Date {
        let base = TaipeiClock.date(fromKey: key)!
        return TaipeiClock.calendar.date(byAdding: .minute, value: hour * 60 + minute, to: base)!
    }

    static func bar(_ key: String, _ hour: Int, _ minute: Int,
                    _ o: Double, _ h: Double, _ l: Double, _ c: Double, _ v: Double) -> Bar {
        Bar(time: date(key, hour, minute), open: o, high: h, low: l, close: c, volume: v)
    }

    static func quote(_ code: String, open: Double, high: Double, low: Double, close: Double,
                      change: Double, volume: Double = 1_000_000, value: Double = 1e9, name: String? = nil) -> DailyQuote {
        DailyQuote(code: code, name: name ?? "股\(code)", volume: volume, tradeValue: value,
                   open: open, high: high, low: low, close: close, change: change)
    }

    static let yesterday = "20261216"
    static let today = "20261217"

    /// 昨天：9:00–13:25 共 54 根，每根 1000 股，收在 100；9:30 為長紅
    static func yesterdayBars() -> [Bar] {
        (0..<54).map { i in
            let minute = 9 * 60 + i * 5
            if minute == 9 * 60 + 30 {
                return bar(yesterday, 9, 30, 98, 100.2, 97.9, 100, 1000)
            }
            return bar(yesterday, minute / 60, minute % 60, 100, 100.2, 99.8, 100, 1000)
        }
    }

    /// 今天：開平 → 衝到 +4.5% → 量縮拉回剩 +1.5% → 9:30 長紅帶量 → 不破低點
    static func todayBullishBars() -> [Bar] {
        [
            bar(today, 9, 0, 100.5, 101.5, 100.2, 101.2, 8000),
            bar(today, 9, 5, 101.2, 103.0, 101.0, 102.8, 9000),
            bar(today, 9, 10, 102.8, 104.5, 102.6, 104.2, 10000),
            bar(today, 9, 15, 104.2, 104.3, 102.5, 102.8, 5000),
            bar(today, 9, 20, 102.8, 103.0, 101.6, 101.9, 3000),
            bar(today, 9, 25, 101.9, 102.0, 101.3, 101.5, 2000),
            bar(today, 9, 30, 101.5, 103.8, 101.4, 103.6, 3500),
            bar(today, 9, 35, 103.6, 104.0, 103.0, 103.8, 2500),
            bar(today, 9, 40, 103.8, 104.2, 103.5, 104.0, 2000)
        ]
    }

    /// 指數：昨天收 20000，今天每根微幅上漲（平盤附近）
    static func indexBars(downDuringPullback: Bool = false) -> [Bar] {
        let y = bar(yesterday, 13, 25, 20000, 20010, 19990, 20000, 0)
        let t = (0..<9).map { i -> Bar in
            let minute = 9 * 60 + i * 5
            let base = 20000 + Double(i) * 2
            let isPullback = (3...5).contains(i)
            let close = downDuringPullback && isPullback ? base - 20 : base + 2
            return bar(today, minute / 60, minute % 60, base, max(base, close) + 1, min(base, close) - 1, close, 0)
        }
        return [y] + t
    }
}
