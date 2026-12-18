# 台灣股市每日戰略系統

依《台灣股市每日戰略系統規格書》與「當沖第七年・開盤二十五分鐘 SOP」流程圖實作的 macOS 原生 App（SwiftUI）。
把開盤前 8:30 到收盤後 14:00 的十個步驟變成可自動計算、即時提醒的工作台，並每天產出開盤型態、成交量變化、交易復盤與早盤【當沖】【短線】推薦。

> 「9:05 前不動手・9:15 看拉回量・9:30 等 K 棒表態・9:40 才進場・破了開盤低點就刪自選」

## 功能對照

| SOP 步驟 | 時間 | App 頁面 | 自動判斷內容 |
|---|---|---|---|
| ⓪ 輸入台指期夜盤 | 8:30 前 | 台指期夜盤 | 手動輸入漲跌幅％、漲跌點數或夜盤收盤點位（點數／點位會以日盤收盤為基準換算），按「執行」後連動更新情緒底色、應對建議、當沖推薦檔數與每日報告；未輸入就執行或按「清除」則維持原本輸出 |
| ① 先標記，不要先預測 | 8:30–9:00 | 盤前標記 | 昨日漲幅前 20 名標記「隔日沖候選／昨天有人倒貨／昨天有大人」；美股指數＋台指期夜盤判斷情緒底色；昨天 9:30 五分 K 是長紅或長黑 |
| ② 只看第一盤 | 9:00–9:05 | 盤中監控 | 開盤跳空幅度 → 「今天有人顧／小幅開高／今天沒人理」 |
| ③ 等第一波 | 9:05–9:15 | 盤中監控 | 衝高量縮打星號、量增列入「等一下看拉回」 |
| ④ 第一次拉回 | 9:15–9:30 | 盤中監控 | 漲 4% 拉回剩 1–2%、拉回量縮／量增、自己強／跟風漲、是否破開盤低點 |
| ⑤ 9:30 K 棒表態 | 9:30–9:35 | 盤中監控 | 長紅＋量 1.5 倍（做多）、長黑＋破開盤低點（做空）、沒訊號跳過 |
| ⑥ 三關檢查 | 9:35–9:40 | 盤中監控／今日總覽 | 前 30 分量 > 昨量 40%、自己強、拉回量縮＋站上均價線；自動算停損（拉回低點）與停利（9:30 高點） |
| ⑦ 看族群 | 9:40–10:00 | 族群分析 | 掃描**全市場上市＋上櫃普通股**（約 1,960 檔），即時漲幅前 20 名依產業分組，判斷族群盤或散戶盤 |
| ⑧ 只做兩件事 | 10:00 後 | 持倉管理 | 守均價線：跌破且量增出場；10:00 後不再給進場訊號 |
| ⑨ 五分鐘復盤 | 13:30–14:00 | 收盤復盤 | 5 分鐘倒數、三個問題、系統自動摘要、歷史紀錄 |
| ⑩ 默念 | 開盤前 | 全頁橫幅 | 五句 SOP |
| ⑪ 每日報告 | 全天 | 每日報告與推薦 | 開盤型態、成交量變化、交易復盤、早盤【當沖】【短線】各 2～3 檔；可複製或輸出 Markdown |

另有：SOP 流程圖頁（目前所在階段會反白）、階段切換通知、自選股管理。

## 系統需求

- macOS 13 Ventura 以上
- Xcode 15 以上

## 建置與執行

```bash
# 以 Xcode 開啟
open 台灣股市每日戰略系統.xcodeproj
# 選擇 scheme「台灣股市每日戰略系統」→ ⌘R

# 或以命令列建置
xcodebuild -project 台灣股市每日戰略系統.xcodeproj -scheme 台灣股市每日戰略系統 \
  -configuration Release -derivedDataPath build/DerivedData build
open "build/DerivedData/Build/Products/Release/台灣股市每日戰略系統.app"
```

專案使用「Sign to Run Locally」（ad-hoc 簽章），不需要 Apple 開發者帳號；已啟用 App Sandbox，只開放對外網路連線。

## 測試

```bash
# 單元測試（策略引擎、資料解析、報告）
xcodebuild test -project 台灣股市每日戰略系統.xcodeproj -scheme 台灣股市每日戰略系統 \
  -only-testing:TWStockStrategyTests -derivedDataPath build/DerivedData

# UI 端對端測試（需在「系統設定 → 隱私權與安全性 → 輔助使用」允許 Xcode／終端機）
xcodebuild test -project 台灣股市每日戰略系統.xcodeproj -scheme 台灣股市每日戰略系統 \
  -only-testing:TWStockStrategyUITests -derivedDataPath build/DerivedData
```

## 架構

```
台灣股市每日戰略系統/
├── App/            App 進入點、選單指令
├── Models/         資料模型（DailyQuote、Bar、LiveQuote、標記列舉…）
├── Utilities/      台北時區工具、數字解析、日誌（os.Logger）與錯誤型別
├── Services/       TWSE 盤後／MIS 即時／Yahoo K 線／JSON 儲存（皆為 actor）
├── Engine/         策略引擎：全部為純函式，方便測試
│   ├── SOPStage            十個階段的時間窗、清單與提示
│   ├── PreMarketEngine     ① 盤前標記、情緒底色、K 棒分類
│   ├── IntradayEngine      ②–⑥、⑧ 盤中判斷與持倉建議
│   ├── SectorEngine        ⑦ 族群分析
│   ├── RecommendationEngine ⑪ 當沖／短線推薦
│   └── ReportBuilder       ⑪ 每日報告 Markdown
├── ViewModels/     StrategyStore：排程抓資料、呼叫引擎、保存狀態
└── Views/          SwiftUI 畫面（含 Swift Charts 5 分 K 蠟燭圖＋均價線）
```

### 資料來源

| 用途 | 來源 |
|---|---|
| 全市場每日收盤行情、大盤成交金額 | TWSE `rwd/zh/afterTrading/MI_INDEX`（已收盤日期會快取在本機） |
| 上市公司產業別 | TWSE OpenAPI `v1/opendata/t187ap03_L` |
| 上櫃股票清單 | TPEx OpenAPI `v1/tpex_mainboard_daily_close_quotes` |
| 上櫃公司產業別 | MOPS 開放資料 `mopsfin.twse.com.tw/opendata/t187ap03_O.csv`（產業代碼與上市相同） |
| 盤中即時報價、加權指數 | TWSE MIS `stock/api/getStockInfo.jsp`：自選／焦點股每 30 秒；全市場掃描每批 100 檔、間隔 2.5 秒，盤中約每 3 分鐘一輪 |
| 個股／加權指數 5 分 K、日 K | Yahoo Finance chart API（每 60 秒） |
| 美股指數（道瓊、S&P 500、那斯達克、費半） | Yahoo Finance chart API |
| 台指期夜盤 | 於「⓪ 台指期夜盤」手動輸入後按執行（沒有穩定的免費公開 API） |

資料儲存於 `~/Library/Containers/com.bonzewu.TWStockStrategy/Data/Library/Application Support/TWStockStrategy/`（自選股、復盤日誌、持倉、快取、輸出的報告）。

### 主要門檻值

都放在各引擎的 `Config` 結構裡，可依需求調整：

- 漲停：漲幅 ≥ 9.4% 且收在最高
- 倒貨：漲幅 ≥ 5%，上影線 ≥ 振幅 30% 且 ≥ 昨收 1%
- 長紅／長黑：實體 ≥ 振幅 60% 且 ≥ 開盤價 0.8%
- 自己強：比大盤強 ≥ 1 個百分點，且大盤下跌的 K 棒中有 60% 以上個股不跌超過 0.2%
- 族群盤：前 20 名中同產業 ≥ 3 檔且佔比 ≥ 15%（排名只計當日成交 ≥ 300 張的普通股）

## 限制

- 全市場掃描一輪約 1 分鐘，族群排名最多落後即時行情約 3 分鐘。MIS 被限流時（回傳空白頁）會自動退避重試，連續 3 批失敗就提早結束該輪，未取得的股票沿用上一輪報價。
- 盤前標記（①）與早盤推薦（⑪）仍只涵蓋上市股；上櫃股在族群分析（⑦）與自選股中支援。
- Yahoo 5 分 K 可能比交易所稍慢；開盤第一筆等即時判斷請以券商看盤軟體為準。

## 免責聲明

本程式依公開資料與固定技術規則自動計算，只用於紀律執行與學習，**不構成任何投資建議**。投資有風險，請自行判斷。
