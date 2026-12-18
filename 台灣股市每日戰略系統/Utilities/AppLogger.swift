import Foundation
import os

/// 統一的日誌記錄器，可於「主控台.app」以 subsystem 過濾
enum AppLogger {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.bonzewu.TWStockStrategy"

    static let network = Logger(subsystem: subsystem, category: "network")
    static let engine = Logger(subsystem: subsystem, category: "engine")
    static let store = Logger(subsystem: subsystem, category: "store")
    static let persistence = Logger(subsystem: subsystem, category: "persistence")
}

/// App 內可顯示給使用者的錯誤
enum AppError: LocalizedError {
    case badURL(String)
    case httpStatus(Int, String)
    case decoding(String)
    case noData(String)
    case network(String)
    case throttled(String)

    var errorDescription: String? {
        switch self {
        case .badURL(let url): return "網址格式錯誤：\(url)"
        case .httpStatus(let code, let url): return "伺服器回應 \(code)：\(url)"
        case .decoding(let detail): return "資料解析失敗：\(detail)"
        case .noData(let detail): return "查無資料：\(detail)"
        case .network(let detail): return "網路錯誤：\(detail)"
        case .throttled(let source): return "\(source) 暫時限流（回傳空白），稍後再試"
        }
    }
}
