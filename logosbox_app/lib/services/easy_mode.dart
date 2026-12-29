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

  /// Easy mode lifts text by 1.25x while respecting system scales up to 2.0x.
  /// Never shrinks a user's larger system font scale (e.g. 1.8x or 2.0x).
  static double scaleFor(double systemScale, bool easy) {
    final clampedSystem = systemScale.clamp(0.9, 2.0);
    if (!easy) return clampedSystem;
    final boosted = clampedSystem * kEasyModeTextScale;
    final minEasy = clampedSystem > 1.25 ? clampedSystem : 1.25;
    if (boosted < minEasy) return minEasy;
    return boosted > 2.0 ? 2.0 : boosted;
  }
}
