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

  Future<bool> deleteRecording(String uri) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('deleteRecording', {'uri': uri}) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<PlaybackSettings> getPlaybackSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const PlaybackSettings();
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('playbackSettings');
      if (raw == null) return const PlaybackSettings();
      final interval = (raw['liveIntervalSec'] as num?)?.toInt() ?? 20;
      return PlaybackSettings(
        backgroundAudio: (raw['backgroundAudio'] as bool?) ?? true,
        pipButton: (raw['pipButton'] as bool?) ?? true,
        liveWait: (raw['liveWait'] as bool?) ?? true,
        liveIntervalSec: const {10, 20, 30, 60, 120}.contains(interval) ? interval : 20,
        liveAutoRecord: (raw['liveAutoRecord'] as String?) ?? 'off',
        orientation: (raw['orientation'] as String?) ?? 'auto',
        pipHome: (raw['pipHome'] as bool?) ?? true,
        wifiOnly: (raw['wifiOnly'] as bool?) ?? false,
        downloadWifiOnly: (raw['downloadWifiOnly'] as bool?) ?? false,
        videoRecord: (raw['videoRecord'] as bool?) ?? true,
        audioRecord: (raw['audioRecord'] as bool?) ?? true,
        scheduleEnabled: (raw['scheduleEnabled'] as bool?) ?? true,
        notificationDetail: (raw['notificationDetail'] as bool?) ?? true,
        usageStatsSend: (raw['usageStatsSend'] as bool?) ?? true,
        showControls: (raw['showControls'] as bool?) ?? true,
        videoFormat: (raw['videoFormat'] as String?) ?? 'mp4',
        backgroundRecord: (raw['backgroundRecord'] as bool?) ?? true,
        hasAnyPref: (raw['hasAnyPref'] as bool?) ?? false,
      );
    } on MissingPluginException {
      return const PlaybackSettings();
    } on PlatformException {
      return const PlaybackSettings();
    }
  }

  Future<bool> setPlaybackSetting(String key, Object value) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('setPlaybackSetting', {
            'key': key,
            'value': value,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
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
