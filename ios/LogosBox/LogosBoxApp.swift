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

@MainActor
final class Playback: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var title: String?
    @Published var expanded = false

    func play(_ url: URL, title: String) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        if (player.currentItem?.asset as? AVURLAsset)?.url != url {
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
        }
        self.title = title
        player.play()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        title = nil
        expanded = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

private struct MainTabs: View {
    @ObservedObject var playback: Playback

    var body: some View {
        TabView {
            NavigationStack { SearchHome(playback: playback) }
                .tabItem { Label("홈", systemImage: "house") }
            NavigationStack { LiveScreen(playback: playback) }
                .tabItem { Label("라이브", systemImage: "dot.radiowaves.left.and.right") }
            NavigationStack { LibraryScreen(playback: playback) }
                .tabItem { Label("보관함", systemImage: "archivebox") }
            NavigationStack {
                List {
                    Link("교회 홈페이지", destination: URL(string: "https://www.yonsei.or.kr/")!)
                    Link("YBSTV", destination: URL(string: "https://www.ybstv.com/")!)
                }
                .navigationTitle("더보기")
            }
            .tabItem { Label("더보기", systemImage: "ellipsis.circle") }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let title = playback.title, !playback.expanded {
                MiniPlaybackBar(playback: playback, title: title)
            }
        }
        .sheet(isPresented: $playback.expanded) {
            NavigationStack {
                VideoPlayer(player: playback.player)
                    .navigationTitle(playback.title ?? "재생")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("작게 보기") { playback.expanded = false }
                        }
                    }
            }
        }
    }
}

private struct MiniPlaybackBar: View {
    @ObservedObject var playback: Playback
    let title: String

    var body: some View {
        HStack(spacing: 12) {
            VideoPlayer(player: playback.player)
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Button {
                playback.expanded = true
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).lineLimit(2)
                    Text("재생 화면 열기").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            Button { playback.stop() } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .accessibilityLabel("재생 종료")
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .background(.regularMaterial)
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
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .buttonStyle(.plain)
          Button {
            SearchHistory.remove(term, from: &history)
          } label: {
            Image(systemName: "xmark")
              .frame(width: 44, height: 44)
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
    .confirmationDialog("최근 검색을 모두 삭제할까요?", isPresented: $confirmClear, titleVisibility: .visible) {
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
                ProgressView("순위를 불러오는 중이에요")
            } header: {
                Text("실시간 검색 순위")
            }
        } else if let terms {
            Section {
                if failed {
                    Text("지금 순위를 불러오지 못했어요").foregroundStyle(.secondary)
                } else if terms.isEmpty {
                    Text("아직 집계된 검색어가 없어요").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(terms.enumerated()), id: \.offset) { index, term in
                        Button {
                            onSelect(term)
                        } label: {
                            Text("\(index + 1)   \(term)")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("실시간 검색 순위")
                    Text("최근 24시간").font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if failed {
            Section {
                Text("지금 순위를 불러오지 못했어요").foregroundStyle(.secondary)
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
            ZStack {
                VideoPlayer(player: player)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .allowsHitTesting(false)
                if !continuingPreview {
                    Text("길게 눌러 무음으로 보기\n10초간 누르면 계속 재생돼요")
                        .multilineTextAlignment(.center)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.55))
                }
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
            .accessibilityLabel("라이브 미리보기. 길게 누르면 무음으로 재생, 탭하면 라이브 화면 열기")
        } header: {
            Text("라이브 미리보기")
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
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("설교 제목 검색", text: $query)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit { search(query) }
                Button("검색") { search(query) }.buttonStyle(.borderless)
            }
            if showRecents, !history.isEmpty {
                RecentSearchesSection(history: $history, onSelect: search)
            }
            if let livePreviewURL, submitted.isEmpty {
                HomeMutedLivePreview(stream: livePreviewURL) {
                    playback.play(livePreviewURL, title: "라이브 예배")
                }
            }
            Section(submitted.isEmpty ? "최근 예배" : "검색 결과") {
                if loading {
                    ProgressView("영상을 불러오는 중")
                } else if failed {
                    Button("다시 불러오기") { Task { await load() } }
                } else if results.isEmpty, !submitted.isEmpty {
                    Text("검색 결과가 없어요").foregroundStyle(.secondary)
                } else if results.isEmpty {
                    Text("최근 영상을 불러오지 못했어요").foregroundStyle(.secondary)
                } else {
                    ForEach(results) { video in
                        Button {
                            playback.play(video.url, title: video.title)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(video.title).foregroundStyle(.primary)
                                    Text(video.date).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "play.circle").accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("로고스박스")
        .toolbar {
            NavigationLink("영상 검색") { VideoSearchScreen(playback: playback) }
        }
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
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("검색어 입력", text: $query)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .onSubmit { search(query) }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("검색어 지우기")
                }
                Button("검색") { search(query) }.buttonStyle(.borderless)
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
                        ProgressView("로고스박스와 YBSTV에서 검색하고 있어요…")
                    } else if failed {
                        Text("검색하지 못했어요. 다시 시도해 주세요.").foregroundStyle(.secondary)
                        Button("다시 시도") { Task { await load() } }
                    } else if results.isEmpty {
                        Text("검색 결과가 없어요").foregroundStyle(.secondary)
                    } else {
                        ForEach(results) { video in
                            Button {
                                playback.play(video.url, title: video.title)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(video.title)
                                    Text(video.date).font(.caption).foregroundStyle(.secondary)
                                }
                            }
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
                ProgressView("방송 상태 확인 중")
            } else if failed {
                Button("방송 상태 다시 확인") { Task { await load() } }
            } else if let stream {
                Button { playback.play(stream, title: "라이브 예배") } label: {
                    Label("라이브 시청", systemImage: "play.circle")
                }
            } else {
                Text("지금은 방송 중이 아니에요")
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
                Text("파일 앱에서 영상이나 음성을 가져올 수 있어요").foregroundStyle(.secondary)
            }
            ForEach(files, id: \.self) { file in
                Button {
                    playback.play(file, title: file.lastPathComponent)
                } label: {
                    Label(file.lastPathComponent, systemImage: "play.circle")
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
            Text("파일을 열 수 있는지, 같은 이름의 파일이 보관함에 있는지 확인해 주세요.")
        }
        .onAppear(perform: load)
    }

    private func load() {
        files = ((try? FileManager.default.contentsOfDirectory(
            at: library, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )) ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}