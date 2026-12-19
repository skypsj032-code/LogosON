import 'dart:convert';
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
}
