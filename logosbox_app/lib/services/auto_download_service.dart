import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/church_api.dart';
import '../data/models.dart';
import '../data/sermon_classifier.dart';
import '../services/native_bridge.dart';
import 'network_guard.dart';

/// 5.26.210: Wi-Fi only automatic download of the newest unsaved sermons.
class AutoDownloadService extends ChangeNotifier {
  AutoDownloadService._();
  static final AutoDownloadService instance = AutoDownloadService._();

  static const String enabledKey = 'logoson_auto_download_wifi_210';
  static const String maxKeepKey = 'logoson_auto_download_max_keep_210';
  static const String trackedKey = 'logoson_auto_download_tracked_210';
  static const String audioOnlyKey = 'logoson_auto_download_audio_only_215';
  static const String autoCleanKey = 'logoson_auto_download_auto_clean_215';
  static const int defaultMaxKeep = 5;

  static final bool inFlutterTest = Platform.environment.containsKey('FLUTTER_TEST');

  static const MethodChannel _bridge = MethodChannel('com.church.logosbox/native_engine');
  static const MethodChannel _jobChannel = MethodChannel('logoson/auto-download');

  bool _enabled = false;
  int _maxKeep = defaultMaxKeep;
  bool _audioOnly = false;
  bool _autoClean = true;
  bool _loaded = false;
  bool _running = false;
  String lastResult = '';

  bool get enabled => _enabled;
  int get maxKeep => _maxKeep;
  bool get audioOnly => _audioOnly;
  bool get autoClean => _autoClean;
  bool get loaded => _loaded;

  Future<void> _syncNativeSchedule() async {
    if (inFlutterTest || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _jobChannel.invokeMethod<bool>('syncConfig', {
        'enabled': _enabled,
        'maxKeep': _maxKeep,
        'audioOnly': _audioOnly,
        'autoClean': _autoClean,
      });
    } catch (_) {}
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(enabledKey) ?? false;
      _maxKeep = prefs.getInt(maxKeepKey) ?? defaultMaxKeep;
      if (_maxKeep < 1) _maxKeep = defaultMaxKeep;
      _audioOnly = prefs.getBool(audioOnlyKey) ?? false;
      _autoClean = prefs.getBool(autoCleanKey) ?? true;
    } catch (_) {}
    _loaded = true;
    notifyListeners();
    await _syncNativeSchedule();
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(enabledKey, value);
    } catch (_) {}
    notifyListeners();
    await _syncNativeSchedule();
  }

  Future<void> setAudioOnly(bool value) async {
    _audioOnly = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(audioOnlyKey, value);
    } catch (_) {}
    notifyListeners();
    await _syncNativeSchedule();
  }

  Future<void> setAutoClean(bool value) async {
    _autoClean = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(autoCleanKey, value);
    } catch (_) {}
    notifyListeners();
    await _syncNativeSchedule();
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
    await _syncNativeSchedule();
    return true;
  }

  /// Builds a stable tracking token for an auto-downloaded sermon.
  /// Uses `seq:<id>` when available so similar titles never collide.
  static String trackedTokenFor(VideoItem v) {
    final seq = v.seq.trim().toLowerCase();
    if (seq.isNotEmpty) return 'seq:$seq';
    return v.title.trim().toLowerCase();
  }

  /// Checks whether a tracked token matches a saved filename (or optional seq).
  static bool matchesTracked(String tracked, String savedNameLower, {String savedSeq = ''}) {
    final t = tracked.trim().toLowerCase();
    if (t.isEmpty) return false;
    if (t.startsWith('seq:')) {
      final seq = t.substring(4).trim();
      if (seq.isEmpty) return false;
      final itemSeq = savedSeq.trim().toLowerCase();
      if (itemSeq.isNotEmpty) return itemSeq == seq;
      return savedNameLower.contains(seq);
    }
    return savedNameLower.contains(t);
  }

  /// Selects tracked auto-downloaded URIs to delete so [remaining + incomingCount <= maxKeep].
  /// Completed items are pruned first (oldest first), then remaining oldest tracked items.
  /// Manual recordings not present in [trackedOrder] are never returned.
  static List<String> pickPruneTargets({
    required List<String> trackedOrder,
    required Map<String, String> savedNameToUri,
    required Set<String> completedNames,
    required int maxKeep,
    required int incomingCount,
    Map<String, String> savedUriToSeq = const {},
  }) {
    final matched = <({String tracked, String savedName, String uri, bool completed})>[];
    final seenUris = <String>{};
    for (final rawTracked in trackedOrder) {
      final t = rawTracked.trim().toLowerCase();
      if (t.isEmpty) continue;
      for (final entry in savedNameToUri.entries) {
        final name = entry.key.toLowerCase();
        final seq = savedUriToSeq[entry.value] ?? '';
        if (!matchesTracked(t, name, savedSeq: seq) || !seenUris.add(entry.value)) continue;
        final done = completedNames.any((c) => name.contains(c.toLowerCase()));
        matched.add((tracked: t, savedName: name, uri: entry.value, completed: done));
        break;
      }
    }
    final overflow = (matched.length + incomingCount) - maxKeep;
    if (overflow <= 0) return const [];
    final completed = matched.where((m) => m.completed).toList();
    final unfinished = matched.where((m) => !m.completed).toList();
    final ordered = [...completed, ...unfinished];
    return ordered.take(overflow).map((m) => m.uri).toList(growable: false);
  }

  /// Picks newest sermons not yet saved/queued, limited by the max keep count.
  static List<VideoItem> pickCandidates({
    required List<VideoItem> latest,
    required Set<String> savedNames,
    required Set<String> queuedTitles,
    required int alreadyAutoDownloaded,
    required int maxKeep,
    Set<String> savedSeqs = const {},
    Set<String> queuedSeqs = const {},
  }) {
    final room = maxKeep - alreadyAutoDownloaded;
    if (room <= 0) return const [];
    final out = <VideoItem>[];
    for (final v in latest) {
      if (out.length >= room) break;
      if (!ChurchApi.isSermonCandidate(v) ||
          !SermonClassifier.isGeneralSermon(v)) {
        continue;
      }
      final title = v.title.trim().toLowerCase();
      final seq = v.seq.trim().toLowerCase();
      if (title.isEmpty) continue;
      final savedBySeq = seq.isNotEmpty && savedSeqs.contains(seq);
      final savedByName = savedNames.any((n) => n.contains(title));
      final queuedBySeq = seq.isNotEmpty && queuedSeqs.contains(seq);
      if (savedBySeq || savedByName || queuedBySeq || queuedTitles.contains(title)) continue;
      out.add(v);
    }
    return out;
  }

  /// Runs once at startup (skipped in widget tests) and when the toggle turns on.
  Future<int> runIfDue({
    required ChurchApi api,
    required NativeBridge bridge,
    Set<String> completedNames = const {},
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
      final savedNameToUri = <String, String>{};
      final savedSeqs = <String>{};
      final savedUriToSeq = <String, String>{};
      try {
        final rows = await bridge.listRecordings() ?? const <Map<Object?, Object?>>[];
        for (final r in rows) {
          final name = r['name']?.toString().toLowerCase() ?? '';
          final uri = r['uri']?.toString() ?? '';
          final seq = r['seq']?.toString().trim().toLowerCase() ?? '';
          final imported = r['origin']?.toString() == 'imported';
          final legacy = r['legacy'] == true || (r['external'] == true && !imported);
          if (seq.isNotEmpty) {
            savedSeqs.add(seq);
            if (uri.isNotEmpty) savedUriToSeq[uri] = seq;
          }
          if (name.isNotEmpty) {
            savedNames.add(name);
            if (uri.isNotEmpty && !legacy) savedNameToUri[name] = uri;
          }
        }
      } catch (_) {
        lastResult = '보관함 목록을 확인하지 못해 자동 다운로드를 건너뛰었어요.';
        return 0;
      }
      final queued = <String>{};
      final queuedSeqs = <String>{};
      try {
        final rows = await _bridge.invokeListMethod<Map<Object?, Object?>>('listDownloadQueue') ??
            const <Map<Object?, Object?>>[];
        for (final r in rows) {
          final t = r['title']?.toString().trim().toLowerCase() ?? '';
          final seq = r['seq']?.toString().trim().toLowerCase() ?? '';
          if (t.isNotEmpty) queued.add(t);
          if (seq.isNotEmpty) queuedSeqs.add(seq);
        }
      } catch (_) {
        lastResult = '다운로드 대기열을 확인하지 못해 자동 다운로드를 건너뛰었어요.';
        return 0;
      }
      // Count tracked auto-downloads that still exist in 보관함.
      final stillThere = tracked
          .where((t) => savedNameToUri.entries
              .any((e) => matchesTracked(t, e.key, savedSeq: savedUriToSeq[e.value] ?? '')))
          .toList();
      final latest = await api.fetchCategoryPage('B139', page: 1, size: 100);
      final picks = pickCandidates(
        latest: latest,
        savedNames: savedNames,
        queuedTitles: queued,
        savedSeqs: savedSeqs,
        queuedSeqs: queuedSeqs,
        alreadyAutoDownloaded: _autoClean ? 0 : stillThere.length,
        maxKeep: _maxKeep,
      );
      // Queue new downloads BEFORE pruning old files so a failed request never deletes existing sermons.
      var started = 0;
      var failed = 0;
      final addedTokens = <String>[];
      for (final v in picks) {
        try {
          await _bridge.invokeMethod<String>('queueDownload', {
            'url': v.url,
            'title': v.title,
            'date': v.date,
            'seq': v.seq,
            'alternate': v.detailUrl,
            'thumbnail': v.thumbnail,
            'audio': _audioOnly,
          });
          addedTokens.add(trackedTokenFor(v));
          started++;
        } catch (_) {
          failed++;
        }
      }
      // Prune only after new downloads are safely queued, matching the actual started count.
      if (_autoClean && started > 0 && stillThere.isNotEmpty) {
        final pruneUris = pickPruneTargets(
          trackedOrder: stillThere,
          savedNameToUri: savedNameToUri,
          savedUriToSeq: savedUriToSeq,
          completedNames: completedNames,
          maxKeep: _maxKeep,
          incomingCount: started,
        );
        final deletedNames = <String>{};
        final deletedSeqs = <String>{};
        for (final uri in pruneUris) {
          final ok = await bridge.deleteRecording(uri);
          if (ok) {
            final seq = savedUriToSeq[uri];
            if (seq != null && seq.isNotEmpty) deletedSeqs.add(seq);
            for (final entry in savedNameToUri.entries) {
              if (entry.value == uri) {
                deletedNames.add(entry.key);
                savedNames.remove(entry.key);
              }
            }
          }
        }
        if (deletedNames.isNotEmpty || deletedSeqs.isNotEmpty) {
          stillThere.removeWhere((t) =>
              deletedNames.any((n) => matchesTracked(t, n)) ||
              (t.startsWith('seq:') && deletedSeqs.contains(t.substring(4).trim())));
        }
      }
      stillThere.addAll(addedTokens);
      await prefs.setStringList(trackedKey, stillThere);
      if (failed > 0 && started == 0) {
        lastResult = '새 설교 다운로드를 시작하지 못했어요. ($failed편 실패)';
      } else if (failed > 0) {
        lastResult = '새 설교 $started편을 받기 시작했어요. ($failed편 실패)';
      } else {
        lastResult = started == 0 ? '새로 받을 설교가 없어요.' : '새 설교 $started편을 받기 시작했어요.';
      }
      return started;
    } catch (_) {
      lastResult = '자동 다운로드를 확인하지 못했어요.';
      return 0;
    } finally {
      _running = false;
    }
  }
}
