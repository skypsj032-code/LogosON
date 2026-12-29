import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';

/// 5.26.199: extensible on-disk cache for large catalogs (예배 다시보기 B139
/// archive today; e.g. 성경대학 playlists later).
///
/// Each catalog is one compact JSON file `<name>.json` in the app's temp/cache
/// directory. Under `flutter test` (FLUTTER_TEST) the same JSON is kept in
/// SharedPreferences instead, so tests stay isolated and never touch disk.
class CatalogCacheService {
  CatalogCacheService._();

  static final CatalogCacheService instance = CatalogCacheService._();

  /// Test hook: force a directory (null = default).
  static Directory? debugDirectory;

  /// Optional persistent app-private directory so OS cache pruning won't wipe catalogs.
  static Directory? persistentDirectory;

  static void setPersistentDirectory(Directory dir) {
    persistentDirectory = dir;
  }

  static bool get _inTest =>
      Platform.environment.containsKey('FLUTTER_TEST') && debugDirectory == null;

  static String prefsKey(String name) => 'logoson.catalog_cache.$name';

  File _file(String name) =>
      File('${(debugDirectory ?? persistentDirectory ?? Directory.systemTemp).path}/$name.json');

  Future<String?> readRaw(String name) async {
    try {
      if (_inTest) {
        final prefs = await SharedPreferences.getInstance();
        return prefs.getString(prefsKey(name));
      }
      final file = _file(name);
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<bool> writeRaw(String name, String raw) async {
    try {
      if (_inTest) {
        final prefs = await SharedPreferences.getInstance();
        return await prefs.setString(prefsKey(name), raw);
      }
      final file = _file(name);
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(raw, flush: true);
      await tmp.rename(file.path);
      return true;
    } catch (e) {
      debugPrint('CatalogCacheService.writeRaw($name) failed: $e');
      return false;
    }
  }

  Future<void> clear(String name) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(prefsKey(name));
      if (!_inTest) {
        final file = _file(name);
        if (await file.exists()) await file.delete();
      }
    } catch (_) {}
  }

  Future<CatalogCacheStats> stats(String name) async {
    final raw = await readRaw(name);
    if (raw == null || raw.isEmpty) return const CatalogCacheStats(count: 0, bytes: 0, complete: false);
    var count = 0;
    var complete = false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final items = decoded['items'];
        if (items is List) count = items.length;
        complete = decoded['complete'] == true;
      }
    } catch (_) {}
    return CatalogCacheStats(count: count, bytes: utf8.encode(raw).length, complete: complete);
  }
}

class CatalogCacheStats {
  const CatalogCacheStats({required this.count, required this.bytes, required this.complete});

  final int count;
  final int bytes;
  final bool complete;

  bool get exists => count > 0;

  String get megabytes => (bytes / (1024 * 1024)).toStringAsFixed(1);

  static String formatCount(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }
}

/// B139 archive cache built on [CatalogCacheService].
class SermonArchiveDiskCache {
  const SermonArchiveDiskCache._();

  static const String name = 'b139_archive_v1';
  static const Duration maxAge = Duration(days: 7);

  /// Bumped whenever the stored archive changes, so status chips can refresh.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<SermonArchiveSnapshot?> load() async {
    try {
      final raw = await CatalogCacheService.instance.readRaw(name);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final list = decoded['items'];
      if (list is! List) return null;
      final items = <VideoItem>[];
      for (final e in list) {
        if (e is! Map) continue;
        final url = (e['url'] as String?) ?? '';
        if (url.isEmpty) continue;
        items.add(VideoItem(
          title: (e['title'] as String?) ?? '',
          date: (e['date'] as String?) ?? '',
          url: url,
          thumbnail: (e['thumbnail'] as String?) ?? '',
          seq: (e['seq'] as String?) ?? '',
          category: (e['category'] as String?) ?? '',
        ));
      }
      if (items.isEmpty) return null;
      return SermonArchiveSnapshot(
        items: items,
        savedAtMs: (decoded['savedAtMs'] as num?)?.toInt() ?? 0,
        complete: decoded['complete'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(List<VideoItem> items, {required bool complete}) async {
    if (items.isEmpty) return;
    final payload = jsonEncode({
      'savedAtMs': DateTime.now().millisecondsSinceEpoch,
      'complete': complete,
      'items': [
        for (final v in items)
          {
            'seq': v.seq,
            'title': v.title,
            'date': v.date,
            'url': v.url,
            'thumbnail': v.thumbnail,
            if (v.category.isNotEmpty) 'category': v.category,
          },
      ],
    });
    await CatalogCacheService.instance.writeRaw(name, payload);
    revision.value++;
  }

  static Future<CatalogCacheStats> stats() => CatalogCacheService.instance.stats(name);

  static Future<void> clear() async {
    await CatalogCacheService.instance.clear(name);
    revision.value++;
  }
}

class SermonArchiveSnapshot {
  const SermonArchiveSnapshot({
    required this.items,
    required this.savedAtMs,
    required this.complete,
  });

  final List<VideoItem> items;
  final int savedAtMs;
  final bool complete;

  bool get isStale =>
      DateTime.now().millisecondsSinceEpoch - savedAtMs >
      SermonArchiveDiskCache.maxAge.inMilliseconds;
}
