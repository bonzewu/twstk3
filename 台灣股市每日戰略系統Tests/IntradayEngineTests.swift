import XCTest
@testable import TWStockStrategy

final class IntradayEngineTests: XCTestCase {
    private func analyze(today: [Bar], index: [Bar] = Fixture.indexBars(), hour: Int = 9, minute: Int = 45) -> StockAnalysis {
        let result = IntradayEngine.analyze(
            code: "9999", name: "測試股", industry: "半導體",
            stockBars: Fixture.yesterdayBars() + today, indexBars: index,
            now: Fixture.date(Fixture.today, hour, minute))
        return try! XCTUnwrap(result)
    }

    func testOpeningScore() {
        XCTAssertEqual(IntradayEngine.openingScore(gapPercent: 3.5), .guarded)
        XCTAssertEqual(IntradayEngine.openingScore(gapPercent: 0.2), .ignored)
        XCTAssertEqual(IntradayEngine.openingScore(gapPercent: -1), .ignored)
        XCTAssertEqual(IntradayEngine.openingScore(gapPercent: 1.5), .mildGapUp)
    }

    func testSessionsSplitByTaipeiDate() {
        let sessions = IntradayEngine.sessions(Fixture.yesterdayBars() + Fixture.todayBullishBars())
        XCTAssertEqual(sessions.map(\.dateKey), [Fixture.yesterday, Fixture.today])
        XCTAssertEqual(sessions[0].totalVolume, 54_000)
    }

    func testVWAP() {
        let bars = [Fixture.bar(Fixture.today, 9, 0, 10, 10, 10, 10, 100),
                    Fixture.bar(Fixture.today, 9, 5, 20, 20, 20, 20, 300)]
        XCTAssertEqual(IntradayEngine.vwap(bars) ?? 0, 17.5, accuracy: 0.0001)
        XCTAssertNil(IntradayEngine.vwap([]))
    }

    func testPullbackVolumeShrinkingAndExpanding() {
        let shrink = IntradayEngine.pullbackVolume(Array(Fixture.todayBullishBars().prefix(6)))
        XCTAssertEqual(shrink.0, .shrinking)
        XCTAssertEqual(shrink.pullbackLow ?? 0, 101.3, accuracy: 0.001)

        var bars = Array(Fixture.todayBullishBars().prefix(6))
        bars[5] = Fixture.bar(Fixture.today, 9, 25, 101.9, 102, 101.3, 101.5, 12000) // 越跌量越大
        XCTAssertEqual(IntradayEngine.pullbackVolume(bars).0, .expanding)
    }

    func testFullBullishScenarioIsEntryReady() {
        let a = analyze(today: Fixture.todayBullishBars())
        XCTAssertEqual(a.openingScore, .ignored)            // 開 +0.5%
        XCTAssertEqual(a.firstWave, .watchPullback)          // 衝上去量也放大
        XCTAssertTrue(a.isPullbackCandidate)                 // 最高 +4.5%，拉回剩 +1.5%
        XCTAssertEqual(a.pullbackVolume, .shrinking)
        XCTAssertEqual(a.relativeStrength, .selfStrong)
        XCTAssertFalse(a.brokeOpenLow)
        XCTAssertEqual(a.today930, .longRed)
        XCTAssertEqual(a.signal930, .long)
        XCTAssertEqual(a.yesterday930, .longRed)
        XCTAssertTrue(a.gate1)
        XCTAssertTrue(a.gate2)
        XCTAssertTrue(a.gate3)
        XCTAssertEqual(a.stopLoss ?? 0, 101.3, accuracy: 0.001)
        XCTAssertEqual(a.target ?? 0, 103.8, accuracy: 0.001)
        guard case .entryReady = a.verdict else { return XCTFail("應為可進場，實際：\(a.verdict)") }
    }

    func testBeforeNineFiveDoesNotTrade() {
        let a = analyze(today: Fixture.todayBullishBars(), hour: 9, minute: 3)
        guard case .watching = a.verdict else { return XCTFail("9:05 前應只觀察") }
        XCTAssertEqual(a.signal930, .pending)
    }

    func testBrokenOpenLowIsRemoved() {
        var bars = Fixture.todayBullishBars()
        bars[4] = Fixture.bar(Fixture.today, 9, 20, 102.8, 103, 99.5, 101.9, 3000) // 跌破開盤低點 100.2
        let a = analyze(today: bars)
        XCTAssertTrue(a.brokeOpenLow)
        guard case .removed = a.verdict else { return XCTFail("破開盤低點應刪自選") }
    }

    func testFollowMarketIsRemoved() {
        let a = analyze(today: Fixture.todayBullishBars(), index: Fixture.indexBars(downDuringPullback: true))
        XCTAssertEqual(a.relativeStrength, .followMarket)
        guard case .removed = a.verdict else { return XCTFail("跟風漲應刪除") }
    }

    func testNoSignalAt930IsSkipped() {
        var bars = Fixture.todayBullishBars()
        bars[6] = Fixture.bar(Fixture.today, 9, 30, 101.5, 101.9, 101.3, 101.6, 1500) // 實體短、量沒放大
        let a = analyze(today: bars)
        XCTAssertEqual(a.signal930, .none)
        guard case .skipped = a.verdict else { return XCTFail("9:30 不表態應跳過") }
    }

    func testAfterTenNoNewEntry() {
        var bars = Fixture.todayBullishBars()
        bars += [Fixture.bar(Fixture.today, 9, 45, 104, 104.3, 103.8, 104.1, 1500),
                 Fixture.bar(Fixture.today, 9, 50, 104.1, 104.4, 103.9, 104.2, 1500),
                 Fixture.bar(Fixture.today, 9, 55, 104.2, 104.5, 104.0, 104.3, 1500),
                 Fixture.bar(Fixture.today, 10, 0, 104.3, 104.6, 104.1, 104.4, 1500)]
        let a = analyze(today: bars, hour: 10, minute: 20)
        guard case .noNewEntry = a.verdict else { return XCTFail("10:00 後不應再進場，實際：\(a.verdict)") }
    }

    func testPositionAdvice() {
        let p = Position(code: "9999", name: "測試股", side: .long, entryPrice: 104, stopLoss: 101.3,
                         target: 103.8, entryTime: Date())
        XCTAssertTrue(IntradayEngine.positionAdvice(p, last: 101, vwap: 102, recentBars: []).contains("停損"))
        let heavy = [Fixture.bar(Fixture.today, 10, 0, 103, 103, 102, 102, 100),
                     Fixture.bar(Fixture.today, 10, 5, 102, 102, 101.5, 101.6, 900)]
        XCTAssertTrue(IntradayEngine.positionAdvice(p, last: 101.6, vwap: 102.5, recentBars: heavy).contains("均價線"))
        XCTAssertTrue(IntradayEngine.positionAdvice(p, last: 105, vwap: 103, recentBars: []).contains("續抱"))
    }
}
