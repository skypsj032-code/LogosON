import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 5.26.208: 쉬운 화면 모드 (senior / easy mode), persisted.
const String kEasyModePrefKey = 'logosbox.easy_mode';
const double kEasyModeTextScale = 1.25;

class EasyModeSettings {
  EasyModeSettings._();
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(kEasyModePrefKey) ?? false;
    } catch (_) {}
  }

  static Future<void> set(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kEasyModePrefKey, value);
    } catch (_) {}
  }

  /// Easy mode lifts text to at least 1.25x, still capped at 1.35x + a little room
  /// so layouts stay intact (max 1.5x).
  static double scaleFor(double systemScale, bool easy) {
    if (!easy) return systemScale;
    final boosted = systemScale * kEasyModeTextScale;
    return boosted > 1.5 ? 1.5 : boosted;
  }
}
