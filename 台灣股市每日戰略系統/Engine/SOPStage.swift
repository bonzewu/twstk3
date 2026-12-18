import SwiftUI

/// 開盤 SOP 的階段：第 0 步（台指期夜盤）＋規格書與流程圖的十個步驟
enum SOPStage: Int, CaseIterable, Identifiable, Hashable {
    case nightFutures = 0, premarket, firstTick, firstWave, pullback, bar930, finalCheck, sector, afterTen, review, mantra

    var id: Int { rawValue }

    /// 階段開始與結束（分鐘數，台北時間）；第 10 步無固定時間
    var window: ClosedRange<Int>? {
        let hm = TaipeiClock.hm
        switch self {
        case .nightFutures: return hm(8, 0)...hm(8, 29)
        case .premarket: return hm(8, 30)...hm(8, 59)
        case .firstTick: return hm(9, 0)...hm(9, 4)
        case .firstWave: return hm(9, 5)...hm(9, 14)
        case .pullback: return hm(9, 15)...hm(9, 29)
        case .bar930: return hm(9, 30)...hm(9, 34)
        case .finalCheck: return hm(9, 35)...hm(9, 39)
        case .sector: return hm(9, 40)...hm(9, 59)
        case .afterTen: return hm(10, 0)...hm(13, 29)
        case .review: return hm(13, 30)...hm(14, 0)
        case .mantra: return nil
        }
    }

    var timeLabel: String {
        switch self {
        case .nightFutures: return "8:30 前"
        case .premarket: return "8:30–9:00"
        case .firstTick: return "9:00–9:05"
        case .firstWave: return "9:05–9:15"
        case .pullback: return "9:15–9:30"
        case .bar930: return "9:30–9:35"
        case .finalCheck: return "9:35–9:40"
        case .sector: return "9:40–10:00"
        case .afterTen: return "10:00 之後"
        case .review: return "13:30–14:00"
        case .mantra: return "明天開盤前"
        }
    }

    var title: String {
        switch self {
        case .nightFutures: return "輸入台指期夜盤，按執行"
        case .premarket: return "先標記，不要先預測"
        case .firstTick: return "只看第一盤，不動手"
        case .firstWave: return "等第一波，這 10 分鐘不要下單"
        case .pullback: return "等一次拉回，這是今天第一個真訊號"
        case .bar930: return "等那根五分鐘 K 棒表態"
        case .finalCheck: return "進場前最後檢查，三關少一關都不行"
        case .sector: return "看族群，決定抱還是跑"
        case .afterTen: return "只做兩件事"
        case .review: return "五分鐘復盤"
        case .mantra: return "明天開盤前默念一次"
        }
    }

    var checklist: [String] {
        switch self {
        case .nightFutures:
            return ["手動輸入台指期夜盤：漲跌幅、漲跌點數或收盤點位",
                    "按「執行」後連動更新情緒底色、當沖推薦檔數與每日報告",
                    "沒輸入就維持原本的輸出（只看美股）"]
        case .premarket:
            return ["掃昨天漲幅前 20 名，標三件事：",
                    "昨天漲停 → 隔日沖候選",
                    "漲 5%+ 留上影線 → 昨天有人倒貨",
                    "成交量多一倍 → 昨天有大人",
                    "8:45 看兩樣：台指期夜盤、美股昨晚收盤",
                    "8:50 看昨天 9:30 是長紅還是長黑"]
        case .firstTick:
            return ["開盤前五分鐘很亂，手不要碰下單",
                    "看開盤第一筆成交價和量，跟昨天比較",
                    "開高超過 3%：標「今天有人顧」",
                    "開平或開低：標「今天沒人理」"]
        case .firstWave:
            return ["看哪幾檔衝上去，量有沒有跟上",
                    "衝上去但量縮：先打星號等拉回",
                    "量也放大：放進「等一下看拉回」"]
        case .pullback:
            return ["找「漲 4% 以上、拉回剩 1%–2%」的股票",
                    "看拉回的量：量縮留、量放大刪",
                    "跟大盤一起看：自己強留、跟風漲刪",
                    "沒破開盤低點：拉回健康，破了就刪"]
        case .bar930:
            return ["做多：長紅 + 量 1.5 倍，等拉回再進",
                    "做空：長黑 + 摜破開盤低點，等反彈",
                    "沒訊號：K 棒很短，直接跳過"]
        case .finalCheck:
            return ["前 30 分鐘量 > 昨天總量 40%",
                    "是自己強還是跟風漲",
                    "拉回量有沒有縮"]
        case .sector:
            return ["同族群大漲 → 可抱到 10:30",
                    "散戶盤 → 有賺就跑"]
        case .afterTen:
            return ["守均價線，跌破就出",
                    "沒進場 → 不做"]
        case .review:
            return ["拉回量？", "9:30 那根 K？", "族群性？"]
        case .mantra:
            return [SOPStage.mantraText]
        }
    }

    /// 右側便利貼提示
    var note: String {
        switch self {
        case .nightFutures: return "不是預測方向，是知道今天開盤的情緒底色"
        case .premarket: return "不是買，而是知道今天誰可能被倒、被抬"
        case .firstTick: return "先打分數，心裡有底"
        case .firstWave: return "情緒單時間，不急著進"
        case .pullback: return "拉回測試，不破低點才值得留"
        case .bar930: return "等表態完再決定"
        case .finalCheck: return "符合條件才進場"
        case .sector: return "族群效應才抱得住"
        case .afterTen: return "當沖不是天天做，是天天等"
        case .review: return "復盤是為了明天少犯一個錯"
        case .mantra: return "沒有神單，只有反覆執行"
        }
    }

    var color: Color {
        switch self {
        case .nightFutures: return .gray
        case .premarket: return .blue
        case .firstTick: return .green
        case .firstWave: return .orange
        case .pullback: return .purple
        case .bar930: return .teal
        case .finalCheck: return .mint
        case .sector: return .pink
        case .afterTen: return .green
        case .review: return .indigo
        case .mantra: return .orange
        }
    }

    /// 是否允許下單（用於畫面上的「手不要碰滑鼠」警示）
    var allowsEntry: Bool { self == .finalCheck }

    static let mantraText = "9:05 前不動手・9:15 看拉回量・9:30 等 K 棒表態・9:40 才進場・破了開盤低點就刪自選"

    /// 依時間判斷目前所在階段；非交易時段回傳 nil
    static func current(at date: Date) -> SOPStage? {
        guard TaipeiClock.isWeekday(date) else { return nil }
        let minute = TaipeiClock.minuteOfDay(date)
        return SOPStage.allCases.first { $0.window?.contains(minute) ?? false }
    }
}
