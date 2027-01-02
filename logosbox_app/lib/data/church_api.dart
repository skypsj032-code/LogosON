import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;
import 'package:http/http.dart' as http;

import '../services/live_relay.dart';
import '../services/universal_preferences.dart';
import 'models.dart';
import 'sermon_classifier.dart';
import 'sermon_topics.dart';
import 'video_search_utils.dart';
import 'ybs_catalog.dart';

class _ParsedVideoPage {
  const _ParsedVideoPage(this.rawCount, this.items);

  final int rawCount;
  final List<VideoItem> items;
}

bool _isValidHttpUrl(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    return false;
  }
  final scheme = uri.scheme.toLowerCase();
  return scheme == 'https' || scheme == 'http';
}

VideoItem? _parseVideoItemMap(Object? raw, {String fallbackCategory = ''}) {
  if (raw is! Map<String, dynamic>) return null;
  final title = (raw['title'] as String? ?? '').trim();
  final url = (raw['url'] as String? ?? '').trim();
  if (title.isEmpty || !_isValidHttpUrl(url)) return null;
  final rawSeq = raw['seq'];
  final seq = rawSeq == null ? '' : '$rawSeq'.trim();
  return VideoItem(
    title: title,
    date: (raw['date'] as String? ?? '').trim(),
    url: url,
    thumbnail: PosterUrls.absolute(raw['thumbnail'] as String?),
    seq: seq,
    category: (raw['category'] as String? ?? fallbackCategory).trim(),
  );
}

_ParsedVideoPage _decodeVideoPage(String text) {
  final decoded = jsonDecode(text);
  if (decoded is! List) return const _ParsedVideoPage(0, []);
  final seen = <String>{};
  final videos = <VideoItem>[];
  for (final item in decoded) {
    final parsed = _parseVideoItemMap(item);
    if (parsed != null && seen.add(parsed.url)) {
      videos.add(parsed);
    }
  }
  return _ParsedVideoPage(decoded.length, videos);
}

class ChurchApi {
  ChurchApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  http.Client get httpClient => _client;

  /// 5.26.198: in-memory B139 archive cache (items, fetched pages, complete flag)
  /// so re-entering 전체 예배 or switching years does not refetch the archive.
  final List<VideoItem> sermonArchiveCache = [];
  final Set<int> sermonArchiveCachedPages = {};
  bool sermonArchiveCacheComplete = false;

  static const String httpsApi = 'https://app.yonsei.or.kr/pro/';
  static const String ctsLiveUrl = 'https://video.cdn.cts.tv/index.m3u8';
  static const String ctsLiveTitle = 'CTS 기독교TV';
  static const String trendsEndpoint =
      'https://logosbox-search-trends.search-trends.workers.dev/v1/trends';

  static final RegExp _trendTerm = RegExp(r'^[\p{L} ]{2,36}$', unicode: true);
  static final RegExp _newsUrl = RegExp(r'/yn\d+', caseSensitive: false);
  static final RegExp _praiseUrl = RegExp(r'/so\d+', caseSensitive: false);

  /// Returns true when [item] is a sermon/worship candidate (not praise/5부/news).
  static bool isSermonCandidate(VideoItem item) {
    if (SermonTopics.isPraise(item)) return false;
    if (_newsUrl.hasMatch(item.url) || _praiseUrl.hasMatch(item.url)) return false;
    final lowerTitle = item.title.toLowerCase();
    if (lowerTitle.contains('ybs news')) return false;
    return true;
  }

  static const Duration _fallbackProbeTimeout = Duration(seconds: 4);
  final Expando<bool> _waitingStatuses = Expando<bool>();

  Future<LiveStatus> fetchLiveStatus() async {
    final text = await _getApi('liveurl.php?userid=');
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('잘못된 라이브 응답');
    }
    final flag = (decoded['liveflag'] as String? ?? '').trim();
    final url = (decoded['url'] as String? ?? '').trim();
    final message = (decoded['livebr'] as String? ?? '').trim();
    final valid = flag.toUpperCase() == 'Y' && _isHttpUrl(url);
    final status = LiveStatus(
      open: valid,
      url: valid ? url : '',
      message: message.isEmpty ? '방송 시작 대기' : message,
    );
    if (flag.toUpperCase() == 'N') _waitingStatuses[status] = true;
    return status;
  }

  bool isWaitingLive(LiveStatus status) =>
      _waitingStatuses[status] == true;

  Future<LiveRelayUnlockResult> unlockLiveRelay(String password) =>
      LiveRelay.unlock(_client, password);

  Future<bool> refreshLiveRelayRole() => LiveRelay.refreshRole(_client);

  /// Used for unlocked devices on the Live and Home screens without auto-playback.
  Future<LiveStatus?> fetchUnlockedLive(LiveStatus status) async {
    if (status.open ||
        _waitingStatuses[status] != true ||
        UniversalPreferences.dataSaver.value) {
      return null;
    }
    final gen = LiveRelay.generation;
    final candidate = await LiveRelay.fetchUrl(_client);
    if (candidate == null) return null;
    if (!await _probeHlsLive(candidate)) return null;
    if (gen != LiveRelay.generation) return null;
    return LiveStatus(open: true, url: candidate, message: status.message);
  }

  Future<bool> _probeHlsLive(String playlistUrl) async {
    try {
      final masterUri = Uri.parse(playlistUrl);
      final masterBody = await _fetchPlaylistText(masterUri);
      if (masterBody == null) return false;
      final variantUri = _firstVariantUri(masterUri, masterBody);
      if (variantUri != null) LiveRelay.remember(variantUri.toString());
      final mediaBody = variantUri == null
          ? masterBody
          : await _fetchPlaylistText(variantUri);
      if (mediaBody == null) return false;
      return isActiveLiveChunklist(mediaBody);
    } catch (_) {
      return false;
    }
  }

  Future<String?> _fetchPlaylistText(Uri uri) async {
    final res = await _client.get(uri, headers: const {
      'User-Agent': 'YonseiChurchMobile/1.0 Flutter',
      'Accept': 'application/vnd.apple.mpegurl, application/x-mpegURL, text/plain',
    }).timeout(_fallbackProbeTimeout);
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  static Uri? _firstVariantUri(Uri base, String playlist) {
    var expectUri = false;
    for (final raw in playlist.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-STREAM-INF')) {
        expectUri = true;
        continue;
      }
      if (expectUri && !line.startsWith('#')) {
        final resolved = base.resolve(line);
        if (_isValidHttpUrl(resolved.toString())) return resolved;
        return null;
      }
    }
    return null;
  }

  static bool isActiveLiveChunklist(String body) {
    if (body.isEmpty) return false;
    var hasSegment = false;
    for (final raw in body.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXT-X-ENDLIST')) return false;
      if (line.startsWith('#EXTINF:')) hasSegment = true;
    }
    return hasSegment;
  }

  Future<HomeFeedData> fetchHomeFeed() async {
    final text = await _getApi('tv_home.php?mt=&pg=1&list_qty=50');
    final decoded = jsonDecode(text);
    if (decoded is! List) {
      return const HomeFeedData(sections: []);
    }
    final sections = <HomeSection>[];
    var bannerImage = '';
    var bannerStream = '';
    var bannerTitle = '';

    for (var i = 0; i < decoded.length; i++) {
      final raw = decoded[i];
      if (raw is! Map<String, dynamic>) continue;
      final key = (raw['key'] as String? ?? '').trim();
      final title = (raw['category'] as String? ?? '최근 영상').trim();
      if (i == 0) {
        final banners = raw['bannerimg'];
        if (banners is List && banners.isNotEmpty) {
          final first = banners.first;
          if (first is Map<String, dynamic>) {
            bannerImage = PosterUrls.absolute(first['thumbnail'] as String?);
            bannerStream = (first['url'] as String? ?? '').trim();
            bannerTitle = (first['title'] as String? ?? '').trim();
          }
        }
      }
      final videos = _flattenGroups(raw['items'], fallbackCategory: title);
      if (videos.isEmpty) continue;
      sections.add(
        HomeSection(
          key: key.isEmpty ? keyForTitle(title) : key,
          title: title,
          videos: videos,
        ),
      );
    }
    // 5.26.190: Move 5부 예배 / praise videos out of B139 (예배) into B140 (찬양).
    final b139Idx = sections.indexWhere((s) => s.key == 'B139');
    if (b139Idx >= 0) {
      final b139 = sections[b139Idx];
      var source = b139.videos;
      bool isPraise(VideoItem v) =>
          SermonTopics.isPraise(v) || SermonClassifier.isPraiseHubVideo(v);
      final movedPraise = <VideoItem>[...b139.videos.where(isPraise)];
      var worshipOnly = <VideoItem>[
        ...b139.videos.where(
          (v) => !isPraise(v) && SermonClassifier.isGeneralSermon(v),
        ),
      ];
      final removedSome = worshipOnly.length != b139.videos.length;
      if (removedSome && worshipOnly.length < 6) {
          try {
            final fallback = await fetchCategoryPage('B139', page: 1, size: 100);
          source = [...b139.videos, ...fallback];
          for (final v in fallback.where(SermonClassifier.isSun5)) {
            movedPraise.add(v);
          }
          final combined = _dedupeVideos([...worshipOnly, ...fallback]);
          final filtered = combined
              .where((v) => !isPraise(v) && SermonClassifier.isGeneralSermon(v)).toList(growable: false);
          // Keep the home section to a recent-sized list.
          worshipOnly = filtered.length > 10 && b139.videos.length <= 10
              ? filtered.take(10).toList(growable: false)
              : filtered;
        } catch (_) {}
        }
      if (removedSome) {
        if (worshipOnly.isNotEmpty) {
          sections[b139Idx] = HomeSection(
            key: b139.key,
            title: b139.title,
            videos: worshipOnly,
          );
        } else {
          sections.removeAt(b139Idx);
        }
      }
      if (movedPraise.isNotEmpty) {
        final b140Idx = sections.indexWhere((s) => s.key == 'B140');
        final existing = b140Idx >= 0
            ? sections[b140Idx].videos
            : const <VideoItem>[];
        final urls = existing.map((v) => v.url).toSet();
        final otherPraise = movedPraise.where(
          (v) => !SermonClassifier.isSun5(v),
        );
        final withOther = _dedupeVideos([...existing, ...otherPraise]);
        final unique = SermonClassifier.mergePraise(
          <VideoItem>[...withOther],
          source.where(
            (v) => SermonClassifier.isSun5(v) && !urls.contains(v.url),
          ),
          sort: false,
        );
        if (b140Idx >= 0) {
          final b140 = sections[b140Idx];
          sections[b140Idx] = HomeSection(
            key: b140.key,
            title: b140.title,
            videos: unique,
          );
        } else {
          sections.add(
            HomeSection(
              key: 'B140',
              title: '찬양',
              videos: unique));
        }
      }
    }
    return HomeFeedData(
      sections: sections,
      bannerImageUrl: bannerImage,
      bannerStreamUrl: bannerStream,
      bannerTitle: bannerTitle,
    );
  }

  Future<List<VideoItem>> fetchCategoryPage(
    String key, {
    int page = 1,
    int size = 50,
    Duration? timeout,
  }) async {
    final endpoint =
        'tv_list.php?mt=&pg=$page&key=${Uri.encodeQueryComponent(key)}&list_qty=$size';
    // 5.26.198: large archive batches (size >= 200) can take > 12s on the server.
    final text = await _getApi(
      endpoint,
      timeout: timeout ??
          (size >= 200 ? const Duration(seconds: 25) : const Duration(seconds: 12)),
    );
    final decoded = jsonDecode(text);
    if (decoded is! List) return const [];
    return _parseVideoList(decoded);
  }

  /// 5.26.220: B140 does not contain every sun5 video from B139, so add the
  /// missing ones. A failed B139 request leaves the B140 page usable.
  Future<List<VideoItem>> fetchPraisePage({int page = 1, int size = 50}) async {
    final sermonFeed = () async {
      try {
        return await fetchCategoryPage('B139', page: page, size: 100);
      } catch (_) {
        return const <VideoItem>[];
      }
    }();
    final praise = await fetchCategoryPage('B140', page: page, size: size);
    return SermonClassifier.mergePraise(praise, await sermonFeed);
  }

  Future<List<VideoItem>> fetchReplay({int page = 1, int size = 50}) async {
    final endpoint = 'tv_review.php?mt=&pg=$page&list_qty=$size';
    final text = await _getApi(endpoint);
    final decoded = jsonDecode(text);
    if (decoded is! List) return const [];
    final videos = <VideoItem>[];
    for (final raw in decoded) {
      if (raw is! Map<String, dynamic>) continue;
      videos.addAll(_flattenGroups(raw['items'], fallbackCategory: '다시보기'));
    }
    return _dedupeVideos(videos);
  }

  /// 5.26.195: tv_list.php serves S000 search results newest first and caps
  /// each page at list_qty, so list_qty=50 page 1 only held the newest ~50
  /// matches (mostly recent years) and pre-2018 sermons were hidden behind
  /// many "load more" taps. The server honors list_qty=5000 and returns the
  /// whole match set in one response (e.g. 1,819 matches for one keyword back
  /// to 2000-10-01), so page 1 uses 5000 and only follows another page (max 3)
  /// when a page comes back nearly full (>= 4500). Later pages return nothing.
  static const int searchPageSize = 5000;
  static const int quickSearchPageSize = 100;
  static const int _quickHasMoreThreshold = 80;
  static const int _anchorSearchPageSize = 200;
  static const int _anchorFallbackThreshold = 15;
  static const int _isolateParseThreshold = 100000;
  static const int _searchFullPage = 4500;
  static const int _searchMaxPages = 3;

  Future<_ParsedVideoPage> _parseVideoPageAsync(String text) async {
    if (text.length >= _isolateParseThreshold) {
      return compute(_decodeVideoPage, text);
    }
    return _decodeVideoPage(text);
  }

  Future<_ParsedVideoPage> _searchSinglePage(
    String key,
    String sw, {
    required int size,
    int page = 1,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final endpoint =
        'tv_list.php?mt=&pg=$page&key=${Uri.encodeQueryComponent(key)}'
        '&sw=${Uri.encodeQueryComponent(sw)}&list_qty=$size';
    final text = await _getApi(endpoint, timeout: timeout);
    return _parseVideoPageAsync(text);
  }

  Future<List<VideoItem>> _searchAllPages(String key, String sw) async {
    final all = <VideoItem>[];
    for (var page = 1; page <= _searchMaxPages; page++) {
      final parsed = await _searchSinglePage(
        key,
        sw,
        size: searchPageSize,
        page: page,
        timeout: const Duration(seconds: 25),
      );
      all.addAll(parsed.items);
      if (parsed.rawCount < _searchFullPage) break;
    }
    return all;
  }

  bool _matchesSearchCategory(
    VideoItem v, {
    required bool isSermon,
    required bool isWorship,
    required bool isPraiseCat,
  }) {
    if (isSermon || isWorship) {
      return isSermonCandidate(v) && SermonClassifier.isGeneralSermon(v);
    }
    if (isPraiseCat) return SermonTopics.isPraise(v) || _praiseUrl.hasMatch(v.url);
    return true;
  }

  /// Fast first-stage search (`list_qty=100`) so initial results appear in ~1s
  /// even when the full archive holds hundreds or thousands of matches.
  Future<({List<VideoItem> items, bool hasMoreArchive})> searchVideosQuick(
    String query, {
    String categoryKey = '',
  }) async {
    final cleaned = VideoSearchUtils.clean(query);
    if (cleaned.isEmpty) {
      return (items: const <VideoItem>[], hasMoreArchive: false);
    }

    final isSermon = categoryKey == 'SERMON';
    final isWorship = categoryKey == 'B139';
    final isPraiseCat = categoryKey == 'B140';
    final useGlobalSearch = categoryKey.isEmpty || isSermon || isWorship || isPraiseCat;

    final results = <VideoItem>[];
    var hasMoreArchive = false;

    if (useGlobalSearch) {
      final globalPage = await _searchSinglePage(
        'S000',
        cleaned,
        size: quickSearchPageSize,
        timeout: const Duration(seconds: 10),
      );
      hasMoreArchive = globalPage.rawCount >= _quickHasMoreThreshold;
      results.addAll(
        globalPage.items.where(
          (v) => _matchesSearchCategory(
            v,
            isSermon: isSermon,
            isWorship: isWorship,
            isPraiseCat: isPraiseCat,
          ),
        ),
      );
    } else {
      final catPage = await _searchSinglePage(
        categoryKey,
        cleaned,
        size: quickSearchPageSize,
        timeout: const Duration(seconds: 10),
      );
      hasMoreArchive = catPage.rawCount >= _quickHasMoreThreshold;
      results.addAll(
        catPage.items.where((v) => VideoSearchUtils.matches(v.title, cleaned)),
      );
    }

    if (results.isEmpty && !hasMoreArchive) {
      final anchor = VideoSearchUtils.anchor(cleaned);
      if (anchor.isNotEmpty && anchor != cleaned) {
        try {
          final anchorKey = useGlobalSearch ? 'S000' : categoryKey;
          final anchorPage = await _searchSinglePage(
            anchorKey,
            anchor,
            size: _anchorSearchPageSize,
            timeout: const Duration(seconds: 8),
          );
          results.addAll(anchorPage.items.where((v) {
            if (!VideoSearchUtils.matches(v.title, cleaned)) return false;
            return _matchesSearchCategory(
              v,
              isSermon: isSermon,
              isWorship: isWorship,
              isPraiseCat: isPraiseCat,
            );
          }));
        } catch (_) {
          // Anchor lookup is best-effort.
        }
      }
    }

    return (items: _dedupeSearchResults(results), hasMoreArchive: hasMoreArchive);
  }

  Future<List<VideoItem>> searchVideos(
    String query, {
    String categoryKey = '',
    int page = 1,
  }) async {
    final cleaned = VideoSearchUtils.clean(query);
    if (cleaned.isEmpty) return const [];
    // The full match set is returned on page 1 (see above).
    if (page > 1) return const [];

    // 5.26.190: tv_list.php only honors sw= when key=S000; category keys return
    // the full category ignoring sw=. Always query S000 for global/sermon/worship/praise
    // search and apply client-side title/category filtering for category endpoints.
    final isSermon = categoryKey == 'SERMON';
    final isWorship = categoryKey == 'B139';
    final isPraiseCat = categoryKey == 'B140';
    final useGlobalSearch = categoryKey.isEmpty || isSermon || isWorship || isPraiseCat;

    final results = <VideoItem>[];
    if (useGlobalSearch) {
      final rawGlobal = await _searchAllPages('S000', cleaned);
      results.addAll(
        rawGlobal.where(
          (v) => _matchesSearchCategory(
            v,
            isSermon: isSermon,
            isWorship: isWorship,
            isPraiseCat: isPraiseCat,
          ),
        ),
      );
    }

    if (categoryKey.isNotEmpty && !isSermon) {
      try {
        final rawCat = await _searchAllPages(categoryKey, cleaned);
        results.addAll(
          rawCat.where((v) {
            if (!VideoSearchUtils.matches(v.title, cleaned)) return false;
            if (isWorship &&
                (SermonTopics.isPraise(v) ||
                    !SermonClassifier.isGeneralSermon(v))) {
              return false;
            }
            return true;
          }),
        );
      } catch (_) {
        if (!useGlobalSearch) rethrow;
      }
    }

    final anchor = VideoSearchUtils.anchor(cleaned);
    if (results.length < _anchorFallbackThreshold &&
        anchor.isNotEmpty &&
        anchor != cleaned) {
      try {
        final anchorKey = useGlobalSearch ? 'S000' : categoryKey;
        final anchorPage = await _searchSinglePage(
          anchorKey,
          anchor,
          size: _anchorSearchPageSize,
          timeout: const Duration(seconds: 8),
        );
        results.addAll(anchorPage.items.where((v) {
          if (!VideoSearchUtils.matches(v.title, cleaned)) return false;
          return _matchesSearchCategory(
            v,
            isSermon: isSermon,
            isWorship: isWorship,
            isPraiseCat: isPraiseCat,
          );
        }));
      } catch (_) {
        // Anchor lookup is best-effort.
      }
    }

    return _dedupeSearchResults(results);
  }

  /// 5.26.195: dedupe by stream URL or seq, newest first.
  List<VideoItem> _dedupeSearchResults(List<VideoItem> items) {
    final seenUrls = <String>{};
    final seenSeqs = <String>{};
    final out = <VideoItem>[];
    for (final item in items) {
      if (item.url.isNotEmpty && !seenUrls.add(item.url)) continue;
      if (item.seq.isNotEmpty && !seenSeqs.add(item.seq)) continue;
      out.add(item);
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return List<VideoItem>.unmodifiable(out);
  }

  Future<List<String>> fetchSearchTrends() async {
    final uri = Uri.parse(trendsEndpoint);
    if (uri.scheme != 'https' || uri.path != '/v1/trends' || uri.host.isEmpty) {
      throw const FormatException('잘못된 인기 검색어 주소');
    }
    final res = await _client
        .get(uri, headers: {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 7));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException('인기 검색어 HTTP ${res.statusCode}');
    }
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const [];
    final rawTerms = decoded['terms'];
    if (rawTerms is! List) return const [];
    final result = <String>[];
    for (final item in rawTerms) {
      if (result.length >= 10) break;
      final term = item is String ? item.trim() : '';
      if (_trendTerm.hasMatch(term)) result.add(term);
    }
    return result;
  }

  static String publicTrendTerm(String title, String query) {
    final cleaned = VideoSearchUtils.clean(query);
    if (!_trendTerm.hasMatch(cleaned) || !VideoSearchUtils.matches(title, cleaned)) {
      return '';
    }
    final buf = StringBuffer();
    for (final rune in cleaned.runes) {
      final ch = String.fromCharCode(rune);
      if (ch == ' ') continue;
      if (buf.isNotEmpty) buf.write(r'[\s\u00A0]*');
      buf.write(RegExp.escape(ch));
    }
    if (buf.isEmpty) return '';
    final match = RegExp(buf.toString(), caseSensitive: false).firstMatch(title);
    if (match == null) return '';
    final label = VideoSearchUtils.clean(match.group(0) ?? '');
    return _trendTerm.hasMatch(label) ? label : '';
  }

  Future<void> voteSearchTrend(String term, String clientId) async {
    if (!_trendTerm.hasMatch(term) || clientId.isEmpty) return;
    final uri = Uri.parse(trendsEndpoint);
    try {
      await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'term': term, 'client': clientId}),
          )
          .timeout(const Duration(seconds: 7));
    } catch (_) {
      // Best-effort anonymous aggregation.
    }
  }

  Future<bool> sendUsageHeartbeat(String clientId, String version, String kstDay) async {
    if (clientId.isEmpty || version.isEmpty || kstDay.isEmpty) return false;
    final base = trendsEndpoint.endsWith('/v1/trends')
        ? trendsEndpoint.substring(0, trendsEndpoint.length - '/v1/trends'.length)
        : '';
    if (base.isEmpty) return false;
    try {
      final res = await _client
          .post(
            Uri.parse('$base/v1/heartbeat'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'client': clientId, 'version': version, 'day': kstDay}),
          )
          .timeout(const Duration(seconds: 7));
      return res.statusCode == 204;
    } catch (_) {
      return false;
    }
  }

  Future<({List<YbsVideo> videos, int lastPage})> fetchYbsSection(
    YbsSection section, {
    int page = 1,
  }) async {
    final html = await _getOfficialYbsHtml(YbsCatalog.listUrl(section, page));
    return (
      videos: YbsCatalog.parseList(html, section.code),
      lastPage: YbsCatalog.lastPage(html, section.code),
    );
  }

  Future<List<YbsVideo>> searchYbs(String query, {int page = 1}) async {
    final html = await _getOfficialYbsHtml(YbsCatalog.searchUrl(query, page));
    return YbsCatalog.parseList(html, null);
  }

  Future<String> resolveYbsStream(String pageUrl) async {
    if (!YbsCatalog.isOfficialUrl(pageUrl)) {
      throw const FormatException('허용되지 않은 YBSTV 주소');
    }
    final html = await _getOfficialYbsHtml(pageUrl);
    final stream = YbsCatalog.streamUrl(html);
    if (stream == null || stream.isEmpty) {
      throw const ApiException('영상 주소를 찾지 못했어요');
    }
    return stream;
  }

  static String keyForTitle(String category) {
    if (category.contains('찬양')) return 'B140';
    if (category.contains('다시')) return 'R000';
    return 'B139';
  }

  List<VideoItem> _flattenGroups(
    Object? rawGroups, {
    String fallbackCategory = '',
  }) {
    if (rawGroups is! List) return const [];
    final videos = <VideoItem>[];
    for (final group in rawGroups) {
      if (group is! Map<String, dynamic>) continue;
      final arr = group['videos'];
      if (arr is! List) continue;
      for (final rawVideo in arr) {
        final parsed = _parseVideoMap(rawVideo, fallbackCategory: fallbackCategory);
        if (parsed != null) videos.add(parsed);
      }
    }
    return videos;
  }

  List<VideoItem> _parseVideoList(List<dynamic> rawList) {
    final videos = <VideoItem>[];
    for (final item in rawList) {
      final parsed = _parseVideoMap(item);
      if (parsed != null) videos.add(parsed);
    }
    return _dedupeVideos(videos);
  }

  VideoItem? _parseVideoMap(Object? raw, {String fallbackCategory = ''}) =>
      _parseVideoItemMap(raw, fallbackCategory: fallbackCategory);

  List<VideoItem> _dedupeVideos(List<VideoItem> items) {
    final seen = <String>{};
    return items.where((item) => seen.add(item.url)).toList(growable: false);
  }

  bool _isHttpUrl(String value) => _isValidHttpUrl(value);

  Future<String> _getApi(
    String pathAndQuery, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final uri = Uri.parse('$httpsApi$pathAndQuery');
    final res = await _client.get(
      uri,
      headers: const {
        'User-Agent': 'YonseiChurchMobile/1.0 Flutter',
        'Accept': 'application/json',
      },
    ).timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException('서버 HTTP ${res.statusCode}');
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  Future<String> _getOfficialYbsHtml(String url) async {
    var current = Uri.parse(url);
    for (var hop = 0; hop < 4; hop++) {
      if (!YbsCatalog.isOfficialUrl(current.toString())) {
        throw const ApiException('허용되지 않은 YBSTV 주소');
      }
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers['User-Agent'] =
            'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36'
        ..headers['Accept'] = 'text/html,application/xhtml+xml';
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 12));
      final status = streamed.statusCode;
      if (status >= 300 && status < 400) {
        final location = streamed.headers['location'];
        if (location == null || location.isEmpty) {
          throw ApiException('YBSTV 리다이렉트 오류 HTTP $status');
        }
        current = current.resolve(location);
        continue;
      }
      if (status < 200 || status >= 300) {
        throw ApiException('YBSTV HTTP $status');
      }
      final bytes = await streamed.stream.toBytes();
      return utf8.decode(bytes, allowMalformed: true);
    }
    throw const ApiException('YBSTV 페이지 이동이 너무 많습니다');
  }
}
