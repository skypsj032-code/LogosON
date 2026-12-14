import Foundation

enum SearchHistory {
    static let storageKey = "video_search_history"
    private static let limit = 12

    static func load() -> [String] {
        if let raw = UserDefaults.standard.string(forKey: storageKey),
           let data = raw.data(using: .utf8),
           let entries = try? JSONDecoder().decode([String].self, from: data)
        {
            return entries
        }
        let legacy = UserDefaults.standard.stringArray(forKey: "recentSearches") ?? []
        if !legacy.isEmpty { save(legacy) }
        return legacy
    }

    static func save(_ entries: [String]) {
        guard let data = try? JSONEncoder().encode(entries),
              let raw = String(data: data, encoding: .utf8)
        else { return }
        UserDefaults.standard.set(raw, forKey: storageKey)
    }

    static func remember(_ query: String, in entries: inout [String]) {
        let display = VideoSearch.clean(query)
        guard !display.isEmpty else { return }
        remove(display, from: &entries)
        entries.insert(display, at: 0)
        if entries.count > limit { entries.removeLast(entries.count - limit) }
        save(entries)
    }

    static func remove(_ query: String, from entries: inout [String]) {
        let folded = ChurchFeed.fold(query)
        entries.removeAll { ChurchFeed.fold($0) == folded }
        save(entries)
    }

    static func clear() {
        save([])
    }
}

enum VideoSearch {
    static func clean(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}