import XCTest
@testable import TWStockStrategy

/// 全市場（上市＋上櫃）族群掃描相關測試
final class MarketScanTests: XCTestCase {
    // MARK: CSV

    func testCSVParserHandlesQuotesCommasAndBOM() {
        let text = "\u{FEFF}公司代號,公司簡稱,產業別,住址\r\n\"5347\",\"世界\",\"24\",\"新竹市, 園區\"\r\n\"8299\",\"群\"\"聯\",\"24\",\"苗栗縣\nA 棟\"\r\n"
        let rows = CSVParser.parse(text)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0], ["公司代號", "公司簡稱", "產業別", "住址"])
        XCTAssertEqual(rows[1][3], "新竹市, 園區")
        XCTAssertEqual(rows[2][1], "群\"聯")
        XCTAssertEqual(rows[2][3], "苗栗縣\nA 棟")
    }

    func testIndustriesFromOTCCSV() {
        let text = "\u{FEFF}出表日期,公司代號,公司名稱,產業別\n\"1151217\",\"5347\",\"世界先進\",\"24\"\n\"1151217\",\"8044\",\"網家\",\"34\"\n"
        let map = TWSEService.industries(fromCSV: text)
        XCTAssertEqual(map["5347"], "半導體")
        XCTAssertEqual(map["8044"], "電子商務")
    }

    // MARK: TPEx

    func testParseTPExDaily() throws {
        let json: [[String: Any]] = [
            ["Date": "1151217", "SecuritiesCompanyCode": "5347", "CompanyName": "世界", "Close": "110.50",
             "Change": "+2.50", "Open": "108.00", "High": "111.00", "Low": "107.50",
             "TradingShares": "25,000,000", "TransactionAmount": "2,750,000,000"],
            ["Date": "1151217", "SecuritiesCompanyCode": "6488", "CompanyName": "環球晶", "Close": "400.00",
             "Change": "-5.00", "Open": "405.00", "High": "406.00", "Low": "398.00",
             "TradingShares": "1,000,000", "TransactionAmount": "400,000,000"],
            ["Date": "1151217", "SecuritiesCompanyCode": "9999", "CompanyName": "無成交", "Close": "----",
             "Change": "0.00", "Open": "----", "High": "----", "Low": "----", "TradingShares": "0", "TransactionAmount": "0"]
        ]
        let snap = try XCTUnwrap(TWSEService.parseTPExDaily(json))
        XCTAssertEqual(snap.dateKey, "20261217")
        XCTAssertEqual(snap.quotes.count, 2)
        XCTAssertEqual(snap.quote(for: "5347")?.change, 2.5)
        XCTAssertEqual(snap.quote(for: "6488")?.change, -5)
        XCTAssertEqual(snap.quote(for: "5347")?.volume, 25_000_000)
    }

    func testROCDateConversion() {
        XCTAssertEqual(TWSEService.gregorianKey(fromROC: "1151217"), "20261217")
        XCTAssertNil(TWSEService.gregorianKey(fromROC: "20261217"))
    }

    // MARK: MIS 批次

    func testBatchesCapAt100() {
        let channels = (0..<1950).map { "tse_\($0).tw" }
        let groups = MISService.batches(channels, size: 500)
        XCTAssertEqual(groups.count, 20)
        XCTAssertTrue(groups.allSatisfy { $0.count <= 100 })
        XCTAssertEqual(groups.flatMap { $0 }, channels)
        XCTAssertEqual(MISService.batches([], size: 100).count, 0)
    }

    func testThrottledResponseDetection() {
        XCTAssertTrue(MISService.isThrottledResponse(Data("\n\n\n  \n".utf8)))
        XCTAssertTrue(MISService.isThrottledResponse(Data()))
        XCTAssertFalse(MISService.isThrottledResponse(Data("{\"msgArray\":[]}".utf8)))
    }

    // MARK: 合併與排名

    private func live(_ code: String, pct: Double, time: String, exchange: String = "tse", lots: Double = 5000) -> LiveQuote {
        LiveQuote(code: code, name: code, last: 100 + pct, open: 100, high: 100 + pct, low: 100,
                  previousClose: 100, accumulatedLots: lots, time: time, exchange: exchange)
    }

    func testMergePrefersNewerQuote() {
        let market = ["2330": live("2330", pct: 1, time: "10:30:00"), "5347": live("5347", pct: 3, time: "10:30:00", exchange: "otc")]
        let fresh = ["2330": live("2330", pct: 2, time: "10:31:00"), "5347": live("5347", pct: 9, time: "10:29:00", exchange: "otc")]
        let merged = SectorEngine.merge(market: market, live: fresh)
        XCTAssertEqual(merged["2330"]?.changePercent ?? 0, 2, accuracy: 1e-9)
        XCTAssertEqual(merged["5347"]?.changePercent ?? 0, 3, accuracy: 1e-9, "舊的即時報價不應覆蓋較新的掃描結果")
    }

    func testRankingIncludesOTCAndCountsBothMarkets() {
        // 上櫃半導體 4 檔大漲，上市為零散產業
        let otc = (1...4).map { live("\(5300 + $0)", pct: 9.0 + Double($0) / 10, time: "10:30:00", exchange: "otc") }
        let tse = (1...30).map { live("\(1100 + $0)", pct: Double($0) / 10, time: "10:30:00") }
        let illiquid = live("5999", pct: 9.9, time: "10:30:00", exchange: "otc", lots: 10)
        var industries = Dictionary(uniqueKeysWithValues: (1...4).map { ("\(5300 + $0)", "半導體") })
        (1...30).forEach { industries["\(1100 + $0)"] = "產業\($0)" }

        let report = SectorEngine.analyze(quotes: otc + tse + [illiquid], industries: industries)
        XCTAssertEqual(report.scannedOTC, 5)
        XCTAssertEqual(report.scannedTSE, 30)
        XCTAssertEqual(Array(report.topGainers.prefix(4)).map(\.exchange), ["otc", "otc", "otc", "otc"])
        XCTAssertFalse(report.topGainers.contains { $0.code == "5999" }, "成交量不足的冷門股不應進排名")
        XCTAssertTrue(report.isThemeDay)
        XCTAssertEqual(report.mainThemes.first?.industry, "半導體")
    }
}
