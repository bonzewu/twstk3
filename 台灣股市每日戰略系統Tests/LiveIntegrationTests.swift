import XCTest
@testable import TWStockStrategy

/// 功能測試：串接真實公開 API 跑完整流程。
/// 需要網路，預設略過；執行方式：
/// `TEST_RUNNER_TW_LIVE_TESTS=1 xcodebuild test ... -only-testing:TWStockStrategyTests/LiveIntegrationTests`
final class LiveIntegrationTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TW_LIVE_TESTS"] == "1", "未設定 TW_LIVE_TESTS=1，略過連網測試")
    }

    func testEndToEndPipelineWithLiveData() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = PersistenceStore(baseDirectory: dir)
        let twse = TWSEService(cache: store)
        let yahoo = YahooService()
        let mis = MISService()

        // ① 盤後資料與標記
        let snaps = try await twse.recentSnapshots(count: 2)
        XCTAssertEqual(snaps.count, 2)
        XCTAssertGreaterThan(snaps[0].quotes.count, 500)
        let industries = await twse.industryMap()
        XCTAssertEqual(industries["2330"], "半導體")
        let items = PreMarketEngine.scan(latest: snaps[0], previous: snaps[1], industries: industries)
        XCTAssertEqual(items.count, 20)
        print("【盤前標記 \(snaps[0].dateKey)】")
        items.prefix(10).forEach { print("  \($0.quote.code) \($0.quote.name) \($0.quote.changePercent.pctString) \($0.tags.map(\.rawValue))") }

        // 情緒底色
        let us = try await yahoo.indexChange(symbol: "^GSPC", name: "S&P 500")
        let mood = PreMarketEngine.mood(nightFuturesPercent: nil, usIndices: [us])
        print("【情緒】\(mood.tone.rawValue) S&P \(us.changePercent.pctString)")

        // ②–⑥ 盤中分析
        let index = try await yahoo.bars(symbol: "^TWII", interval: "5m", range: "5d")
        let tsmc = try await yahoo.bars(symbol: "2330.TW", interval: "5m", range: "5d")
        let analysis = try XCTUnwrap(IntradayEngine.analyze(code: "2330", name: "台積電", industry: "半導體",
                                                            stockBars: tsmc, indexBars: index, now: Date()))
        print("【2330】\(analysis.sessionDate) 開盤 \(analysis.openingScore?.rawValue ?? "-") 拉回量 \(analysis.pullbackVolume.rawValue) "
              + "9:30 \(analysis.signal930.rawValue) 三關 \(analysis.gatesPassed)/3 → \(analysis.verdict.label)：\(analysis.verdict.detail)")
        XCTAssertNotNil(analysis.openLow)

        // ⑦ 族群：全市場上市＋上櫃
        XCTAssertEqual(industries["5347"], "半導體", "上櫃產業別應已合併")
        let otcResult = await twse.otcSnapshot()
        let otc = try XCTUnwrap(otcResult)
        let tseCodes = snaps[0].quotes.filter(\.isCommonStock).map(\.code)
        let otcCodes = otc.quotes.filter(\.isCommonStock).map(\.code)
        XCTAssertGreaterThan(otcCodes.count, 500)
        let started = Date()
        let quotes = await mis.quotes(tseCodes: tseCodes, otcCodes: otcCodes, batchSize: 100, pause: 2.5)
        let elapsed = Date().timeIntervalSince(started)
        let sector = SectorEngine.analyze(quotes: Array(quotes.values), industries: industries)
        print("【全市場掃描】請求 上市 \(tseCodes.count)＋上櫃 \(otcCodes.count) 檔，取得 上市 \(sector.scannedTSE)＋上櫃 \(sector.scannedOTC) 檔，耗時 \(Int(elapsed)) 秒")
        XCTAssertGreaterThan(Double(quotes.count), Double(tseCodes.count + otcCodes.count) * 0.9, "掃描覆蓋率應 > 90%")
        XCTAssertGreaterThan(sector.scannedOTC, 500)
        sector.topGainers.enumerated().forEach { i, q in
            print("  \(i + 1). \(q.code) \(q.name) [\(q.exchange == "otc" ? "上櫃" : "上市")] \(industries[q.code] ?? "未分類") \(q.changePercent.pctString)")
        }
        print("【族群】\(sector.advice)")

        // ⑪ 推薦與報告
        let dayTrade = RecommendationEngine.dayTradePicks(latest: snaps[0], previous: snaps[1], industries: industries, mood: mood.tone)
        print("【當沖推薦】" + dayTrade.map { "\($0.code) \($0.name)" }.joined(separator: "、"))
        let report = ReportBuilder.markdown(dateKey: analysis.sessionDate, mood: mood,
                                            pattern: ReportBuilder.openingPattern(
                                                indexToday: IntradayEngine.sessions(index).last?.bars ?? [],
                                                indexPrevClose: IntradayEngine.sessions(index).dropLast().last?.lastClose),
                                            latest: snaps[0], previous: snaps[1], analyses: [analysis], sector: sector,
                                            journal: nil, dayTrade: dayTrade, swing: [])
        XCTAssertTrue(report.contains("開盤型態"))
        print(report)
    }
}
