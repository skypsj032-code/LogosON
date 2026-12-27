import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/church_api.dart';
import '../data/models.dart';
import '../services/native_bridge.dart';
import 'network_guard.dart';

/// 5.26.210: Wi-Fi only automatic download of the newest unsaved sermons.
class AutoDownloadService extends ChangeNotifier {
  AutoDownloadService._();
  static final AutoDownloadService instance = AutoDownloadService._();

  static const String enabledKey = 'logoson_auto_download_wifi_210';
  static const String maxKeepKey = 'logoson_auto_download_max_keep_210';
  static const String trackedKey = 'logoson_auto_download_tracked_210';
  static const int defaultMaxKeep = 5;

  static final bool inFlutterTest = Platform.environment.containsKey('FLUTTER_TEST');

  static const MethodChannel _bridge = MethodChannel('com.church.logosbox/native_engine');

  bool _enabled = false;
  int _maxKeep = defaultMaxKeep;
  bool _loaded = false;
  bool _running = false;
  String lastResult = '';

  bool get enabled => _enabled;
  int get maxKeep => _maxKeep;
  bool get loaded => _loaded;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(enabledKey) ?? false;
      _maxKeep = prefs.getInt(maxKeepKey) ?? defaultMaxKeep;
      if (_maxKeep < 1) _maxKeep = defaultMaxKeep;
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(enabledKey, value);
    } catch (_) {}
    notifyListeners();
  }

  /// Direct numeric input only. Returns false for invalid values.
  Future<bool> setMaxKeep(String input) async {
    final n = int.tryParse(input.trim());
    if (n == null || n < 1 || n > 999) return false;
    _maxKeep = n;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(maxKeepKey, n);
    } catch (_) {}
    notifyListeners();
    return true;
  }

  /// Picks newest sermons not yet saved/queued, limited by the max keep count.
  static List<VideoItem> pickCandidates({
    required List<VideoItem> latest,
    required Set<String> savedNames,
    required Set<String> queuedTitles,
    required int alreadyAutoDownloaded,
    required int maxKeep,
  }) {
    final room = maxKeep - alreadyAutoDownloaded;
    if (room <= 0) return const [];
    final out = <VideoItem>[];
    for (final v in latest) {
      if (out.length >= room) break;
      if (!ChurchApi.isSermonCandidate(v)) continue;
      final title = v.title.trim().toLowerCase();
      if (title.isEmpty) continue;
      final saved = savedNames.any((n) => n.contains(title));
      if (saved || queuedTitles.contains(title)) continue;
      out.add(v);
    }
    return out;
  }

  /// Runs once at startup (skipped in widget tests) and when the toggle turns on.
  Future<int> runIfDue({
    required ChurchApi api,
    required NativeBridge bridge,
    bool force = false,
  }) async {
    if (inFlutterTest && !force) return 0;
    if (_running) return 0;
    if (!_loaded) await load();
    if (!_enabled) return 0;
    _running = true;
    try {
      final net = await NetworkGuard.instance.networkType();
      if (net != 'wifi') {
        lastResult = 'Wi-Fi에 연결되면 자동으로 받아요.';
        return 0;
      }
      final prefs = await SharedPreferences.getInstance();
      final tracked = (prefs.getStringList(trackedKey) ?? <String>[]).toList();
      final savedNames = <String>{};
      try {
        final rows = await bridge.listRecordings() ?? const <Map<Object?, Object?>>[];
        for (final r in rows) {
          final name = r['name']?.toString().toLowerCase() ?? '';
          if (name.isNotEmpty) savedNames.add(name);
        }
      } catch (_) {}
      final queued = <String>{};
      try {
        final rows = await _bridge.invokeListMethod<Map<Object?, Object?>>('listDownloadQueue') ??
            const <Map<Object?, Object?>>[];
        for (final r in rows) {
          final t = r['title']?.toString().trim().toLowerCase() ?? '';
          if (t.isNotEmpty) queued.add(t);
        }
      } catch (_) {}
      // Count tracked auto-downloads that still exist in 보관함.
      final stillThere = tracked.where((t) => savedNames.any((n) => n.contains(t))).toList();
      final latest = await api.fetchCategoryPage('B139', page: 1, size: 30);
      final picks = pickCandidates(
        latest: latest,
        savedNames: savedNames,
        queuedTitles: queued,
        alreadyAutoDownloaded: stillThere.length,
        maxKeep: _maxKeep,
      );
      var started = 0;
      for (final v in picks) {
        try {
          await _bridge.invokeMethod<String>('queueDownload', {
            'url': v.url,
            'title': v.title,
            'date': v.date,
            'seq': v.seq,
            'alternate': v.detailUrl,
            'thumbnail': v.thumbnail,
            'audio': false,
          });
          stillThere.add(v.title.trim().toLowerCase());
          started++;
        } catch (_) {}
      }
      await prefs.setStringList(trackedKey, stillThere);
      lastResult = started == 0 ? '새로 받을 설교가 없어요.' : '새 설교 $started편을 받기 시작했어요.';
      return started;
    } catch (_) {
      lastResult = '자동 다운로드를 확인하지 못했어요.';
      return 0;
    } finally {
      _running = false;
    }
  }
}
