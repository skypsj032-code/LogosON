import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted universal accessibility and saver preferences.
const String kDataSaverPrefKey = 'logosbox.data_saver';
const String kHighContrastPrefKey = 'logosbox.high_contrast';
const String kReduceMotionPrefKey = 'logosbox.reduce_motion';

class UniversalPreferences {
  UniversalPreferences._();

  static final ValueNotifier<bool> dataSaver = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> highContrast = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> reduceMotion = ValueNotifier<bool>(false);
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      dataSaver.value = prefs.getBool(kDataSaverPrefKey) ?? false;
      highContrast.value = prefs.getBool(kHighContrastPrefKey) ?? false;
      reduceMotion.value = prefs.getBool(kReduceMotionPrefKey) ?? false;
      // 5.26.222: the app is Korean; clear the retired language preference.
      if (prefs.containsKey('logosbox.language_code')) {
        await prefs.remove('logosbox.language_code');
      }
    } catch (_) {}
  }

  static Future<void> setDataSaver(bool value) async {
    dataSaver.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kDataSaverPrefKey, value);
    } catch (_) {}
  }

  static Future<void> setHighContrast(bool value) async {
    highContrast.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kHighContrastPrefKey, value);
    } catch (_) {}
  }

  static Future<void> setReduceMotion(bool value) async {
    reduceMotion.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kReduceMotionPrefKey, value);
    } catch (_) {}
  }
}
