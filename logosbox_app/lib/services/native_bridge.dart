import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';

class NativeBridge {
  const NativeBridge();

  static const _channel = MethodChannel('com.church.logosbox/native_engine');

  String get platformLabel {
    if (kIsWeb) return 'Web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'Android';
      case TargetPlatform.iOS:
        return 'iOS';
      case TargetPlatform.windows:
        return 'Windows';
      case TargetPlatform.macOS:
        return 'macOS';
      case TargetPlatform.linux:
        return 'Linux';
      case TargetPlatform.fuchsia:
        return 'Fuchsia';
    }
  }

  Future<NativeCapabilities> getCapabilities() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return NativeCapabilities(
        platform: platformLabel,
        supportsPip: false,
        supportsBackgroundRecording: false,
        supportsWearSync: false,
        engineStage: 'phase1',
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getCapabilities');
      if (raw == null) return NativeCapabilities.fallback;
      return NativeCapabilities(
        platform: (raw['platform'] as String?) ?? 'android',
        sdkInt: (raw['sdkInt'] as num?)?.toInt() ?? 0,
        supportsPip: (raw['supportsPip'] as bool?) ?? false,
        supportsBackgroundRecording:
            (raw['supportsBackgroundRecording'] as bool?) ?? false,
        supportsWearSync: (raw['supportsWearSync'] as bool?) ?? false,
        engineStage: (raw['engineStage'] as String?) ?? 'phase1',
      );
    } on MissingPluginException {
      return NativeCapabilities.fallback;
    } on PlatformException {
      return NativeCapabilities.fallback;
    }
  }

  Future<List<Map<Object?, Object?>>?> listRecordings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    return _channel.invokeListMethod<Map<Object?, Object?>>('listRecordings');
  }

  Future<bool> enterPip() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      return await _channel.invokeMethod<bool>('enterPip') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
