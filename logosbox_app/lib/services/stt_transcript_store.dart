import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'stt_models.dart';

/// 5.26.189: App-private storage for non-secret STT settings and local transcript cache.
/// API keys are NEVER stored here; they live exclusively in Android KeyStore (SttSecretStore).
class SttTranscriptStore {
  SttTranscriptStore._(this._prefs);

  final SharedPreferences _prefs;

  static const _kSettings = 'logosbox.stt_settings_v1';
  static const _kCache = 'logosbox.stt_transcript_cache_v1';
  static const int _maxCached = 100;

  static Future<SttTranscriptStore> open() async {
    final prefs = await SharedPreferences.getInstance();
    return SttTranscriptStore._(prefs);
  }

  static SttTranscriptStore fromPrefs(SharedPreferences prefs) =>
      SttTranscriptStore._(prefs);

  SttSettings loadSettings() {
    final raw = _prefs.getString(_kSettings);
    if (raw == null || raw.isEmpty) return const SttSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return SttSettings.fromJson(decoded);
      }
    } catch (_) {
      // Fall back to defaults on corrupted pref.
    }
    return const SttSettings();
  }

  Future<void> saveSettings(SttSettings settings) async {
    await _prefs.setString(_kSettings, jsonEncode(settings.toJson()));
  }

  Map<String, SttTranscript> loadAllTranscripts() {
    final raw = _prefs.getString(_kCache);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, SttTranscript>{};
      for (final entry in decoded.entries) {
        if (entry.key is String && entry.value is Map) {
          final parsed = SttTranscript.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
          if (parsed != null) out[entry.key as String] = parsed;
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  SttTranscript? getTranscript(String recordingUri) {
    if (recordingUri.isEmpty) return null;
    return loadAllTranscripts()[recordingUri];
  }

  bool hasTranscript(String recordingUri) => getTranscript(recordingUri) != null;

  Set<String> listCachedUris() => loadAllTranscripts().keys.toSet();

  Future<void> saveTranscript(SttTranscript transcript) async {
    if (transcript.recordingUri.isEmpty) return;
    final all = loadAllTranscripts();
    all[transcript.recordingUri] = transcript;
    if (all.length > _maxCached) {
      final sorted = all.entries.toList()
        ..sort((a, b) => b.value.createdAtMs.compareTo(a.value.createdAtMs));
      all
        ..clear()
        ..addEntries(sorted.take(_maxCached));
    }
    await _prefs.setString(_kCache, SttTranscript.encodeMap(all));
  }

  Future<void> deleteTranscript(String recordingUri) async {
    final all = loadAllTranscripts();
    if (all.remove(recordingUri) != null) {
      await _prefs.setString(_kCache, SttTranscript.encodeMap(all));
    }
  }

  /// Replaces all cached transcripts (used by backup restore), capped at [_maxCached].
  Future<void> replaceAllTranscripts(Map<String, SttTranscript> items) async {
    final next = Map<String, SttTranscript>.from(items);
    if (next.length > _maxCached) {
      final sorted = next.entries.toList()
        ..sort((a, b) => b.value.createdAtMs.compareTo(a.value.createdAtMs));
      next
        ..clear()
        ..addEntries(sorted.take(_maxCached));
    }
    await _prefs.setString(_kCache, SttTranscript.encodeMap(next));
  }
}
