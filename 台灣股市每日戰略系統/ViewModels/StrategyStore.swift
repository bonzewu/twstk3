import Foundation
import SwiftUI
import UserNotifications

/// App 的主要狀態容器：負責排程資料抓取、呼叫各策略引擎並保存結果
@MainActor
final class StrategyStore: ObservableObject {
    // MARK: 盤後資料
    @Published private(set) var latest: DailySnapshot?
    @Published private(set) var previous: DailySnapshot?
    /// 上櫃最近一個交易日收盤行情（提供全市場掃描的上櫃股票清單）
    @Published private(set) var otcLatest: DailySnapshot? {
        didSet { otcCodeSet = Set(otcLatest?.quotes.map(\.code) ?? []) }
    }
    @Published private(set) var industries: [String: String] = [:]
    @Published private(set) var preMarketItems: [PreMarketItem] = []

    // MARK: 情緒
    @Published private(set) var usIndices: [IndexChange] = []
    /// 第 0 步：輸入中的草稿（按「執行」才會生效）
    @Published var nightFuturesDraft: String = ""
    @Published var nightFuturesMode: NightFuturesMode = .percent
    @Published var nightFuturesReferenceDraft: String = ""
    /// 已套用的夜盤數字；nil 代表未輸入，維持原本的輸出
    @Published private(set) var appliedNightFutures: NightFuturesInput?
    /// 執行結果或錯誤訊息
    @Published private(set) var nightFuturesStatus: String?

    // MARK: 盤中
    @Published private(set) var liveQuotes: [String: LiveQuote] = [:]
    @Published private(set) var indexQuote: LiveQuote?
    @Published private(set) var indexBars: [Bar] = []
    @Published private(set) var seriesByCode: [String: [Bar]] = [:]
    @Published private(set) var analyses: [StockAnalysis] = []
    @Published private(set) var sectorReport: SectorReport?
    /// 全市場（上市＋上櫃）掃描結果
    @Published private(set) var marketQuotes: [String: LiveQuote] = [:]
    @Published private(set) var isScanningMarket = false
    @Published private(set) var lastMarketScan: Date?

    // MARK: 推薦 / 使用者資料
    @Published private(set) var dayTradePicks: [Recommendation] = []
    @Published private(set) var swingPicks: [Recommendation] = []
    @Published private(set) var watchlist: [String] = []
    @Published private(set) var positions: [Position] = []
    @Published private(set) var journal: [String: JournalEntry] = [:]

    // MARK: 狀態
    @Published private(set) var now = Date()
    @Published private(set) var isLoadingDaily = false
    @Published private(set) var isLoadingIntraday = false
    @Published private(set) var lastLiveUpdate: Date?
    @Published private(set) var lastIntradayUpdate: Date?
    @Published private(set) var messages: [String] = []
    @Published var notificationsEnabled = true

    let persistence: PersistenceStore
    private let twse: TWSEService
    private let mis: MISService
    private let yahoo: YahooService
    private var timer: Timer?
    private var lastStage: SOPStage?
    private var bootstrapped = false
    private var tick = 0
    private var otcCodeSet = Set<String>()
    /// 全市場掃描：每批 100 檔、批次間隔 2.5 秒（約 20 批、50 秒）；
    /// 上一輪結束滿 150 秒才開始下一輪（實測 2 秒間隔仍偶爾被 MIS 限流）
    private let scanBatchSize = 100
    private let scanPause = 2.5
    private let scanInterval: TimeInterval = 150

    init(persistence: PersistenceStore = PersistenceStore()) {
        self.persistence = persistence
        self.twse = TWSEService(cache: persistence)
        self.mis = MISService()
        self.yahoo = YahooService()
        watchlist = persistence.load(name: "watchlist") ?? ["2330", "2317", "2454"]
        journal = persistence.load(name: "journal") ?? [:]
        positions = persistence.load(name: "positions_\(TaipeiClock.dateKey(Date()))") ?? []
        appliedNightFutures = persistence.load(name: Self.nightFuturesFileName(Date()))
        if let applied = appliedNightFutures {
            nightFuturesMode = applied.mode
            nightFuturesDraft = Self.plainNumber(applied.value)
            nightFuturesReferenceDraft = applied.reference.map(Self.plainNumber) ?? ""
        }
    }

    // MARK: 衍生資料

    var currentStage: SOPStage? { SOPStage.current(at: now) }
    var todayKey: String { TaipeiClock.dateKey(now) }

    var nightFuturesPercent: Double? { appliedNightFutures?.percent }

    /// 換算基準建議值：加權指數最近一個交易日收盤（近似台指期日盤收盤）
    var suggestedNightFuturesReference: Double? {
        IntradayEngine.sessions(indexBars).last?.lastClose ?? indexQuote?.previousClose
    }

    var mood: MarketMood {
        PreMarketEngine.mood(nightFuturesPercent: nightFuturesPercent, usIndices: usIndices)
    }

    /// 本日聚焦清單：自選 + 昨日漲幅前 20 + 當沖推薦（最多 40 檔）
    var focusCodes: [String] {
        let ordered = watchlist + dayTradePicks.map(\.code) + preMarketItems.map(\.quote.code)
        var seen = Set<String>()
        return Array(ordered.filter { seen.insert($0).inserted }.prefix(40))
    }

    var indexSessionToday: [Bar] { IntradayEngine.sessions(indexBars).last?.bars ?? [] }

    var indexPrevClose: Double? {
        let s = IntradayEngine.sessions(indexBars)
        return s.dropLast().last?.lastClose
    }

    var openingPattern: OpeningPattern? {
        ReportBuilder.openingPattern(indexToday: indexSessionToday, indexPrevClose: indexPrevClose)
    }

    var reportMarkdown: String {
        ReportBuilder.markdown(
            dateKey: analyses.first?.sessionDate ?? todayKey,
            mood: mood, pattern: openingPattern, latest: latest, previous: previous,
            analyses: analyses, sector: sectorReport,
            journal: journal[analyses.first?.sessionDate ?? todayKey],
            dayTrade: dayTradePicks, swing: swingPicks)
    }

    func name(for code: String) -> String {
        liveQuotes[code]?.name ?? marketQuotes[code]?.name ?? latest?.quote(for: code)?.name
            ?? otcLatest?.quote(for: code)?.name ?? code
    }

    /// 上櫃判斷：在上櫃清單內；清單未載入時退回「不在上市清單」
    private func isOTC(_ code: String) -> Bool {
        if otcCodeSet.contains(code) { return true }
        guard otcCodeSet.isEmpty, let latest else { return false }
        return latest.quote(for: code) == nil
    }

    /// 全市場普通股代號（上市、上櫃）
    var marketUniverse: (tse: [String], otc: [String]) {
        let tse = (latest?.quotes ?? []).filter(\.isCommonStock).map(\.code)
        let otc = (otcLatest?.quotes ?? []).filter(\.isCommonStock).map(\.code)
        return (tse, otc)
    }

    // MARK: 生命週期

    func bootstrap() async {
        guard !bootstrapped else { return }
        bootstrapped = true
        // 作為單元測試宿主時不抓資料，避免與測試本身同時打 API 觸發限流
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            AppLogger.store.info("偵測到 XCTest 宿主環境，略過自動載入")
            return
        }
        requestNotificationPermission()
        startTimer()
        await refreshAll()
    }

    func refreshAll() async {
        await loadDaily()
        await loadUSIndices()
        await refreshLive()
        Task { await self.scanFullMarket() }
        await refreshIntraday()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.onTick()
            }
        }
    }

    /// 每 30 秒：更新時間、檢查階段切換；盤中時段每 30 秒更新報價、每 60 秒更新 5 分 K
    private func onTick() async {
        tick += 1
        now = Date()
        checkStageChange()
        guard TaipeiClock.isPollingWindow(now) else { return }
        await refreshLive()
        let minute = TaipeiClock.minuteOfDay(now)
        let scanDue = lastMarketScan.map { now.timeIntervalSince($0) >= scanInterval } ?? true
        if scanDue, !isScanningMarket, minute >= TaipeiClock.hm(9, 0), minute <= TaipeiClock.hm(13, 35) {
            Task { await self.scanFullMarket() }
        }
        if tick % 2 == 0 { await refreshIntraday() }
    }

    // MARK: 盤後資料 / 推薦

    func loadDaily() async {
        isLoadingDaily = true
        defer { isLoadingDaily = false }
        do {
            async let industryTask = twse.industryMap()
            async let otcTask = twse.otcSnapshot()
            let snaps = try await twse.recentSnapshots(count: 2)
            industries = await industryTask
            otcLatest = await otcTask
            if otcLatest == nil { report("上櫃股票清單取得失敗，族群掃描暫時只涵蓋上市股") }
            latest = snaps.first
            previous = snaps.dropFirst().first
            guard let latest else { return }
            preMarketItems = PreMarketEngine.scan(latest: latest, previous: previous, industries: industries)
            recomputeDayTradePicks()
            AppLogger.store.info("盤後資料載入完成：\(latest.dateKey, privacy: .public)，\(latest.quotes.count) 檔")
            await loadSwingPicks(latest: latest)
        } catch {
            report("盤後資料載入失敗：\(error.localizedDescription)")
        }
    }

    private func loadSwingPicks(latest: DailySnapshot) async {
        let candidates = RecommendationEngine.swingPreselect(latest: latest, previous: previous)
        var daily: [String: [Bar]] = [:]
        for q in candidates {
            do {
                let bars = try await yahoo.bars(symbol: YahooService.symbol(for: q.code, isOTC: false),
                                                interval: "1d", range: "3mo")
                // 只用到最新收盤日為止的日 K，避免混入今日盤中未完成的 K 棒
                daily[q.code] = bars.filter { TaipeiClock.dateKey($0.time) <= latest.dateKey }
            } catch {
                AppLogger.network.error("日 K 取得失敗 \(q.code, privacy: .public)：\(error.localizedDescription, privacy: .public)")
            }
        }
        swingPicks = RecommendationEngine.swingPicks(candidates: candidates, dailyBars: daily, industries: industries)
    }

    func loadUSIndices() async {
        var result: [IndexChange] = []
        for item in YahooService.usIndices {
            do {
                result.append(try await yahoo.indexChange(symbol: item.symbol, name: item.name))
            } catch {
                AppLogger.network.error("美股指數 \(item.symbol, privacy: .public) 取得失敗")
            }
        }
        usIndices = result
        recomputeDayTradePicks()
        if result.isEmpty { report("美股指數取得失敗，請稍後重試") }
    }

    // MARK: 盤中

    /// MIS 即時報價：成交金額前 120 大 + 聚焦清單
    func refreshLive() async {
        // 全市場掃描進行中時暫停，避免同時對 MIS 發請求而被限流（掃描本身已涵蓋這些股票）
        guard !isScanningMarket else { return }
        let liquid = (latest?.quotes ?? [])
            .filter(\.isCommonStock)
            .sorted { $0.tradeValue > $1.tradeValue }
            .prefix(120)
            .map(\.code)
        let focus = focusCodes
        let tse = Array(Set(liquid + focus.filter { !isOTC($0) }))
        let otc = focus.filter { isOTC($0) }
        let quotes = await mis.quotes(tseCodes: tse, otcCodes: otc)
        if !quotes.isEmpty {
            liveQuotes = quotes
            lastLiveUpdate = Date()
        }
        if let idx = await mis.indexQuote() { indexQuote = idx }
        updateSectorReport()
    }

    /// 全市場（上市＋上櫃普通股）即時報價掃描，供第 7 步族群分析使用
    func scanFullMarket() async {
        guard !isScanningMarket else { return }
        let universe = marketUniverse
        guard !universe.tse.isEmpty || !universe.otc.isEmpty else { return }
        isScanningMarket = true
        defer { isScanningMarket = false }
        let started = Date()
        let quotes = await mis.quotes(tseCodes: universe.tse, otcCodes: universe.otc,
                                      batchSize: scanBatchSize, pause: scanPause)
        guard !quotes.isEmpty else {
            report("全市場掃描失敗（MIS 暫時限流或無回應），族群分析暫用上一輪結果與熱門股")
            return
        }
        // 跨日清空；同日則保留上一輪結果，失敗批次的股票不會從排名消失
        let sameDay = lastMarketScan.map { TaipeiClock.dateKey($0) == TaipeiClock.dateKey(Date()) } ?? false
        marketQuotes = (sameDay ? marketQuotes : [:]).merging(quotes) { _, new in new }
        let expected = universe.tse.count + universe.otc.count
        if quotes.count < expected * 8 / 10 {
            report("全市場掃描只取得 \(quotes.count)/\(expected) 檔（MIS 限流），未取得的沿用上一輪報價")
        }
        lastMarketScan = Date()
        updateSectorReport()
        AppLogger.store.info("全市場掃描完成：\(quotes.count) 檔，耗時 \(Int(Date().timeIntervalSince(started))) 秒")
    }

    private func updateSectorReport() {
        let merged = SectorEngine.merge(market: marketQuotes, live: liveQuotes)
        sectorReport = SectorEngine.analyze(quotes: Array(merged.values), industries: industries)
    }

    /// Yahoo 5 分 K：聚焦清單 + 加權指數，並重新計算所有分析
    func refreshIntraday() async {
        guard !isLoadingIntraday else { return }
        isLoadingIntraday = true
        defer { isLoadingIntraday = false }

        if let bars = try? await yahoo.bars(symbol: YahooService.taiexSymbol, interval: "5m", range: "5d") {
            indexBars = bars
        }
        let codes = focusCodes
        let otcFlags = Dictionary(uniqueKeysWithValues: codes.map { ($0, isOTC($0)) })
        let yahoo = self.yahoo
        // 以 4 檔為一組並行抓取，避免對來源造成負擔
        var fetched: [String: [Bar]] = [:]
        for chunk in stride(from: 0, to: codes.count, by: 4).map({ Array(codes[$0..<min($0 + 4, codes.count)]) }) {
            await withTaskGroup(of: (String, [Bar]?).self) { group in
                for code in chunk {
                    group.addTask {
                        let symbol = YahooService.symbol(for: code, isOTC: otcFlags[code] ?? false)
                        return (code, try? await yahoo.bars(symbol: symbol, interval: "5m", range: "5d"))
                    }
                }
                for await (code, bars) in group {
                    if let bars { fetched[code] = bars }
                }
            }
        }
        seriesByCode.merge(fetched) { _, new in new }
        recomputeAnalyses()
        lastIntradayUpdate = Date()
    }

    func recomputeAnalyses() {
        let current = Date()
        analyses = focusCodes.compactMap { code in
            guard let bars = seriesByCode[code] else { return nil }
            return IntradayEngine.analyze(
                code: code, name: name(for: code), industry: industries[code] ?? "未分類",
                stockBars: bars, indexBars: indexBars, now: current,
                livePreviousClose: nil)
        }
        .sorted { ($0.verdict.rank, -($0.currentPercent ?? 0)) < ($1.verdict.rank, -($1.currentPercent ?? 0)) }
    }

    func analysis(for code: String) -> StockAnalysis? {
        analyses.first { $0.code == code }
    }

    // MARK: 自選

    func addToWatchlist(_ raw: String) {
        let codes = raw.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
        let updated = watchlist + codes.filter { !watchlist.contains($0) }
        guard updated != watchlist else { return }
        watchlist = updated
        persistence.save(watchlist, name: "watchlist")
        Task { await refreshIntraday() }
    }

    func removeFromWatchlist(_ code: String) {
        watchlist.removeAll { $0 == code }
        persistence.save(watchlist, name: "watchlist")
        recomputeAnalyses()
    }

    // MARK: 持倉

    func openPosition(from a: StockAnalysis, side: PositionSide) {
        guard let entry = a.last else { return }
        let stop = side == .long ? (a.stopLoss ?? entry * 0.98) : (a.bar930?.high ?? entry * 1.02)
        let target = side == .long ? (a.target ?? entry * 1.02) : (a.bar930?.low ?? entry * 0.98)
        let position = Position(code: a.code, name: a.name, side: side, entryPrice: entry,
                                stopLoss: stop, target: target, entryTime: Date())
        positions.append(position)
        savePositions()
    }

    func addPosition(_ position: Position) {
        positions.append(position)
        savePositions()
    }

    func closePosition(_ id: UUID, at price: Double) {
        guard let i = positions.firstIndex(where: { $0.id == id }) else { return }
        positions[i].exitPrice = price
        savePositions()
    }

    func deletePosition(_ id: UUID) {
        positions.removeAll { $0.id == id }
        savePositions()
    }

    func lastPrice(for code: String) -> Double? {
        liveQuotes[code]?.last ?? marketQuotes[code]?.last ?? seriesByCode[code]?.last?.close
    }

    func positionAdvice(_ p: Position) -> String {
        guard let last = lastPrice(for: p.code) else { return "等待報價…" }
        let a = analysis(for: p.code)
        return IntradayEngine.positionAdvice(p, last: last, vwap: a?.vwap, recentBars: Array((a?.todayBars ?? []).suffix(6)))
    }

    private func savePositions() {
        persistence.save(positions, name: "positions_\(TaipeiClock.dateKey(Date()))")
    }

    // MARK: 復盤

    func journalEntry(for key: String) -> JournalEntry {
        journal[key] ?? JournalEntry(dateKey: key)
    }

    func saveJournal(_ entry: JournalEntry) {
        var e = entry
        e.updatedAt = Date()
        journal[entry.dateKey] = e
        persistence.save(journal, name: "journal")
    }

    /// 將報告存成 Markdown 檔，回傳檔案位置
    func exportReport() -> URL? {
        let url = persistence.dataDirectory.appendingPathComponent("report_\(todayKey).md")
        do {
            try reportMarkdown.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            report("報告輸出失敗：\(error.localizedDescription)")
            return nil
        }
    }

    // MARK: 其他

    // MARK: 第 0 步：台指期夜盤

    private static func nightFuturesFileName(_ date: Date) -> String {
        "nightfutures_\(TaipeiClock.dateKey(date))"
    }

    private static func plainNumber(_ value: Double) -> String {
        value == value.rounded() ? String(format: "%.0f", value) : String(value)
    }

    /// 按下「執行」：驗證並套用夜盤數字，連動更新情緒底色、當沖推薦與報告。
    /// 草稿為空白時視為未輸入，回到原本的輸出。
    func applyNightFutures() {
        let draft = nightFuturesDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.isEmpty else {
            clearNightFutures()
            return
        }
        switch PreMarketEngine.nightFuturesPercent(text: draft, mode: nightFuturesMode,
                                                   referenceText: nightFuturesReferenceDraft) {
        case .failure(let error):
            nightFuturesStatus = "❌ " + (error.errorDescription ?? "輸入有誤")
            AppLogger.store.error("夜盤輸入無效：\(draft, privacy: .public)")
        case .success(let result):
            let before = mood.tone
            let input = NightFuturesInput(mode: nightFuturesMode, value: result.value, reference: result.reference,
                                          percent: result.percent, appliedAt: Date())
            appliedNightFutures = input
            persistence.save(input, name: Self.nightFuturesFileName(Date()))
            recomputeDayTradePicks()
            let after = mood.tone
            nightFuturesStatus = "✅ 已套用 \(input.summary)；情緒底色 \(before.rawValue) → \(after.rawValue)"
            AppLogger.store.info("套用夜盤 \(input.percent)%，情緒 \(after.rawValue, privacy: .public)")
        }
    }

    /// 清除夜盤數字，所有輸出回到未輸入時的狀態
    func clearNightFutures() {
        appliedNightFutures = nil
        nightFuturesDraft = ""
        persistence.save(Optional<NightFuturesInput>.none, name: Self.nightFuturesFileName(Date()))
        recomputeDayTradePicks()
        nightFuturesStatus = "未輸入台指期夜盤，維持原本的輸出（只看美股）。"
    }

    /// 當沖推薦檔數受情緒底色影響（偏空時只推 2 檔），夜盤或美股變動後需重算
    private func recomputeDayTradePicks() {
        guard let latest else { return }
        dayTradePicks = RecommendationEngine.dayTradePicks(latest: latest, previous: previous,
                                                           industries: industries, mood: mood.tone)
    }

    func dismissMessage(_ message: String) {
        messages.removeAll { $0 == message }
    }

    private func report(_ message: String) {
        AppLogger.store.error("\(message, privacy: .public)")
        if !messages.contains(message) { messages.append(message) }
    }

    private func requestNotificationPermission() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error { AppLogger.store.error("通知授權失敗：\(error.localizedDescription, privacy: .public)") }
            AppLogger.store.info("通知授權：\(granted)")
        }
    }

    /// 階段切換時發出通知
    private func checkStageChange() {
        let stage = currentStage
        defer { lastStage = stage }
        guard notificationsEnabled, let stage, stage != lastStage, lastStage != nil || stage == .premarket else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(stage.rawValue). \(stage.timeLabel) \(stage.title)"
        content.body = stage.note
        content.sound = .default
        let request = UNNotificationRequest(identifier: "stage-\(stage.rawValue)-\(todayKey)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
