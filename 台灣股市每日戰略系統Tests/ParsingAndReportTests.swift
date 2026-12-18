import XCTest
@testable import TWStockStrategy

final class ParsingTests: XCTestCase {
    func testParseMIIndex() {
        let json: [String: Any] = [
            "stat": "OK",
            "tables": [
                ["title": "115年12月17日 大盤統計資訊", "fields": ["成交統計", "成交金額(元)"],
                 "data": [["1.一般股票", "100"], ["總計(1~15)", "500,000,000,000"]]],
                ["title": "115年12月17日 每日收盤行情(全部)",
                 "fields": ["證券代號", "證券名稱", "成交股數", "成交筆數", "成交金額", "開盤價", "最高價", "最低價", "收盤價", "漲跌(+/-)", "漲跌價差"],
                 "data": [
                    ["2330", "台積電", "30,000,000", "1", "60,000,000,000", "2,000.00", "2,100.00", "1,990.00", "2,090.00", "<p style= color:red>+</p>", "40.00"],
                    ["2317", "鴻海", "50,000,000", "1", "10,000,000,000", "200.00", "201.00", "195.00", "196.00", "<p style= color:green>-</p>", "3.00"],
                    ["9999", "停牌", "0", "0", "0", "--", "--", "--", "--", " ", "0.00"]
                 ]]
            ]
        ]
        let snap = try! XCTUnwrap(TWSEService.parseMIIndex(json, dateKey: "20261217"))
        XCTAssertEqual(snap.quotes.count, 2)
        XCTAssertEqual(snap.marketTradeValue, 500_000_000_000)
        let tsmc = snap.quote(for: "2330")!
        XCTAssertEqual(tsmc.close, 2090)
        XCTAssertEqual(tsmc.changePercent, 40.0 / 2050 * 100, accuracy: 0.0001)
        XCTAssertEqual(snap.quote(for: "2317")!.change, -3)
    }

    func testParseMIIndexNonTradingDay() {
        XCTAssertNil(TWSEService.parseMIIndex(["stat": "很抱歉，沒有符合條件的資料!"], dateKey: "20261219"))
    }

    func testParseMISWithMissingLastPrice() {
        let json: [String: Any] = ["msgArray": [[
            "c": "2330", "n": "台積電", "z": "-", "o": "2155.0000", "h": "2165.0000", "l": "2110.0000",
            "y": "2090.0000", "v": "14342", "t": "10:40:00", "ex": "tse",
            "trade": ["z": "2115.0000"], "b": "2110.0000_2105.0000_"
        ]]]
        let q = try! XCTUnwrap(MISService.parse(json).first)
        XCTAssertEqual(q.last, 2115)
        XCTAssertEqual(q.accumulatedLots, 14342)
        XCTAssertEqual(q.openGapPercent, (2155.0 - 2090) / 2090 * 100, accuracy: 0.0001)
    }

    func testParseYahooSkipsNulls() {
        let json: [String: Any] = ["chart": ["result": [[
            "timestamp": [1_797_555_600, 1_797_555_900],
            "indicators": ["quote": [[
                "open": [100, NSNull()], "high": [101, NSNull()], "low": [99, NSNull()],
                "close": [100.5, NSNull()], "volume": [1000, NSNull()]
            ]]]
        ]]]]
        let bars = YahooService.parseChart(json)
        XCTAssertEqual(bars.count, 1)
        XCTAssertEqual(bars.first?.close, 100.5)
    }

    func testNumberParsing() {
        XCTAssertEqual(NumberParsing.double("1,234.5"), 1234.5)
        XCTAssertNil(NumberParsing.double("--"))
        XCTAssertEqual(NumberParsing.sign("<p style= color:green>-</p>"), -1)
        XCTAssertEqual(NumberParsing.sign("<p style= color:red>+</p>"), 1)
    }
}

final class SectorAndRecommendationTests: XCTestCase {
    private func live(_ code: String, pct: Double) -> LiveQuote {
        LiveQuote(code: code, name: code, last: 100 + pct, open: 100, high: 100 + pct, low: 100,
                  previousClose: 100, accumulatedLots: 5000, time: "09:40:00", exchange: "tse")
    }

    func testThemeDayDetection() {
        let quotes = (1...20).map { live("\(1000 + $0)", pct: Double($0) / 2) }
        let semis = Dictionary(uniqueKeysWithValues: (15...20).map { ("\(1000 + $0)", "半導體") })
        let theme = SectorEngine.analyze(quotes: quotes, industries: semis)
        XCTAssertTrue(theme.isThemeDay)
        XCTAssertEqual(theme.groups.first(where: { $0.industry != "未分類" })?.industry, "半導體")

        let scattered = Dictionary(uniqueKeysWithValues: (1...20).map { ("\(1000 + $0)", "產業\($0)") })
        XCTAssertFalse(SectorEngine.analyze(quotes: quotes, industries: scattered).isThemeDay)
    }

    func testDayTradePicksFilterAndLimit() {
        let latest = DailySnapshot(dateKey: "20261216", quotes: [
            Fixture.quote("1101", open: 100, high: 105, low: 99.5, close: 105, change: 5, value: 2e9),   // 符合
            Fixture.quote("1102", open: 100, high: 104, low: 99.5, close: 103.8, change: 3.8, value: 1e9), // 符合
            Fixture.quote("1103", open: 100, high: 106, low: 99.5, close: 104, change: 4, value: 1e9),   // 收盤位置不夠高
            Fixture.quote("1104", open: 100, high: 110, low: 100, close: 110, change: 10, value: 3e9),   // 漲停排除
            Fixture.quote("1105", open: 100, high: 105, low: 99.5, close: 105, change: 5, value: 1e8),   // 成交金額不足
            Fixture.quote("1106", open: 100, high: 103, low: 99.5, close: 103, change: 3, value: 9e8),   // 符合
            Fixture.quote("1107", open: 100, high: 102.5, low: 99.5, close: 102.5, change: 2.5, value: 9e8) // 符合
        ], marketTradeValue: 0)
        let picks = RecommendationEngine.dayTradePicks(latest: latest, previous: nil, industries: [:], mood: .neutral)
        XCTAssertEqual(picks.count, 3)
        XCTAssertFalse(picks.contains { ["1103", "1104", "1105"].contains($0.code) })
        let bearish = RecommendationEngine.dayTradePicks(latest: latest, previous: nil, industries: [:], mood: .bearish)
        XCTAssertEqual(bearish.count, 2)
    }

    func testSwingPicksRequireBullishAlignment() {
        // 30 天穩定上漲的日 K → 多頭排列；反向排列則為空頭
        let up: [Bar] = (0..<30).map { (i: Int) -> Bar in
            let base: Double = 100 + Double(i)
            let volume: Double = i == 29 ? 5000 : 1000
            return Bar(time: Date(timeIntervalSince1970: Double(i) * 86400),
                       open: base, high: base + 1, low: base - 1, close: base + 0.5, volume: volume)
        }
        let down: [Bar] = (0..<30).map { (i: Int) -> Bar in
            let base: Double = 129 - Double(i)
            return Bar(time: Date(timeIntervalSince1970: Double(i) * 86400),
                       open: base, high: base + 1, low: base - 1, close: base + 0.5, volume: 1000)
        }
        let q1 = Fixture.quote("2001", open: 128, high: 130, low: 127, close: 129.5, change: 2)
        let q2 = Fixture.quote("2002", open: 100, high: 102, low: 99, close: 101, change: 1)
        let picks = RecommendationEngine.swingPicks(candidates: [q1, q2], dailyBars: ["2001": up, "2002": down], industries: [:])
        XCTAssertEqual(picks.map { (r: Recommendation) in r.code }, ["2001"])
    }

    func testReportContainsAllSections() {
        let md = ReportBuilder.markdown(dateKey: "20261217", mood: nil, pattern: nil, latest: nil, previous: nil,
                                        analyses: [], sector: nil, journal: nil, dayTrade: [], swing: [])
        ["開盤型態", "成交量變化", "交易復盤", "早盤推薦", "【當沖】", "【短線】"].forEach {
            XCTAssertTrue(md.contains($0), "報告缺少：\($0)")
        }
    }

    func testOpeningPattern() {
        let bars = Fixture.indexBars().filter { TaipeiClock.dateKey($0.time) == Fixture.today }
        let pattern = ReportBuilder.openingPattern(indexToday: bars, indexPrevClose: 19800)
        XCTAssertEqual(pattern?.label, "開高震盪")
    }

    func testSOPStageByTime() {
        XCTAssertEqual(SOPStage.current(at: Fixture.date(Fixture.today, 8, 40)), .premarket)
        XCTAssertEqual(SOPStage.current(at: Fixture.date(Fixture.today, 9, 20)), .pullback)
        XCTAssertEqual(SOPStage.current(at: Fixture.date(Fixture.today, 9, 37)), .finalCheck)
        XCTAssertEqual(SOPStage.current(at: Fixture.date(Fixture.today, 13, 45)), .review)
        XCTAssertNil(SOPStage.current(at: Fixture.date(Fixture.today, 20, 0)))
        XCTAssertNil(SOPStage.current(at: Fixture.date("20261219", 9, 20))) // 週六
    }
}
