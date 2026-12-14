import SwiftUI

/// Same title-keyword topics as Android SermonTopics (suggestions, not official tags).
enum SermonTopics {
    static let topics: [(label: String, words: [String])] = [
        ("기도", ["기도", "간구", "중보"]),
        ("믿음", ["믿음", "믿는", "믿으", "신앙"]),
        ("회개", ["회개", "죄사함", "죄 사함", "회심"]),
        ("성령", ["성령", "성신", "방언"]),
        ("영적생활", ["영적", "신앙생활", "신앙 생활", "영혼"]),
        ("가정", ["가정", "가족", "부부", "결혼", "자녀"]),
        ("고난·부활", ["고난", "부활", "수난", "십자가"]),
        ("관계", ["관계", "이웃", "화목", "용서"]),
        ("말세", ["말세", "재림", "심판", "종말"]),
        ("문제해결·질병치료", ["문제 해결", "문제해결", "질병", "치료", "치유", "병 고침", "병고침"]),
        ("비전", ["비전", "소망", "꿈"]),
        ("예수", ["예수", "그리스도", "보혈"]),
        ("은혜", ["은혜", "은총"]),
        ("예물", ["예물", "헌금", "십일조"]),
        ("전도", ["전도", "복음 전파", "복음전파", "영혼 구원", "영혼구원"]),
        ("직분", ["직분", "직임", "사명"]),
        ("축복", ["축복", "복받", "복 받", "복된", "복을"]),
        ("회복", ["회복", "되찾"]),
        ("강해설교", ["강해"]),
    ]

    static var labels: [String] { topics.map { $0.label } }

    private static let prayer = try? NSRegularExpression(
        pattern: "(?<![가-힣A-Za-z0-9])기도|(?:금요|새벽|철야|중보|통성|합심|주일)기도")
    private static let praiseTitle = try? NSRegularExpression(
        pattern: "^\\s*[\\[(]\\s*(?:주(?:일)?\\s*5(?:부)?\\s*예배|주(?:일)?\\s*[1-5](?:부)?\\s*예배\\s*찬양|금요\\s*찬양|찬양|예배\\s*찬양|찬양대|찬송|특송|성가대)\\s*[\\])]")

    static func matches(_ topic: String, _ title: String) -> Bool {
        if topic.isEmpty { return true }
        guard !title.isEmpty, let entry = topics.first(where: { $0.label == topic }) else { return false }
        let text = title.lowercased()
        for word in entry.words {
            if entry.label == "기도", word == "기도" {
                if found(prayer, text) { return true }
            } else if text.contains(word) {
                return true
            }
        }
        return false
    }

    static func isPraise(_ title: String) -> Bool { found(praiseTitle, title) }

    static func year(of date: String) -> Int { Int(date.prefix(4)) ?? 0 }

    private static func found(_ expression: NSRegularExpression?, _ text: String) -> Bool {
        guard let expression else { return false }
        return expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}

/// Per-VOD resume positions. Same 15 s edge rule as Android SermonResumePolicy.
enum ResumeStore {
    private static let storageKey = "resume_positions_v1"
    private static let edge: Double = 15
    private static let limit = 300

    private static func load() -> [String: [Double]] {
        (UserDefaults.standard.dictionary(forKey: storageKey) as? [String: [Double]]) ?? [:]
    }

    static func position(for key: String) -> Double? {
        guard let entry = load()[key], entry.count == 2 else { return nil }
        return entry[0]
    }

    static func record(_ key: String, position: Double, duration: Double) {
        guard !key.isEmpty, position.isFinite else { return }
        var all = load()
        if position >= edge, duration <= 0 || position <= duration - edge {
            all[key] = [position, Date().timeIntervalSince1970]
        } else if duration > 0, position > duration - edge {
            all.removeValue(forKey: key)
        } else {
            return
        }
        if all.count > limit {
            let oldest = all.sorted { ($0.value.last ?? 0) < ($1.value.last ?? 0) }.prefix(all.count - limit)
            for entry in oldest { all.removeValue(forKey: entry.key) }
        }
        UserDefaults.standard.set(all, forKey: storageKey)
    }

    static func clear(_ key: String) {
        var all = load()
        all.removeValue(forKey: key)
        UserDefaults.standard.set(all, forKey: storageKey)
    }
}

/// One card per video: thumbnail, title, date and at most one resume button.
struct VideoCard: View {
    let video: ChurchFeed.Video
    @ObservedObject var playback: Playback
    @State private var askResume = false

    var body: some View {
        let saved = playback.savedPosition(for: video.resumeKey)
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if saved != nil { askResume = true } else { start(at: 0) }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Thumbnail(url: video.thumbnail)
                    Text(video.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    if !video.date.isEmpty {
                        Text(video.date).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let saved {
                Button { start(at: saved) } label: {
                    Label("이어듣기 \(clockText(saved))", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: Theme.touch)
                }
                .buttonStyle(.bordered)
                .tint(Theme.accent)
            }
        }
        .confirmationDialog(video.title, isPresented: $askResume, titleVisibility: .visible) {
            Button("이어듣기 \(clockText(saved ?? 0))") { start(at: saved ?? 0) }
            Button("처음부터") { start(at: 0) }
            Button("취소", role: .cancel) {}
        }
    }

    private func start(at position: Double) {
        playback.play(MediaItem(
            url: video.url, title: video.title, date: video.date,
            thumbnail: video.thumbnail, isLive: false, resumeKey: video.resumeKey
        ), at: position)
    }
}

/// Board list (B139–B144) with paging; B139 adds year and sermon-topic filters.
struct CatalogScreen: View {
    let board: ChurchFeed.Board
    @ObservedObject var playback: Playback
    @State private var items: [ChurchFeed.Video] = []
    @State private var nextPage = 1
    @State private var ended = false
    @State private var loading = false
    @State private var failed = false
    @State private var year = 0
    @State private var topic = ""
    @State private var generation = 0

    private static var years: [Int] {
        let now = Calendar.current.component(.year, from: Date())
        return Array((2008 ... max(now, 2008)).reversed())
    }

    private var filtersOn: Bool { year != 0 || !topic.isEmpty }

    private var visible: [ChurchFeed.Video] {
        items.filter { video in
            (year == 0 || SermonTopics.year(of: video.date) == year) &&
                (topic.isEmpty || (SermonTopics.matches(topic, video.title) && !SermonTopics.isPraise(video.title)))
        }
    }

    var body: some View {
        let shown = visible
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if board.key == "B139" { filterBar }
                if items.isEmpty, !failed, !ended {
                    ForEach(0 ..< 3, id: \.self) { _ in SkeletonCard() }
                }
                ForEach(shown) { video in
                    VideoCard(video: video, playback: playback)
                }
                if failed {
                    RetryButton { Task { await loadMore() } }
                } else if !ended {
                    Group {
                        if items.isEmpty { Color.clear } else { ProgressView() }
                    }
                    .frame(maxWidth: .infinity, minHeight: Theme.touch)
                    .id("more-\(items.count)-\(year)-\(topic)-\(generation)")
                    .onAppear { Task { await loadMore() } }
                } else if shown.isEmpty {
                    Label("영상이 없어요", systemImage: "tray")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 96)
                }
            }
            .padding(16)
        }
        .navigationTitle(board.title)
        .refreshable { await reload() }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("연도", selection: $year) {
                        Text("전체 연도").tag(0)
                        ForEach(Self.years, id: \.self) { value in
                            Text(String(value) + "년").tag(value)
                        }
                    }
                } label: {
                    FilterChip(text: year == 0 ? "전체 연도" : String(year) + "년", active: year != 0)
                }
                Menu {
                    Picker("말씀 주제", selection: $topic) {
                        Text("전체 주제").tag("")
                        ForEach(SermonTopics.labels, id: \.self) { label in
                            Text(label).tag(label)
                        }
                    }
                } label: {
                    FilterChip(text: topic.isEmpty ? "말씀 주제" : topic, active: !topic.isEmpty)
                }
                if filtersOn {
                    Button {
                        year = 0
                        topic = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .frame(width: Theme.touch, height: Theme.touch)
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("필터 지우기")
                }
            }
        }
    }

    private func reload() async {
        generation += 1
        loading = false
        items = []
        nextPage = 1
        ended = false
        failed = false
        await loadMore()
    }

    /// Loads pages until at least 10 more filtered matches appear (or 12 pages), so filters work on older years.
    private func loadMore() async {
        guard !loading, !ended else { return }
        loading = true
        failed = false
        let token = generation
        defer { if token == generation { loading = false } }
        let before = visible.count
        var pages = 0
        do {
            repeat {
                let batch = try await ChurchFeed.page(board: board.key, number: nextPage)
                guard token == generation else { return }
                let known = Set(items.map { $0.url })
                let fresh = batch.filter { !known.contains($0.url) }
                items.append(contentsOf: fresh)
                nextPage += 1
                pages += 1
                if batch.count < ChurchFeed.pageSize || fresh.isEmpty { ended = true }
            } while !ended && visible.count - before < 10 && pages < 12
        } catch {
            if token == generation { failed = true }
        }
    }
}
