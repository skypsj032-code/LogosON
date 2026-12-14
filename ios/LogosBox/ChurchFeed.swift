import Foundation

enum ChurchFeed {
    struct Video: Identifiable {
        var id: URL { url }
        let title: String
        let date: String
        let url: URL
    }

    private struct Row: Decodable {
        let title: String?
        let date: String?
        let url: String?
    }

    private struct Live: Decodable {
        let liveflag: String?
        let url: String?
    }

    static func fold(_ text: String) -> String {
        text.filter { !$0.isWhitespace }.lowercased()
    }

    static func videos(matching term: String) async throws -> [Video] {
        let compact = fold(term)
        var rows = try await Self.rows(category: term.isEmpty ? "B139" : "S000", term: term)
        // ponytail: Use a second title lookup for unspaced input; full archive indexing can follow.
        if compact.count > 1 {
            let middle = compact.index(compact.startIndex, offsetBy: compact.count / 2)
            let anchor = compact[middle]
            if anchor.isLetter || anchor.isNumber {
                let extra = try? await Self.rows(category: "S000", term: String(anchor))
                rows.append(contentsOf: (extra ?? []).filter { fold($0.title ?? "").contains(compact) })
            }
        }
        var seen = Set<URL>()
        return rows.compactMap { row in
            guard let title = row.title, !title.isEmpty, let url = secureURL(row.url),
                  seen.insert(url).inserted else { return nil }
            return Video(title: title, date: row.date ?? "", url: url)
        }
    }

    private static func rows(category: String, term: String) async throws -> [Row] {
        try await fetch("tv_list.php", [
            URLQueryItem(name: "mt", value: ""),
            URLQueryItem(name: "pg", value: "1"),
            URLQueryItem(name: "key", value: category),
            URLQueryItem(name: "sw", value: term),
            URLQueryItem(name: "list_qty", value: "50"),
        ])
    }

    static func liveStream() async throws -> URL? {
        let live: Live = try await fetch("liveurl.php", [URLQueryItem(name: "userid", value: "")])
        return live.liveflag == "Y" ? secureURL(live.url) : nil
    }

    static let trendsEndpoint = "https://logosbox-search-trends.search-trends.workers.dev/v1/trends"

    private struct TrendsPayload: Decodable {
        let terms: [String]
    }

    static func searchTrends() async throws -> [String] {
        guard let endpoint = URL(string: trendsEndpoint),
              endpoint.scheme == "https",
              endpoint.path == "/v1/trends",
              endpoint.host != nil
        else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(
            for: URLRequest(url: endpoint, timeoutInterval: 8)
        )
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let terms = try JSONDecoder().decode(TrendsPayload.self, from: data).terms
        return terms.filter { term in
            let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
            return (2 ... 36).contains(trimmed.count)
        }.prefix(10).map(\.self)
    }

    private static func secureURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), url.scheme?.lowercased() == "https",
              url.host != nil, url.user == nil, url.password == nil else { return nil }
        return url
    }

    private static func fetch<T: Decodable>(_ file: String, _ query: [URLQueryItem]) async throws -> T {
        var request = URLComponents()
        request.scheme = "https"
        request.host = "app.yonsei.or.kr"
        request.path = "/pro/" + file
        request.queryItems = query
        guard let url = request.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.url?.scheme == "https" else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
