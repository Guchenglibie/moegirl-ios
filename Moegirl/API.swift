import Foundation

struct SearchResult: Identifiable, Hashable {
    let title: String
    var extract: String = ""
    var id: String { title }
}

enum MoegirlAPI {
    static let base = "https://mzh.moegirl.org.cn"
    static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 MoegirlReader/1.0"

    private static func get(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 30
        let (data, _) = try await URLSession.shared.data(for: req)
        return data
    }

    private static func apiURL(_ params: [String: String]) -> URL {
        var c = URLComponents(string: base + "/api.php")!
        c.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    /// opensearch：输入联想 + 搜索结果标题
    static func search(_ keyword: String, limit: Int = 30) async throws -> [String] {
        let url = apiURL(["action": "opensearch", "search": keyword,
                          "limit": String(limit), "namespace": "0", "format": "json"])
        let data = try await get(url)
        // 返回 [关键词, [标题...], [摘要...], [链接...]]
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [Any],
              arr.count >= 2, let titles = arr[1] as? [String] else { return [] }
        return titles
    }

    /// extracts：批量取条目首段摘要
    static func extracts(for titles: [String]) async -> [String: String] {
        guard !titles.isEmpty else { return [:] }
        let url = apiURL(["action": "query", "prop": "extracts", "exintro": "1",
                          "explaintext": "1", "exlimit": "max",
                          "titles": titles.joined(separator: "|"), "format": "json"])
        guard let data = try? await get(url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let query = obj["query"] as? [String: Any],
              let pages = query["pages"] as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (_, v) in pages {
            guard let page = v as? [String: Any],
                  let title = page["title"] as? String,
                  let extract = page["extract"] as? String else { continue }
            out[title] = extract.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return out
    }

    /// random：随机条目（必须 POST，GET 会被 CDN 缓存 30 天导致每次结果相同）
    static func random(limit: Int = 10) async throws -> [String] {
        var req = URLRequest(url: URL(string: base + "/api.php")!)
        req.httpMethod = "POST"
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "action=query&list=random&rnnamespace=0&rnlimit=\(limit)&format=json"
            .data(using: .utf8)
        req.timeoutInterval = 30
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let query = obj["query"] as? [String: Any],
              let items = query["random"] as? [[String: Any]] else { return [] }
        return items.compactMap { $0["title"] as? String }
    }

    /// 条目移动版 HTML
    static func articleHTML(title: String) async throws -> String {
        let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
        let url = URL(string: base + "/" + encoded)!
        let data = try await get(url)
        return String(decoding: data, as: UTF8.self)
    }
}
