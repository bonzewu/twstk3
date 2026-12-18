import XCTest
@testable import TWStockStrategy

/// 第 0 步：台指期夜盤換算（純函式）
final class NightFuturesConversionTests: XCTestCase {
    private func percent(_ text: String, _ mode: NightFuturesMode, ref: String = "") -> Double? {
        try? PreMarketEngine.nightFuturesPercent(text: text, mode: mode, referenceText: ref).get().percent
    }

    func testPercentMode() {
        XCTAssertEqual(percent("-1.25", .percent) ?? 0, -1.25, accuracy: 1e-9)
        XCTAssertEqual(percent("+0.8%", .percent) ?? 0, 0.8, accuracy: 1e-9)
        XCTAssertEqual(percent("－2", .percent) ?? 0, -2, accuracy: 1e-9) // 全形負號
    }

    func testPointsMode() {
        XCTAssertEqual(percent("-230", .points, ref: "23,000") ?? 0, -1.0, accuracy: 1e-9)
    }

    func testCloseMode() {
        XCTAssertEqual(percent("23230", .close, ref: "23000") ?? 0, 1.0, accuracy: 1e-9)
    }

    func testErrors() {
        func error(_ text: String, _ mode: NightFuturesMode, ref: String = "") -> NightFuturesError? {
            if case .failure(let e) = PreMarketEngine.nightFuturesPercent(text: text, mode: mode, referenceText: ref) { return e }
            return nil
        }
        XCTAssertEqual(error("abc", .percent), .notANumber)
        XCTAssertEqual(error("-200", .points), .missingReference)
        XCTAssertEqual(error("15", .percent), .outOfRange(15))
        XCTAssertNil(error("-1", .percent))
    }
}

/// 第 0 步：按「執行」後的連動（功能測試，不連網）
@MainActor
final class NightFuturesStoreTests: XCTestCase {
    private var store: StrategyStore!

    override func setUp() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = StrategyStore(persistence: PersistenceStore(baseDirectory: dir))
    }

    func testDraftDoesNotTakeEffectUntilExecute() {
        store.nightFuturesDraft = "-1.5"
        XCTAssertNil(store.nightFuturesPercent, "未按執行前不應生效")
        XCTAssertEqual(store.mood.tone, .neutral)

        store.applyNightFutures()
        XCTAssertEqual(store.nightFuturesPercent ?? 0, -1.5, accuracy: 1e-9)
        XCTAssertEqual(store.mood.tone, .bearish, "只有夜盤且大跌時應為偏空")
        XCTAssertTrue(store.reportMarkdown.contains("台指期夜盤 -1.50%"))
        XCTAssertTrue(store.nightFuturesStatus?.contains("✅") ?? false)
    }

    func testEmptyExecuteKeepsOriginalOutput() {
        let originalReport = store.reportMarkdown
        let originalTone = store.mood.tone

        store.nightFuturesDraft = "   "
        store.applyNightFutures()
        XCTAssertNil(store.appliedNightFutures)
        XCTAssertEqual(store.mood.tone, originalTone)
        XCTAssertEqual(store.reportMarkdown, originalReport, "未輸入時輸出應與原本相同")
    }

    func testClearRevertsToOriginal() {
        let originalReport = store.reportMarkdown
        store.nightFuturesDraft = "1.2"
        store.applyNightFutures()
        XCTAssertNotEqual(store.reportMarkdown, originalReport)

        store.clearNightFutures()
        XCTAssertNil(store.appliedNightFutures)
        XCTAssertEqual(store.reportMarkdown, originalReport)
    }

    func testInvalidInputIsRejectedAndKeepsPreviousValue() {
        store.nightFuturesDraft = "0.6"
        store.applyNightFutures()
        store.nightFuturesDraft = "跌很多"
        store.applyNightFutures()
        XCTAssertEqual(store.nightFuturesPercent ?? 0, 0.6, accuracy: 1e-9, "無效輸入不應覆蓋已套用的值")
        XCTAssertTrue(store.nightFuturesStatus?.hasPrefix("❌") ?? false)
    }

    func testPointsModeWithReference() {
        store.nightFuturesMode = .close
        store.nightFuturesReferenceDraft = "20000"
        store.nightFuturesDraft = "19800"
        store.applyNightFutures()
        XCTAssertEqual(store.nightFuturesPercent ?? 0, -1.0, accuracy: 1e-9)
        XCTAssertEqual(store.appliedNightFutures?.reference, 20000)
    }

    func testAppliedValuePersistsAcrossLaunch() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let first = StrategyStore(persistence: PersistenceStore(baseDirectory: dir))
        first.nightFuturesDraft = "-0.9"
        first.applyNightFutures()

        let second = StrategyStore(persistence: PersistenceStore(baseDirectory: dir))
        XCTAssertEqual(second.nightFuturesPercent ?? 0, -0.9, accuracy: 1e-9)
        XCTAssertEqual(second.nightFuturesDraft, "-0.9")
    }
}
