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
        engineStage: 'phase2',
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
        engineStage: (raw['engineStage'] as String?) ?? 'phase2',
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

  Future<bool> renameRecording(String uri, String newName) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('renameRecording', {
            'uri': uri,
            'name': newName,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> deleteLegacySchedule(int id) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('deleteLegacySchedule', {
            'id': id,
          }) ??
          false;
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

  Future<String> getAppVersion() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return '';
    try {
      return await _channel.invokeMethod<String>('getAppVersion') ?? '';
    } on MissingPluginException {
      return '';
    } on PlatformException {
      return '';
    }
  }

  Future<void> logError(String message) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>('logError', {'message': message});
    } on MissingPluginException {
      // Ignore outside Android.
    } on PlatformException {
      // Never recurse while logging errors.
    }
  }

  Future<bool> shareAppLog() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('shareAppLog') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> clearAppLog() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('clearAppLog') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> openSetupGuide() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('openSetupGuide') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<String> getLauncherIcon() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return 'record';
    try {
      return await _channel.invokeMethod<String>('getLauncherIcon') ?? 'record';
    } on MissingPluginException {
      return 'record';
    } on PlatformException {
      return 'record';
    }
  }

  Future<bool> setLauncherIcon(String style) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('setLauncherIcon', {'style': style}) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> resetAppSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('resetAppSettings') ?? false;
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

  // ---- 5.26.183 backup / restore ----

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Raw Android playback settings for backup (empty when unavailable).
  Future<Map<String, dynamic>> exportNativeSettings() async {
    if (!_android) return {};
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('playbackSettings');
      final out = <String, dynamic>{...?raw}..remove('hasAnyPref');
      final icon = await getLauncherIcon();
      if (icon.isNotEmpty) out['launcherIcon'] = icon;
      return out;
    } on MissingPluginException {
      return {};
    } on PlatformException {
      return {};
    }
  }

  Future<List<Map<String, dynamic>>> exportSchedules() async {
    if (!_android) return const [];
    try {
      final rows = await _channel.invokeListMethod<dynamic>('backupSchedules');
      return [
        for (final row in rows ?? const [])
          if (row is Map) Map<String, dynamic>.from(row),
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// Replaces current schedules with [schedules]. Returns false on failure.
  Future<bool> restoreSchedules(List<Map<String, dynamic>> schedules) async {
    if (!_android) return true;
    try {
      return await _channel.invokeMethod<bool>('restoreSchedules', {'schedules': schedules}) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the system save sheet. 'saved', 'cancelled', or 'unavailable'.
  Future<String> saveBackupFile(String name, String content) async {
    if (!_android) return 'unavailable';
    try {
      return await _channel.invokeMethod<String>('saveBackupFile', {'name': name, 'content': content}) ??
          'unavailable';
    } on MissingPluginException {
      return 'unavailable';
    } on PlatformException {
      return 'unavailable';
    }
  }

  /// Opens the system file picker. status: 'picked' | 'cancelled' | 'error' | 'unavailable'.
  Future<({String status, String? content})> pickBackupFile() async {
    if (!_android) return (status: 'unavailable', content: null);
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('pickBackupFile');
      if (raw == null) return (status: 'unavailable', content: null);
      return (status: (raw['status'] as String?) ?? 'error', content: raw['content'] as String?);
    } on MissingPluginException {
      return (status: 'unavailable', content: null);
    } on PlatformException {
      return (status: 'error', content: null);
    }
  }

  // ---- 5.26.187 notification permission & watch status ----

  /// Requests Android 13+ POST_NOTIFICATIONS permission. Returns true if granted
  /// or not needed; returns false on decline or error (callers must not block capture).
  Future<bool> requestNotificationPermission() async {
    if (!_android) return true;
    try {
      return await _channel.invokeMethod<bool>('requestNotificationPermission') ?? false;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// Read-only query of Wear OS watch connection & last watch recording state.
  Future<WatchStatus> fetchWatchStatus() async {
    if (!_android) return const WatchStatus();
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('watchStatus');
      if (raw == null) return const WatchStatus();
      return WatchStatus(
        available: raw['available'] == true,
        connected: raw['connected'] == true,
        nodeName: (raw['nodeName'] as String?) ?? '',
        nodeCount: (raw['nodeCount'] as num?)?.toInt() ?? 0,
        captureState: (raw['captureState'] as String?) ?? 'idle',
        lastAction: (raw['lastAction'] as String?) ?? '',
        lastResult: (raw['lastResult'] as String?) ?? '',
        lastAtMs: (raw['lastAt'] as num?)?.toInt() ?? 0,
      );
    } on MissingPluginException {
      return const WatchStatus();
    } on PlatformException {
      return const WatchStatus();
    }
  }
}

class WatchStatus {
  const WatchStatus({
    this.available = false,
    this.connected = false,
    this.nodeName = '',
    this.nodeCount = 0,
    this.captureState = 'idle',
    this.lastAction = '',
    this.lastResult = '',
    this.lastAtMs = 0,
  });

  final bool available;
  final bool connected;
  final String nodeName;
  final int nodeCount;
  final String captureState;
  final String lastAction;
  final String lastResult;
  final int lastAtMs;
}
