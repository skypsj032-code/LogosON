import Foundation

enum ChurchFeed {
    static let pageSize = 50

    struct Video: Identifiable, Hashable {
        var id: URL { url }
        let title: String
        let date: String
        let url: URL
        var thumbnail: URL? = nil
        var seq: String = ""

        /// Matches the Android resume key shape (id when the server gives one, else url|date).
        var resumeKey: String { seq.isEmpty ? "url:\(url.absoluteString)|\(date)" : "id:logos:\(seq)" }
    }

    struct Board: Identifiable, Hashable {
        let key: String
        let title: String
        let icon: String
        var id: String { key }
    }

    /// tv_list.php boards, same keys and names as Android.
    static let boards: [Board] = [
        Board(key: "B139", title: "예배", icon: "building.columns"),
        Board(key: "B140", title: "찬양", icon: "music.note"),
        Board(key: "B141", title: "뉴스", icon: "newspaper"),
        Board(key: "B142", title: "문화·행사", icon: "theatermasks"),
        Board(key: "B143", title: "기획·특집", icon: "film"),
        Board(key: "B144", title: "어린이", icon: "face.smiling"),
    ]

    /// seq arrives as a number; accept a string too.
    private struct Flex: Decodable {
        let value: String
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Int.self) {
                value = String(number)
            } else if let text = try? container.decode(String.self) {
                value = text
            } else {
                value = ""
            }
        }
    }

    private struct Row: Decodable {
        let title: String?
        let date: String?
        let url: String?
        let thumbnail: String?
        let seq: Flex?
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
        return videos(from: rows)
    }

    /// One page of a board, like Android CategoryBrowser / SermonSources (tv_list.php?mt=&pg=&key=&list_qty=).
    static func page(board: String, number: Int, size: Int = pageSize) async throws -> [Video] {
        let rows: [Row] = try await fetch("tv_list.php", [
            URLQueryItem(name: "mt", value: ""),
            URLQueryItem(name: "pg", value: String(number)),
            URLQueryItem(name: "key", value: board),
            URLQueryItem(name: "list_qty", value: String(size)),
        ])
        return videos(from: rows)
    }

    private static func videos(from rows: [Row]) -> [Video] {
        var seen = Set<URL>()
        return rows.compactMap { row in
            guard let title = row.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
                  let url = secureURL(row.url), seen.insert(url).inserted else { return nil }
            return Video(title: title, date: row.date ?? "", url: url,
                         thumbnail: secureURL(row.thumbnail), seq: row.seq?.value ?? "")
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
        return live.liveflag?.uppercased() == "Y" ? secureURL(live.url) : nil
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
        var urlRequest = URLRequest(url: url, timeoutInterval: 12)
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.url?.scheme == "https" else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
