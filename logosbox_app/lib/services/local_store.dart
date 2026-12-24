import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';
import '../data/video_search_utils.dart';

class LocalStore {
  LocalStore(this._prefs);

  final SharedPreferences _prefs;

  static const _kThemeMode = 'logosbox.theme_mode';
  static const _kHomeOrder = 'logosbox.home_order';
  static const _kHomeHidden = 'logosbox.home_hidden';
  static const _kRecentSearches = 'logosbox.recent_searches';
  static const _kResumeMap = 'logosbox.resume_map';
  static const _kGuideFontSize = 'logosbox.guide_font_size';
  static const _kAmbientPlayerBg = 'logosbox.ambient_player_bg';
  static const _kAutoPlayNext = 'autoplay_next_related';
  static const _kUserPlaylists = 'logosbox.user_playlists';
  static const _kTrendClient = 'logosbox.trend_client_id';
  static const _kTrendRotatedMs = 'logosbox.trend_client_rotated_ms';
  static const _kHeartbeatDay = 'logosbox.usage_heartbeat_day';
  static const _kBookmarks = 'logosbox.sermon_bookmarks';
  static const _kPlaybackSpeed = 'logosbox.playback_speed';

  static const playbackSpeeds = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  Future<String> trendClientId() async {
    const sevenDaysMs = 7 * 24 * 60 * 60 * 1000;
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = _prefs.getString(_kTrendClient) ?? '';
    final rotated = _prefs.getInt(_kTrendRotatedMs) ?? 0;
    if (existing.isNotEmpty && now >= rotated && now - rotated < sevenDaysMs) {
      return existing;
    }
    final rng = Random.secure();
    String hex(int bytes) =>
        List.generate(bytes, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final id = '${hex(4)}-${hex(2)}-4${hex(2).substring(1)}-${hex(2)}-${hex(6)}';
    await _prefs.setString(_kTrendClient, id);
    await _prefs.setInt(_kTrendRotatedMs, now);
    return id;
  }

  String loadLastHeartbeatDay() => _prefs.getString(_kHeartbeatDay) ?? '';

  Future<void> saveLastHeartbeatDay(String day) => _prefs.setString(_kHeartbeatDay, day);

  static Future<LocalStore> open() async {
    final prefs = await SharedPreferences.getInstance();
    const done = 'logoson.phone_options_imported_v1';
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android &&
        prefs.getBool(done) != true) {
      try {
        const channel = MethodChannel('com.church.logosbox/native_engine');
        final old = await channel.invokeMapMethod<String,dynamic>('oldPhoneOptions');
        final cards = (old?['cards'] as List?)?.whereType<String>().toList();
        final history = (old?['history'] as List?)?.whereType<String>().toList();
        if (cards != null && cards.isNotEmpty && !prefs.containsKey(_kHomeOrder) &&
            !prefs.containsKey(_kHomeHidden)) {
          await prefs.setStringList(_kHomeOrder, cards);
          await prefs.setStringList(_kHomeHidden, [
            for (final id in ['live','guide','news','newspaper','feed'])
              if (!cards.contains(id)) id,
          ]);
        }
        if (history != null && history.isNotEmpty && !prefs.containsKey(_kRecentSearches)) {
          await prefs.setStringList(_kRecentSearches, history);
        }
        if (old != null) await prefs.setBool(done, true);
      } on MissingPluginException {
        // An older host can still open its current preferences.
      } on PlatformException {
        // Retry on the next launch without changing native preferences.
      }
    }
    return LocalStore(prefs);
  }

  AppThemePreference loadThemeMode() {
    return AppThemePreference.fromStorage(_prefs.getString(_kThemeMode));
  }

  Future<void> saveThemeMode(AppThemePreference mode) async {
    await _prefs.setString(_kThemeMode, mode.storageValue);
  }

  double loadGuideFontSize() {
    final value = _prefs.getDouble(_kGuideFontSize) ?? 16.0;
    return value.clamp(13.0, 24.0);
  }

  Future<void> saveGuideFontSize(double size) async {
    await _prefs.setDouble(_kGuideFontSize, size.clamp(13.0, 24.0));
  }

  bool loadAmbientPlayerBg() => _prefs.getBool(_kAmbientPlayerBg) ?? false;

  Future<void> saveAmbientPlayerBg(bool enabled) async {
    await _prefs.setBool(_kAmbientPlayerBg, enabled);
  }

  /// Related-video autoplay after a video ends. Default ON.
  bool loadAutoPlayNext() => _prefs.getBool(_kAutoPlayNext) ?? true;

  Future<void> saveAutoPlayNext(bool enabled) async {
    await _prefs.setBool(_kAutoPlayNext, enabled);
  }

  List<HomeCardSetting> loadHomeLayout() {
    final savedOrder = _prefs.getStringList(_kHomeOrder) ?? const [];
    final hidden = (_prefs.getStringList(_kHomeHidden) ?? const []).toSet();
    final ordered = <HomeCardId>[];
    for (final id in savedOrder) {
      final parsed = HomeCardId.fromId(id);
      if (parsed != null && !ordered.contains(parsed)) {
        ordered.add(parsed);
      }
    }
    for (final id in HomeCardId.values) {
      if (!ordered.contains(id)) ordered.add(id);
    }
    return ordered
        .map((id) => HomeCardSetting(id: id, visible: !hidden.contains(id.id)))
        .toList(growable: false);
  }

  Future<void> saveHomeLayout(List<HomeCardSetting> settings) async {
    await _prefs.setStringList(
      _kHomeOrder,
      settings.map((e) => e.id.id).toList(growable: false),
    );
    await _prefs.setStringList(
      _kHomeHidden,
      settings
          .where((e) => !e.visible)
          .map((e) => e.id.id)
          .toList(growable: false),
    );
  }

  List<String> loadRecentSearches() {
    final list = _prefs.getStringList(_kRecentSearches) ?? const [];
    return List<String>.unmodifiable(list);
  }

  Future<List<String>> addSearchQuery(String query) async {
    final updated = VideoSearchUtils.remember(loadRecentSearches(), query);
    await _prefs.setStringList(_kRecentSearches, updated);
    return updated;
  }

  Future<List<String>> removeSearchQuery(String query) async {
    final updated = VideoSearchUtils.remove(loadRecentSearches(), query);
    await _prefs.setStringList(_kRecentSearches, updated);
    return updated;
  }

  Future<void> clearRecentSearches() async {
    await _prefs.remove(_kRecentSearches);
  }

  Map<String, ResumeRecord> loadResumeMap() {
    final raw = _prefs.getString(_kResumeMap);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return {};
      final result = <String, ResumeRecord>{};
      for (final entry in decoded.entries) {
        final val = entry.value;
        if (val is Map<String, dynamic>) {
          final parsed = ResumeRecord.fromJson(val);
          if (parsed.key.isNotEmpty && parsed.url.isNotEmpty) {
            result[entry.key] = parsed;
          }
        }
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveResumeRecord(ResumeRecord record) async {
    if (record.key.isEmpty || record.url.isEmpty) return;
    final current = loadResumeMap();
    current[record.key] = record;
    // Keep most recent 40 records
    if (current.length > 40) {
      final sorted = current.entries.toList()
        ..sort((a, b) => b.value.updatedAtMs.compareTo(a.value.updatedAtMs));
      current
        ..clear()
        ..addEntries(sorted.take(40));
    }
    final payload = {
      for (final e in current.entries) e.key: e.value.toJson(),
    };
    await _prefs.setString(_kResumeMap, jsonEncode(payload));
  }

  Future<void> saveResumeMap(Map<String, ResumeRecord> map) async {
    final valid = <String, ResumeRecord>{};
    for (final e in map.entries) {
      if (e.value.key.isNotEmpty && e.value.url.isNotEmpty) {
        valid[e.key] = e.value;
      }
    }
    if (valid.length > 40) {
      final sorted = valid.entries.toList()
        ..sort((a, b) => b.value.updatedAtMs.compareTo(a.value.updatedAtMs));
      valid
        ..clear()
        ..addEntries(sorted.take(40));
    }
    final payload = {
      for (final e in valid.entries) e.key: e.value.toJson(),
    };
    await _prefs.setString(_kResumeMap, jsonEncode(payload));
  }

  Future<void> removeResumeRecord(String key) async {
    final current = loadResumeMap();
    current.remove(key);
    final payload = {
      for (final e in current.entries) e.key: e.value.toJson(),
    };
    await _prefs.setString(_kResumeMap, jsonEncode(payload));
  }

  Future<void> clearResumeRecords() async {
    await _prefs.remove(_kResumeMap);
  }

  List<UserPlaylist> loadUserPlaylists() {
    final raw = _prefs.getString(_kUserPlaylists);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final result = <UserPlaylist>[];
      for (final entry in decoded) {
        if (entry is Map<String, dynamic>) {
          final parsed = UserPlaylist.fromJson(entry);
          if (parsed.id.isNotEmpty && parsed.name.isNotEmpty) {
            result.add(parsed);
          }
        }
      }
      return List<UserPlaylist>.unmodifiable(result);
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveUserPlaylists(List<UserPlaylist> playlists) async {
    final payload = playlists.map((p) => p.toJson()).toList(growable: false);
    await _prefs.setString(_kUserPlaylists, jsonEncode(payload));
  }

  /// 5.26.183: last chosen playback speed, restored on the next launch.
  double loadPlaybackSpeed() {
    final value = _prefs.getDouble(_kPlaybackSpeed) ?? 1.0;
    return playbackSpeeds.any((s) => (s - value).abs() < 0.01) ? value : 1.0;
  }

  Future<void> savePlaybackSpeed(double speed) async {
    await _prefs.setDouble(_kPlaybackSpeed, speed);
  }

  /// 5.26.183: sermon bookmarks, newest first.
  List<SermonBookmark> loadBookmarks() {
    final raw = _prefs.getString(_kBookmarks);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final result = <SermonBookmark>[];
      for (final entry in decoded) {
        final parsed = SermonBookmark.fromJson(entry);
        if (parsed != null) result.add(parsed);
      }
      result.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
      return List<SermonBookmark>.unmodifiable(result);
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveBookmarks(List<SermonBookmark> bookmarks) async {
    await _prefs.setString(
      _kBookmarks,
      jsonEncode(bookmarks.map((b) => b.toJson()).toList(growable: false)),
    );
  }

  /// Flutter-side user settings included in a JSON backup.
  Map<String, dynamic> exportLocalSettings() => {
        if (_prefs.containsKey(_kThemeMode)) 'themeMode': _prefs.getString(_kThemeMode),
        if (_prefs.containsKey(_kHomeOrder)) 'homeOrder': _prefs.getStringList(_kHomeOrder),
        if (_prefs.containsKey(_kHomeHidden)) 'homeHidden': _prefs.getStringList(_kHomeHidden),
        if (_prefs.containsKey(_kGuideFontSize)) 'guideFontSize': _prefs.getDouble(_kGuideFontSize),
        if (_prefs.containsKey(_kAmbientPlayerBg)) 'ambientPlayerBg': _prefs.getBool(_kAmbientPlayerBg),
        if (_prefs.containsKey(_kAutoPlayNext)) 'autoPlayNext': _prefs.getBool(_kAutoPlayNext),
        if (_prefs.containsKey(_kPlaybackSpeed)) 'playbackSpeed': _prefs.getDouble(_kPlaybackSpeed),
        'recentSearches': _prefs.getStringList(_kRecentSearches) ?? const <String>[],
      };

  /// Snapshot of every key a restore may overwrite, for rollback.
  Map<String, Object?> snapshotBackupKeys() {
    final keys = [
      _kThemeMode, _kHomeOrder, _kHomeHidden, _kGuideFontSize, _kAmbientPlayerBg,
      _kAutoPlayNext, _kPlaybackSpeed, _kRecentSearches, _kUserPlaylists, _kBookmarks, _kResumeMap,
    ];
    return {for (final k in keys) k: _prefs.get(k)};
  }

  Future<void> restoreBackupKeys(Map<String, Object?> snapshot) async {
    for (final entry in snapshot.entries) {
      final v = entry.value;
      if (v == null) {
        await _prefs.remove(entry.key);
      } else if (v is String) {
        await _prefs.setString(entry.key, v);
      } else if (v is bool) {
        await _prefs.setBool(entry.key, v);
      } else if (v is double) {
        await _prefs.setDouble(entry.key, v);
      } else if (v is int) {
        await _prefs.setInt(entry.key, v);
      } else if (v is List) {
        await _prefs.setStringList(entry.key, v.whereType<String>().toList());
      }
    }
  }

  /// Applies validated backup settings. Missing keys keep their current value.
  Future<void> applyLocalSettings(Map<String, dynamic> settings) async {
    final theme = settings['themeMode'];
    if (theme is String && AppThemePreference.values.any((m) => m.storageValue == theme)) {
      await _prefs.setString(_kThemeMode, theme);
    }
    List<String>? strings(Object? v) => v is List ? v.whereType<String>().toList() : null;
    final order = strings(settings['homeOrder']);
    if (order != null) await _prefs.setStringList(_kHomeOrder, order);
    final hidden = strings(settings['homeHidden']);
    if (hidden != null) await _prefs.setStringList(_kHomeHidden, hidden);
    final font = settings['guideFontSize'];
    if (font is num) await _prefs.setDouble(_kGuideFontSize, font.toDouble().clamp(13.0, 24.0));
    final ambient = settings['ambientPlayerBg'];
    if (ambient is bool) await _prefs.setBool(_kAmbientPlayerBg, ambient);
    final autoNext = settings['autoPlayNext'];
    if (autoNext is bool) await _prefs.setBool(_kAutoPlayNext, autoNext);
    final speed = settings['playbackSpeed'];
    if (speed is num && playbackSpeeds.any((s) => (s - speed).abs() < 0.01)) {
      await _prefs.setDouble(_kPlaybackSpeed, speed.toDouble());
    }
    final recent = strings(settings['recentSearches']);
    if (recent != null) await _prefs.setStringList(_kRecentSearches, recent);
  }
}
