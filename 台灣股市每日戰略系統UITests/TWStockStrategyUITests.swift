import XCTest

/// 端對端 UI 測試：啟動 App 並切換各頁面
final class TWStockStrategyUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testLaunchAndNavigateSidebar() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))

        let pages = ["SOP 流程圖", "⓪ 台指期夜盤", "① 盤前標記", "②–⑥ 盤中監控", "⑦ 族群分析", "⑧ 持倉管理", "⑨ 收盤復盤", "每日報告與推薦", "今日總覽"]
        for page in pages {
            let cell = app.outlines.staticTexts[page]
            XCTAssertTrue(cell.waitForExistence(timeout: 5), "找不到側邊欄項目：\(page)")
            cell.click()
        }
        XCTAssertTrue(app.staticTexts["當沖第七年・開盤二十五分鐘 SOP"].waitForExistence(timeout: 5))
    }

    /// 第 0 步：輸入夜盤數字並按執行
    func testNightFuturesExecute() throws {
        let app = XCUIApplication()
        app.launch()
        app.outlines.staticTexts["⓪ 台指期夜盤"].click()
        let field = app.textFields["nightFuturesInput"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("-1.5")
        app.buttons["nightFuturesExecute"].click()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "value CONTAINS '已套用'")).firstMatch.waitForExistence(timeout: 5))
    }
}
