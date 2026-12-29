import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 5.26.209: playback repeat mode shown on the player 「반복」 button.
enum QueueRepeatMode {
  off('반복 끔'),
  one('한곡 반복'),
  all('전체 반복');

  const QueueRepeatMode(this.label);
  final String label;

  QueueRepeatMode get next => switch (this) {
        QueueRepeatMode.off => QueueRepeatMode.one,
        QueueRepeatMode.one => QueueRepeatMode.all,
        QueueRepeatMode.all => QueueRepeatMode.off,
      };

  static QueueRepeatMode fromStorage(String? value) => switch (value) {
        'one' => QueueRepeatMode.one,
        'all' => QueueRepeatMode.all,
        _ => QueueRepeatMode.off,
      };
}

/// 5.26.209: audio enhancement preferences (volume stabilization, crossfade,
/// vocal boost, silence skip, category speed memory, completed badges).
///
/// Every numeric value is entered directly by the user (no preset buttons).
class AudioPreferences209 extends ChangeNotifier {
  AudioPreferences209._();
  static final AudioPreferences209 instance = AudioPreferences209._();

  static const _kStabilize = 'logoson.audio209.stabilize';
  static const _kCrossfade = 'logoson.audio209.crossfade_seconds';
  static const _kVocal = 'logoson.audio209.vocal_boost';
  static const _kSkipSilence = 'logoson.audio209.skip_silence';
  static const _kCategorySpeed = 'logoson.audio209.category_speed';
  static const _kCompleted = 'logoson.audio209.completed';
  static const _kWorshipLead = 'logoson.audio209.worship_lead_minutes';
  static const _kOled = 'logoson.audio209.oled_worship';

  static const MethodChannel effectsChannel = MethodChannel('logoson/audio209');

  bool _loaded = false;
  bool stabilize = false;
  int crossfadeSeconds = 0;
  bool vocalBoost = false;
  bool skipSilence = false;
  bool categorySpeedMemory = true;
  bool oledWorship = false;
  int worshipLeadMinutes = 0;
  final Map<String, double> _categorySpeeds = {};
  final Set<String> _completed = {};

  bool get loaded => _loaded;

  Future<void> load() async {
    if (_loaded) return;
    try {
      final p = await SharedPreferences.getInstance();
      stabilize = p.getBool(_kStabilize) ?? false;
      crossfadeSeconds = (p.getInt(_kCrossfade) ?? 0).clamp(0, 30);
      vocalBoost = p.getBool(_kVocal) ?? false;
      skipSilence = p.getBool(_kSkipSilence) ?? false;
      categorySpeedMemory = p.getBool(_kCategorySpeed) ?? true;
      oledWorship = p.getBool(_kOled) ?? false;
      worshipLeadMinutes = p.getInt(_kWorshipLead) ?? 0;
      for (final entry in p.getStringList(_kCategorySpeed) ?? const <String>[]) {
        final i = entry.lastIndexOf('=');
        if (i <= 0) continue;
        final v = double.tryParse(entry.substring(i + 1));
        if (v != null) _categorySpeeds[entry.substring(0, i)] = v;
      }
      _completed.addAll(p.getStringList(_kCompleted) ?? const <String>[]);
    } catch (_) {}
    _loaded = true;
    notifyListeners();
    unawaited(applyEffects());
  }

  Future<void> _saveBool(String key, bool value) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(key, value);
    } catch (_) {}
  }

  Future<bool> setStabilize(bool value) async {
    stabilize = value;
    notifyListeners();
    await _saveBool(_kStabilize, value);
    return applyEffects();
  }

  Future<bool> setVocalBoost(bool value) async {
    vocalBoost = value;
    notifyListeners();
    await _saveBool(_kVocal, value);
    return applyEffects();
  }

  Future<void> setSkipSilence(bool value) async {
    skipSilence = value;
    notifyListeners();
    await _saveBool(_kSkipSilence, value);
  }

  Future<void> setCategorySpeedMemory(bool value) async {
    categorySpeedMemory = value;
    notifyListeners();
    await _saveBool(_kCategorySpeed, value);
  }

  Future<void> setOledWorship(bool value) async {
    oledWorship = value;
    notifyListeners();
    await _saveBool(_kOled, value);
  }

  /// Crossfade length in seconds; 0 turns crossfade off. Direct input only.
  Future<void> setCrossfadeSeconds(int seconds) async {
    crossfadeSeconds = seconds.clamp(0, 30);
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_kCrossfade, crossfadeSeconds);
    } catch (_) {}
  }

  /// 「예배 N분 전 알림」 lead time; 0 turns it off. Direct input only.
  Future<void> setWorshipLeadMinutes(int minutes) async {
    worshipLeadMinutes = minutes.clamp(0, 180);
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_kWorshipLead, worshipLeadMinutes);
    } catch (_) {}
  }

  double? speedForCategory(String category) =>
      categorySpeedMemory && category.isNotEmpty ? _categorySpeeds[category] : null;

  Future<void> rememberCategorySpeed(String category, double speed) async {
    if (!categorySpeedMemory || category.isEmpty) return;
    _categorySpeeds[category] = speed;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_kCategorySpeed, [
        for (final e in _categorySpeeds.entries) '${e.key}=${e.value}',
      ]);
    } catch (_) {}
  }

  bool isCompleted(String key) => key.isNotEmpty && _completed.contains(key);

  Future<void> markCompleted(String key) async {
    if (key.isEmpty || !_completed.add(key)) return;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      final list = _completed.toList();
      // Keep the badge list bounded.
      await p.setStringList(_kCompleted, list.length > 800 ? list.sublist(list.length - 800) : list);
    } catch (_) {}
  }

  /// Sends the effect toggles to the Android bridge (no-op elsewhere / in tests).
  Future<bool> applyEffects() async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return true;
    }
    try {
      return await effectsChannel.invokeMethod<bool>('apply', {
            'stabilize': stabilize,
            'vocalBoost': vocalBoost,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  void resetForTest() {
    _loaded = false;
    stabilize = false;
    crossfadeSeconds = 0;
    vocalBoost = false;
    skipSilence = false;
    categorySpeedMemory = true;
    oledWorship = false;
    worshipLeadMinutes = 0;
    _categorySpeeds.clear();
    _completed.clear();
  }
}

/// Parses a directly typed whole number within [min]..[max]; null when invalid.
int? parseDirectInt(String raw, {required int min, required int max}) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final value = int.tryParse(text);
  if (value == null || value < min || value > max) return null;
  return value;
}
