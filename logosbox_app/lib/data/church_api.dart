import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'video_search_utils.dart';
import 'ybs_catalog.dart';

class ChurchApi {
  ChurchApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const String httpsApi = 'https://app.yonsei.or.kr/pro/';
  static const String ctsLiveUrl = 'https://video.cdn.cts.tv/index.m3u8';
  static const String ctsLiveTitle = 'CTS 기독교TV';
  static const String trendsEndpoint =
      'https://logosbox-search-trends.search-trends.workers.dev/v1/trends';

  static final RegExp _trendTerm = RegExp(r'^[\p{L} ]{2,36}$', unicode: true);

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
    return LiveStatus(
      open: valid,
      url: valid ? url : '',
      message: message.isEmpty ? '방송 시작 대기' : message,
    );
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
  }) async {
    final endpoint =
        'tv_list.php?mt=&pg=$page&key=${Uri.encodeQueryComponent(key)}&list_qty=$size';
    final text = await _getApi(endpoint);
    final decoded = jsonDecode(text);
    if (decoded is! List) return const [];
    return _parseVideoList(decoded);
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

  Future<List<VideoItem>> searchVideos(
    String query, {
    String categoryKey = '',
    int page = 1,
  }) async {
    final cleaned = VideoSearchUtils.clean(query);
    if (cleaned.isEmpty) return const [];
    final effectiveKey = categoryKey.isEmpty ? 'S000' : categoryKey;
    final endpoint =
        'tv_list.php?mt=&pg=$page&key=${Uri.encodeQueryComponent(effectiveKey)}'
        '&sw=${Uri.encodeQueryComponent(cleaned)}&list_qty=${categoryKey.isEmpty ? 50 : 100}';
    final direct = _parseVideoList(jsonDecode(await _getApi(endpoint)) as List? ?? const []);

    final anchor = VideoSearchUtils.anchor(cleaned);
    if (anchor.isEmpty || anchor == cleaned) {
      return _dedupeVideos(direct);
    }

    try {
      final anchorEndpoint =
          'tv_list.php?mt=&pg=1&key=${Uri.encodeQueryComponent(effectiveKey)}'
          '&sw=${Uri.encodeQueryComponent(anchor)}&list_qty=50';
      final rawAnchor = _parseVideoList(
        jsonDecode(await _getApi(anchorEndpoint)) as List? ?? const [],
      );
      final extra = rawAnchor.where(
        (v) => VideoSearchUtils.matches(v.title, cleaned),
      );
      return _dedupeVideos([...direct, ...extra]);
    } catch (_) {
      return _dedupeVideos(direct);
    }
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

  VideoItem? _parseVideoMap(Object? raw, {String fallbackCategory = ''}) {
    if (raw is! Map<String, dynamic>) return null;
    final title = (raw['title'] as String? ?? '').trim();
    final url = (raw['url'] as String? ?? '').trim();
    if (title.isEmpty || !_isHttpUrl(url)) return null;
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

  List<VideoItem> _dedupeVideos(List<VideoItem> items) {
    final seen = <String>{};
    return items.where((item) => seen.add(item.url)).toList(growable: false);
  }

  bool _isHttpUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return false;
    }
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'https' || scheme == 'http';
  }

  Future<String> _getApi(String pathAndQuery) async {
    final uri = Uri.parse('$httpsApi$pathAndQuery');
    final res = await _client.get(
      uri,
      headers: const {
        'User-Agent': 'YonseiChurchMobile/1.0 Flutter',
        'Accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 12));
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
