import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import 'live_relay.dart';
import 'stt_models.dart';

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

  /// 5.26.200: whether 보관함 may read older recordings/videos saved before a reinstall.
  /// Unknown (non-Android, missing plugin) counts as granted so no banner appears.
  Future<bool> hasLegacyMediaPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await _channel.invokeMethod<bool>('hasLegacyMediaPermission') ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }

  /// 5.26.200: asks for media read permission; resolves after the user answers.
  Future<bool> requestLegacyMediaPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await _channel.invokeMethod<bool>('requestLegacyMediaPermission') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 5.26.200: SAF picker for older recordings/videos. Returns how many were added,
  /// or null when cancelled/unavailable.
  Future<int?> importSavedMedia({bool folder = false}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final res = await _channel.invokeMapMethod<String, Object?>('importSavedMedia', {'folder': folder});
      if (res == null || res['status'] != 'imported') return null;
      return (res['added'] as num?)?.toInt() ?? 0;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// 5.26.225: streams an admin server recording/video from the Worker and publishes
  /// it to MediaStore without Wi-Fi restriction. Never logs URLs or secrets.
  Future<({String status, String? uri})> saveServerCapture({
    required String key,
    required String kind,
    required String title,
  }) async {
    if (!_android) return (status: 'unavailable', uri: null);
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'saveServerCapture',
        {'key': key, 'kind': kind, 'title': title},
      );
      if (raw == null) return (status: 'error', uri: null);
      return (
        status: (raw['status'] as String?) ?? 'error',
        uri: raw['uri'] as String?,
      );
    } on MissingPluginException {
      return (status: 'unavailable', uri: null);
    } on PlatformException {
      return (status: 'error', uri: null);
    }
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
      return PlaybackSettings(
        backgroundAudio: true,
        pipButton: true,
        liveWait: true,
        liveIntervalSec: 20,
        liveAutoRecord: 'off',
        orientation: (raw['orientation'] as String?) ?? 'auto',
        pipHome: true,
        wifiOnly: false,
        downloadWifiOnly: false,
        videoRecord: true,
        audioRecord: true,
        scheduleEnabled: true,
        notificationDetail: true,
        usageStatsSend: (raw['usageStatsSend'] as bool?) ?? true,
        showControls: true,
        videoFormat: 'mp4',
        backgroundRecord: true,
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
      await _channel.invokeMethod<bool>('logError', {'message': LiveRelay.redact(message)});
    } on MissingPluginException {
      // Ignore outside Android.
    } on PlatformException {
      // Never recurse while logging errors.
    }
  }

  /// 5.26.191: lightweight info log (kept in the native recent-log buffer and
  /// included in "오류 로그 보내기"). Never pass secrets or URL query strings.
  Future<void> logInfo(String message) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>('logInfo', {'message': LiveRelay.redact(message)});
    } on MissingPluginException {
      // Ignore outside Android.
    } on PlatformException {
      // Logging must never break the app.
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

  // ---- 5.26.189: AI STT secure keys, chunk preparation & note-app sharing ----

  Future<bool> sttSaveKey(String providerId, String apiKey) async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('sttSaveKey', {
            'providerId': providerId,
            'apiKey': apiKey,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> sttDeleteKey(String providerId) async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('sttDeleteKey', {
            'providerId': providerId,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<Map<String, SttKeyStatus>> sttStatus(List<String> providerIds) async {
    if (!_android) return const {};
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('sttStatus', {
        'providerIds': providerIds,
      });
      if (raw == null) return const {};
      final out = <String, SttKeyStatus>{};
      for (final entry in raw.entries) {
        final v = entry.value;
        if (v is Map) {
          out[entry.key] = SttKeyStatus(
            hasKey: v['hasKey'] == true,
            masked: (v['masked'] as String?) ?? '',
          );
        }
      }
      return out;
    } on MissingPluginException {
      return const {};
    } on PlatformException {
      return const {};
    }
  }

  Future<String?> sttGetKey(String providerId) async {
    if (!_android) return null;
    try {
      return await _channel.invokeMethod<String>('sttGetKey', {
        'providerId': providerId,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<SttPreparedAudio> sttPrepareChunks(
    String uri, {
    required int maxChunkBytes,
  }) async {
    if (!_android) {
      throw const SttException('이 기기에서는 오디오 변환을 지원하지 않아요.');
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('sttPrepareChunks', {
        'uri': uri,
        'maxChunkBytes': maxChunkBytes,
      });
      if (raw == null) {
        throw const SttException('오디오 파일을 준비하지 못했어요.');
      }
      final rawChunks = raw['chunks'];
      final chunks = <SttAudioChunk>[];
      if (rawChunks is List) {
        for (final item in rawChunks) {
          if (item is Map) {
            final path = (item['path'] as String?) ?? '';
            if (path.isNotEmpty) {
              chunks.add(SttAudioChunk(
                path: path,
                mime: (item['mime'] as String?) ?? 'audio/mp4',
                bytes: (item['bytes'] as num?)?.toInt() ?? 0,
                startMs: (item['startMs'] as num?)?.toInt() ?? 0,
                endMs: (item['endMs'] as num?)?.toInt() ?? 0,
              ));
            }
          }
        }
      }
      return SttPreparedAudio(
        sessionDir: (raw['sessionDir'] as String?) ?? '',
        chunks: chunks,
        totalDurationMs: (raw['totalDurationMs'] as num?)?.toInt() ?? 0,
      );
    } on MissingPluginException {
      throw const SttException('이 기기에서는 오디오 변환을 지원하지 않아요.');
    } on PlatformException catch (e) {
      throw SttException(e.message ?? '오디오 파일을 준비하지 못했어요.');
    }
  }

  Future<bool> sttCleanupChunks(String sessionDir) async {
    if (!_android || sessionDir.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('sttCleanupChunks', {
            'sessionDir': sessionDir,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 5.26.207: shares binary content (PNG grace card) through the Android share sheet.
  Future<bool> shareBinaryFile({
    required String fileName,
    required String mimeType,
    required String base64,
    String subject = '',
  }) async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('shareBinaryFile', {
            'fileName': fileName,
            'mimeType': mimeType,
            'base64': base64,
            'subject': subject,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens Android SAF document creation sheet for .txt / .md export.
  /// Returns 'saved', 'cancelled', or 'unavailable'.
  Future<String> saveTextFile({
    required String name,
    required String mimeType,
    required String content,
  }) async {
    if (!_android) return 'unavailable';
    try {
      return await _channel.invokeMethod<String>('saveTextFile', {
            'name': name,
            'mimeType': mimeType,
            'content': content,
          }) ??
          'unavailable';
    } on MissingPluginException {
      return 'unavailable';
    } on PlatformException {
      return 'unavailable';
    }
  }

  /// Opens Android Share Sheet (text/plain) for Samsung Notes, Notion, NotebookLM, etc.
  Future<bool> shareText({
    required String subject,
    required String text,
  }) async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('shareText', {
            'subject': LiveRelay.redact(subject),
            'text': LiveRelay.redact(text),
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Shares a .md / .txt file via Android FileProvider + ACTION_SEND.
  Future<bool> shareTextFile({
    required String fileName,
    required String mimeType,
    required String content,
    String subject = '',
  }) async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('shareTextFile', {
            'fileName': LiveRelay.redact(fileName),
            'mimeType': mimeType,
            'content': LiveRelay.redact(content),
            'subject': LiveRelay.redact(subject),
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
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


/// 5.26.202: battery optimization helpers for the app guide.
extension NativeBridgeBattery on NativeBridge {
  Future<bool> batteryOptimizationIgnored() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await NativeBridge._channel.invokeMethod<bool>('batteryOptimizationIgnored') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> openBatteryOptimizationSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await NativeBridge._channel.invokeMethod<bool>('openBatteryOptimizationSettings') ?? false;
    } catch (_) {
      return false;
    }
  }
}
