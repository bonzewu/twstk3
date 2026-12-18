import Foundation

/// 以 JSON 檔存放於 Application Support 的簡易儲存層
final class PersistenceStore: @unchecked Sendable {
    private let baseURL: URL
    private let cacheURL: URL
    private let lock = NSLock()

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init(directoryName: String = "TWStockStrategy", baseDirectory: URL? = nil) {
        let root = baseDirectory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        baseURL = root.appendingPathComponent(directoryName, isDirectory: true)
        cacheURL = baseURL.appendingPathComponent("cache", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: cacheURL, withIntermediateDirectories: true)
        } catch {
            AppLogger.persistence.error("建立資料夾失敗：\(error.localizedDescription, privacy: .public)")
        }
    }

    var dataDirectory: URL { baseURL }

    // MARK: 一般資料

    func load<T: Decodable>(_ type: T.Type = T.self, name: String) -> T? {
        read(url: baseURL.appendingPathComponent("\(name).json"))
    }

    func save<T: Encodable>(_ value: T, name: String) {
        write(value, url: baseURL.appendingPathComponent("\(name).json"))
    }

    // MARK: 快取

    func loadCache<T: Decodable>(name: String) -> T? {
        read(url: cacheURL.appendingPathComponent("\(name).json"))
    }

    func saveCache<T: Encodable>(_ value: T, name: String) {
        write(value, url: cacheURL.appendingPathComponent("\(name).json"))
    }

    /// 取得某前綴最新（檔名排序最大）的快取
    func loadLatestCache<T: Decodable>(prefix: String) -> T? {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: cacheURL.path)) ?? []
        guard let latest = files.filter({ $0.hasPrefix(prefix) }).sorted().last else { return nil }
        return read(url: cacheURL.appendingPathComponent(latest))
    }

    // MARK: 私有

    private func read<T: Decodable>(url: URL) -> T? {
        lock.lock(); defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try decoder.decode(T.self, from: data)
        } catch {
            AppLogger.persistence.error("讀取 \(url.lastPathComponent, privacy: .public) 失敗：\(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func write<T: Encodable>(_ value: T, url: URL) {
        lock.lock(); defer { lock.unlock() }
        do {
            let data = try encoder.encode(value)
            try data.write(to: url, options: .atomic)
        } catch {
            AppLogger.persistence.error("寫入 \(url.lastPathComponent, privacy: .public) 失敗：\(error.localizedDescription, privacy: .public)")
        }
    }
}
