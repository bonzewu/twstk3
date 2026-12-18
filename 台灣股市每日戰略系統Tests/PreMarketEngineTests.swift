import XCTest
@testable import TWStockStrategy

final class PreMarketEngineTests: XCTestCase {
    func testLimitUpIsDayTradeCandidate() {
        // 昨收 100 → 收 110（漲停，收在最高）
        let q = Fixture.quote("1111", open: 102, high: 110, low: 101, close: 110, change: 10)
        XCTAssertTrue(PreMarketEngine.isLimitUp(q))
        XCTAssertEqual(PreMarketEngine.tags(for: q, previousVolume: nil), [.dayTradeCandidate])
    }

    func testUpperShadowMeansDumped() {
        // 漲 6% 但最高到 9%，上影線明顯
        let q = Fixture.quote("2222", open: 101, high: 109, low: 100.5, close: 106, change: 6)
        XCTAssertTrue(PreMarketEngine.isDumped(q))
        XCTAssertFalse(PreMarketEngine.isLimitUp(q))
    }

    func testNoShadowIsNotDumped() {
        let q = Fixture.quote("3333", open: 101, high: 106.2, low: 100.5, close: 106, change: 6)
        XCTAssertFalse(PreMarketEngine.isDumped(q))
    }

    func testVolumeDoubledMeansBigPlayer() {
        let q = Fixture.quote("4444", open: 100, high: 103, low: 99, close: 103, change: 3, volume: 2_100_000)
        XCTAssertTrue(PreMarketEngine.isBigPlayer(q, previousVolume: 1_000_000))
        XCTAssertFalse(PreMarketEngine.isBigPlayer(q, previousVolume: 1_500_000))
        XCTAssertFalse(PreMarketEngine.isBigPlayer(q, previousVolume: nil))
    }

    func testTopGainersExcludesETFAndIlliquid() {
        let snapshot = DailySnapshot(dateKey: "20261216", quotes: [
            Fixture.quote("0050", open: 100, high: 110, low: 100, close: 110, change: 10),          // ETF
            Fixture.quote("5555", open: 100, high: 108, low: 100, close: 108, change: 8, volume: 100_000), // 冷門
            Fixture.quote("6666", open: 100, high: 105, low: 100, close: 105, change: 5),
            Fixture.quote("7777", open: 100, high: 103, low: 100, close: 103, change: 3)
        ], marketTradeValue: 0)
        let top = PreMarketEngine.topGainers(snapshot)
        XCTAssertEqual(top.map(\.code), ["6666", "7777"])
    }

    func testMoodBearishWhenBothDown() {
        let us = [IndexChange(symbol: "^GSPC", name: "S&P", close: 5000, changePercent: -1.2)]
        XCTAssertEqual(PreMarketEngine.mood(nightFuturesPercent: -1.0, usIndices: us).tone, .bearish)
        XCTAssertEqual(PreMarketEngine.mood(nightFuturesPercent: 1.0, usIndices: us).tone, .neutral)
        XCTAssertEqual(PreMarketEngine.mood(nightFuturesPercent: nil, usIndices: []).tone, .neutral)
    }

    func testCandleClassification() {
        let red = Fixture.bar("20261216", 9, 30, 100, 102.1, 99.9, 102, 1000)
        let black = Fixture.bar("20261216", 9, 30, 102, 102.1, 99.9, 100, 1000)
        let doji = Fixture.bar("20261216", 9, 30, 100, 101, 99, 100.1, 1000)
        XCTAssertEqual(PreMarketEngine.classify(red), .longRed)
        XCTAssertEqual(PreMarketEngine.classify(black), .longBlack)
        XCTAssertEqual(PreMarketEngine.classify(doji), .neutral)
    }

    func testScanAttachesPreviousVolumeAndIndustry() {
        let latest = DailySnapshot(dateKey: "20261216", quotes: [
            Fixture.quote("2330", open: 100, high: 110, low: 100, close: 110, change: 10, volume: 3_000_000)
        ], marketTradeValue: 0)
        let previous = DailySnapshot(dateKey: "20261215", quotes: [
            Fixture.quote("2330", open: 100, high: 100, low: 100, close: 100, change: 0, volume: 1_000_000)
        ], marketTradeValue: 0)
        let items = PreMarketEngine.scan(latest: latest, previous: previous, industries: ["2330": "半導體"])
        XCTAssertEqual(items.first?.industry, "半導體")
        XCTAssertEqual(items.first?.volumeRatio ?? 0, 3, accuracy: 0.001)
        XCTAssertEqual(Set(items.first?.tags ?? []), [.dayTradeCandidate, .bigPlayerYesterday])
    }
}
