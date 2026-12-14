import AVFoundation
import AVKit
import SwiftUI
import UniformTypeIdentifiers

@main
@MainActor
struct LogosBoxApp: App {
    @StateObject private var playback = Playback()

    var body: some Scene {
        WindowGroup { MainTabs(playback: playback) }
    }
}

private struct MainTabs: View {
    @ObservedObject var playback: Playback

    var body: some View {
        TabView {
            NavigationStack { SearchHome(playback: playback) }
                .modifier(MiniInset(playback: playback))
                .tabItem { Label("홈", systemImage: "house") }
            NavigationStack { LiveScreen(playback: playback) }
                .modifier(MiniInset(playback: playback))
                .tabItem { Label("라이브", systemImage: "dot.radiowaves.left.and.right") }
            NavigationStack { LibraryScreen(playback: playback) }
                .modifier(MiniInset(playback: playback))
                .tabItem { Label("보관함", systemImage: "archivebox") }
            NavigationStack { VideoSearchScreen(playback: playback) }
                .modifier(MiniInset(playback: playback))
                .tabItem { Label("영상 검색", systemImage: "magnifyingglass") }
        }
        .tint(Theme.accent)
        .sheet(isPresented: $playback.expanded) {
            FullPlayerView(playback: playback, clock: playback.clock)
                .presentationDragIndicator(.visible)
        }
    }
}

/// Mini bar above each tab's tab bar; swipe up or tap opens the full player.
private struct MiniInset: ViewModifier {
    @ObservedObject var playback: Playback

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let title = playback.title, !playback.expanded {
                    MiniPlaybackBar(playback: playback, title: title)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.22), value: playback.title)
    }
}

private struct RecentSearchesSection: View {
    @Binding var history: [String]
    let onSelect: (String) -> Void
    @State private var confirmClear = false

    var body: some View {
        Section {
            ForEach(history, id: \.self) { term in
                HStack {
                    Button {
                        onSelect(term)
                    } label: {
                        Label(term, systemImage: "clock")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: Theme.touch, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    Button {
                        SearchHistory.remove(term, from: &history)
                    } label: {
                        Image(systemName: "xmark")
                            .frame(width: Theme.touch, height: Theme.touch)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(term) 검색 기록 삭제")
                }
            }
        } header: {
            HStack {
                Text("최근 검색")
                Spacer()
                Button("전체 삭제") { confirmClear = true }
                    .font(.subheadline)
            }
        }
        .confirmationDialog("최근 검색을 모두 지울까요?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("삭제", role: .destructive) {
                SearchHistory.clear()
                history = []
            }
            Button("취소", role: .cancel) {}
        }
    }
}

private struct SearchTrendsSection: View {
    @Binding var terms: [String]?
    @Binding var failed: Bool
    var loading: Bool
    let onSelect: (String) -> Void

    var body: some View {
        if loading {
            Section {
                HStack { Spacer(); ProgressView(); Spacer() }.frame(minHeight: Theme.touch)
            } header: {
                Text("실시간 검색 순위")
            }
        } else if let terms, !failed, !terms.isEmpty {
            Section {
                ForEach(Array(terms.enumerated()), id: \.offset) { index, term in
                    Button {
                        onSelect(term)
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(index + 1)").font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 24)
                            Text(term)
                        }
                        .frame(maxWidth: .infinity, minHeight: Theme.touch, alignment: .leading)
                    }
                }
            } header: {
                Text("실시간 검색 순위")
            }
        }
    }
}

private struct HomeMutedLivePreview: View {
    let stream: URL
    let onOpenLive: () -> Void

    @State private var player = AVPlayer()
    @State private var holding = false
    @State private var continuingPreview = false

    var body: some View {
        Section {
            ZStack(alignment: .topLeading) {
                VideoPlayer(player: player)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .allowsHitTesting(false)
                if !continuingPreview {
                    Color.black.opacity(holding ? 0 : 0.45)
                    Image(systemName: "hand.tap")
                        .font(.title)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity(holding ? 0 : 1)
                }
                HStack(spacing: 6) {
                    PulseDot()
                    Text("LIVE").font(.caption.weight(.bold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(Color.black.opacity(0.7)))
                .padding(8)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpenLive)
            .onLongPressGesture(minimumDuration: 0.45, pressing: { down in
                holding = down
                if down {
                    startMutedPreview()
                } else if !continuingPreview {
                    stopPreview()
                }
            }, perform: {
                continuingPreview = true
                startMutedPreview()
            })
            .animation(.easeOut(duration: 0.22), value: holding)
            .accessibilityLabel("라이브 미리보기. 길게 누르면 무음으로 재생, 탭하면 라이브 열기")
        }
    }

    private func startMutedPreview() {
        player.isMuted = true
        if (player.currentItem?.asset as? AVURLAsset)?.url != stream {
            player.replaceCurrentItem(with: AVPlayerItem(url: stream))
        }
        player.play()
    }

    private func stopPreview() {
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

private struct BoardChips: View {
    @ObservedObject var playback: Playback

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ChurchFeed.boards) { board in
                    NavigationLink {
                        CatalogScreen(board: board, playback: playback)
                    } label: {
                        Label(board.title, systemImage: board.icon)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .frame(minHeight: Theme.touch)
                            .background(Capsule().fill(Color.secondary.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct SearchHome: View {
    @ObservedObject var playback: Playback
    @State private var query = ""
    @State private var submitted = ""
    @State private var results: [ChurchFeed.Video] = []
    @State private var history = SearchHistory.load()
    @State private var loading = true
    @State private var failed = false
    @State private var showRecents = false
    @State private var livePreviewURL: URL?
    @FocusState private var searchFocused: Bool

    var body: some View {
        List {
            HStack {
                TextField("설교 제목 검색", text: $query)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit { search(query) }
                Button { search(query) } label: {
                    Image(systemName: "magnifyingglass").frame(width: Theme.touch, height: Theme.touch)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("검색")
            }
            if showRecents, !history.isEmpty {
                RecentSearchesSection(history: $history, onSelect: search)
            }
            if let livePreviewURL, submitted.isEmpty {
                HomeMutedLivePreview(stream: livePreviewURL) {
                    playback.play(MediaItem(url: livePreviewURL, title: "라이브 예배", isLive: true))
                }
            }
            if submitted.isEmpty {
                Section {
                    BoardChips(playback: playback)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
            }
            Section(submitted.isEmpty ? "최근 예배" : "검색 결과") {
                if loading {
                    SkeletonCard()
                    SkeletonCard()
                } else if failed {
                    RetryButton { Task { await load() } }
                } else if results.isEmpty {
                    Label(submitted.isEmpty ? "영상이 없어요" : "검색 결과가 없어요", systemImage: "tray")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(results.prefix(submitted.isEmpty ? 10 : 50)) { video in
                        VideoCard(video: video, playback: playback)
                    }
                    if submitted.isEmpty {
                        NavigationLink {
                            CatalogScreen(board: ChurchFeed.boards[0], playback: playback)
                        } label: {
                            Text("예배 전체 보기").frame(minHeight: Theme.touch)
                        }
                    }
                }
            }
        }
        .navigationTitle("로고스박스")
        .task(id: submitted) { await load() }
        .task { await loadLivePreview() }
        .refreshable { await load(); await loadLivePreview() }
        .onChange(of: searchFocused) { _, focused in
            if focused { showRecents = true }
        }
        .onAppear {
            history = SearchHistory.load()
        }
    }

    private func search(_ input: String) {
        let term = String(VideoSearch.clean(input).prefix(100))
        query = term
        searchFocused = false
        showRecents = false
        if !term.isEmpty {
            SearchHistory.remember(term, in: &history)
        }
        submitted = term
    }

    private func load() async {
        let term = submitted
        loading = true
        failed = false
        do {
            let videos = try await ChurchFeed.videos(matching: term)
            guard !Task.isCancelled, term == submitted else { return }
            results = videos
        } catch {
            guard !Task.isCancelled, term == submitted else { return }
            failed = true
            if term.isEmpty { results = [] }
        }
        loading = false
    }

    private func loadLivePreview() async {
        do {
            livePreviewURL = try await ChurchFeed.liveStream()
        } catch {
            livePreviewURL = nil
        }
    }
}

private struct VideoSearchScreen: View {
    @ObservedObject var playback: Playback
    @State private var query = ""
    @State private var submitted = ""
    @State private var results: [ChurchFeed.Video] = []
    @State private var history = SearchHistory.load()
    @State private var trends: [String]?
    @State private var trendsFailed = false
    @State private var trendsLoading = true
    @State private var loading = false
    @State private var failed = false
    @State private var showRecents = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        List {
            HStack {
                TextField("검색어 입력", text: $query)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit { search(query) }
                if !query.isEmpty {
                    Button {
                        query = ""
                        submitted = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: Theme.touch, height: Theme.touch)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("검색어 지우기")
                }
                Button { search(query) } label: {
                    Image(systemName: "magnifyingglass").frame(width: Theme.touch, height: Theme.touch)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("검색")
            }
            if showRecents, !history.isEmpty, submitted.isEmpty {
                RecentSearchesSection(history: $history, onSelect: search)
            }
            if submitted.isEmpty {
                SearchTrendsSection(terms: $trends, failed: $trendsFailed, loading: trendsLoading, onSelect: search)
            }
            if !submitted.isEmpty {
                Section("검색 결과") {
                    if loading {
                        SkeletonCard()
                        SkeletonCard()
                    } else if failed {
                        RetryButton { Task { await load() } }
                    } else if results.isEmpty {
                        Label("검색 결과가 없어요", systemImage: "tray").foregroundStyle(.secondary)
                    } else {
                        ForEach(results) { video in
                            VideoCard(video: video, playback: playback)
                        }
                    }
                }
            }
        }
        .navigationTitle("영상 검색")
        .task(id: submitted) {
            if !submitted.isEmpty { await load() }
        }
        .task { await refreshTrends() }
        .refreshable { await refreshTrends() }
        .onChange(of: searchFocused) { _, focused in
            if focused { showRecents = true }
        }
        .onAppear { history = SearchHistory.load() }
    }

    private func search(_ input: String) {
        let term = String(VideoSearch.clean(input).prefix(100))
        query = term
        searchFocused = false
        showRecents = term.isEmpty ? showRecents : false
        guard !term.isEmpty else { return }
        SearchHistory.remember(term, in: &history)
        submitted = term
    }

    private func load() async {
        let term = submitted
        loading = true
        failed = false
        do {
            let videos = try await ChurchFeed.videos(matching: term)
            guard !Task.isCancelled, term == submitted else { return }
            results = videos
        } catch {
            guard !Task.isCancelled, term == submitted else { return }
            failed = true
        }
        loading = false
    }

    private func refreshTrends() async {
        trendsLoading = true
        trendsFailed = false
        defer { trendsLoading = false }
        do {
            trends = try await ChurchFeed.searchTrends()
        } catch {
            trends = nil
            trendsFailed = true
        }
    }
}

private struct LiveScreen: View {
    @ObservedObject var playback: Playback
    @State private var stream: URL?
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        List {
            if loading {
                HStack { Spacer(); ProgressView(); Spacer() }.frame(minHeight: 96)
            } else if failed {
                RetryButton { Task { await load() } }
            } else if let stream {
                Button {
                    playback.play(MediaItem(url: stream, title: "라이브 예배", isLive: true))
                } label: {
                    HStack(spacing: 12) {
                        PulseDot()
                        Text("라이브 시청").font(.headline)
                        Spacer()
                        Image(systemName: "play.circle.fill").font(.largeTitle).foregroundStyle(Theme.accent)
                    }
                    .frame(minHeight: 64)
                }
            } else {
                Label("지금은 방송 중이 아니에요", systemImage: "moon.zzz")
                    .foregroundStyle(.secondary)
                    .frame(minHeight: Theme.touch)
            }
        }
        .navigationTitle("라이브")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        loading = true
        do {
            stream = try await ChurchFeed.liveStream()
            failed = false
        } catch {
            if Task.isCancelled { return }
            failed = true
        }
        loading = false
    }
}

private struct LibraryScreen: View {
    @ObservedObject var playback: Playback
    @State private var files: [URL] = []
    @State private var picking = false
    @State private var failed = false
    private let library = URL.documentsDirectory.appending(path: "LogosBox", directoryHint: .isDirectory)

    var body: some View {
        List {
            if files.isEmpty {
                Label("파일 앱에서 영상이나 음성을 가져올 수 있어요", systemImage: "square.and.arrow.down")
                    .foregroundStyle(.secondary)
            }
            ForEach(files, id: \.self) { file in
                Button {
                    playback.play(MediaItem(
                        url: file, title: file.lastPathComponent,
                        resumeKey: "file:" + file.lastPathComponent
                    ))
                } label: {
                    Label(file.lastPathComponent, systemImage: "play.circle")
                        .frame(maxWidth: .infinity, minHeight: Theme.touch, alignment: .leading)
                }
            }
        }
        .navigationTitle("보관함")
        .toolbar {
            Button { picking = true } label: { Label("파일 가져오기", systemImage: "plus") }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.movie, .audio]) { result in
            do {
                let file = try result.get()
                let scoped = file.startAccessingSecurityScopedResource()
                defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
                let target = library.appending(path: file.lastPathComponent, directoryHint: .notDirectory)
                if FileManager.default.fileExists(atPath: target.path()) {
                    try FileManager.default.removeItem(at: target)
                }
                try FileManager.default.copyItem(at: file, to: target)
                load()
            } catch {
                failed = true
            }
        }
        .alert("파일을 가져오지 못했어요", isPresented: $failed) {
            Button("확인", role: .cancel) {}
        } message: {
            Text("파일을 열 수 있는지 확인해 주세요.")
        }
        .onAppear(perform: load)
    }

    private func load() {
        files = ((try? FileManager.default.contentsOfDirectory(
            at: library, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )) ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}
