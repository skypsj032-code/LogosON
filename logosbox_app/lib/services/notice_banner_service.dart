import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'worker_config_214.dart';

/// 5.26.208: emergency 1-line notice banner on Home.
const String kNoticeUrl = 'https://skypsj032-code.github.io/LogosON/notice.json';
const String kNoticeDismissedPrefKey = 'logosbox.notice_dismissed_id';

class NoticeBanner {
  const NoticeBanner({
    required this.id,
    required this.active,
    required this.text,
    this.url = '',
  });

  final String id;
  final bool active;
  final String text;
  final String url;

  static const NoticeBanner inactive = NoticeBanner(id: '', active: false, text: '');

  static NoticeBanner parse(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return inactive;
      final activeRaw = decoded['active'];
      final active = activeRaw == true || activeRaw == 'true' || activeRaw == 1;
      return NoticeBanner(
        id: (decoded['id'] ?? '').toString().trim(),
        active: active,
        text: (decoded['text'] ?? '').toString().replaceAll(RegExp(r'\s+'), ' ').trim(),
        url: (decoded['url'] ?? '').toString().trim(),
      );
    } catch (_) {
      return inactive;
    }
  }

  /// Visible only when active, with text, and this id was not dismissed.
  bool visibleWith(String? dismissedId) {
    if (!active || text.isEmpty) return false;
    if (id.isNotEmpty && dismissedId != null && dismissedId == id) return false;
    return true;
  }
}

class NoticeBannerService {
  NoticeBannerService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  /// Non-blocking fetch; offline or errors mean "no banner".
  Future<NoticeBanner> fetch({String url = kNoticeUrl}) async {
    // 5.26.214: when WORKER_BASE_URL is set, ask the Worker first and fall back
    // to the GitHub Pages notice on any failure or inactive notice.
    final worker = url == kNoticeUrl ? workerEndpoint('/api/notice') : null;
    if (worker != null) {
      final fromWorker = await _fetchOne(worker.toString());
      if (fromWorker.active && fromWorker.text.isNotEmpty) return fromWorker;
    }
    return _fetchOne(url);
  }

  Future<NoticeBanner> _fetchOne(String url) async {
    try {
      final res = await _client
          .get(Uri.parse(url), headers: const {'Cache-Control': 'no-cache'})
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return NoticeBanner.inactive;
      return NoticeBanner.parse(utf8.decode(res.bodyBytes));
    } catch (_) {
      return NoticeBanner.inactive;
    }
  }

  Future<String?> dismissedId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(kNoticeDismissedPrefKey);
  }

  Future<void> dismiss(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kNoticeDismissedPrefKey, id.isEmpty ? '__dismissed__' : id);
  }
}
