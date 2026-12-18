import Foundation

/// 簡單的非同步 HTTP 用戶端，包含逾時、重試與日誌
struct HTTPClient {
    var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    /// 一般瀏覽器 UA，避免部分公開 API 拒絕無 UA 的請求（不含任何個人資訊）
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 13_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Safari/605.1.15"

    /// - Parameter timeout: 單次請求逾時秒數；nil 使用 session 預設（20 秒）
    func get(_ urlString: String, headers: [String: String] = [:], retries: Int = 1,
             timeout: TimeInterval? = nil) async throws -> Data {
        guard let url = URL(string: urlString) else { throw AppError.badURL(urlString) }
        var request = URLRequest(url: url)
        if let timeout { request.timeoutInterval = timeout }
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }

        var lastError: Error = AppError.network("未知錯誤")
        for attempt in 0...retries {
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw AppError.network("非 HTTP 回應")
                }
                guard (200..<300).contains(http.statusCode) else {
                    throw AppError.httpStatus(http.statusCode, url.host ?? urlString)
                }
                AppLogger.network.debug("GET \(url.host ?? "", privacy: .public)\(url.path, privacy: .public) → \(data.count) bytes")
                return data
            } catch {
                lastError = error
                AppLogger.network.error("GET 失敗（第 \(attempt + 1) 次）\(urlString, privacy: .public)：\(error.localizedDescription, privacy: .public)")
                if attempt < retries {
                    try? await Task.sleep(nanoseconds: 800_000_000)
                }
            }
        }
        throw lastError
    }

    func getJSON(_ urlString: String, headers: [String: String] = [:]) async throws -> Any {
        let data = try await get(urlString, headers: headers)
        do {
            return try JSONSerialization.jsonObject(with: data)
        } catch {
            throw AppError.decoding("\(urlString)：\(error.localizedDescription)")
        }
    }
}
