import 'dart:async';

import 'app_state.dart';
import 'backup_codec.dart';

/// 5.26.183: builds the backup JSON from current app data.
Future<String> buildBackupJson(AppState state) async {
  final bridge = state.nativeBridge;
  final native = await bridge.exportNativeSettings();
  final schedules = await bridge.exportSchedules();
  return encodeBackup(
    settings: state.store.exportLocalSettings(),
    nativeSettings: native,
    playlists: state.userPlaylists,
    schedules: schedules,
    bookmarks: state.bookmarks,
    resumeMap: state.store.loadResumeMap(),
  );
}

const _nativeSettingKeys = {
  'backgroundAudio': 'background_audio',
  'pipButton': 'pip_button',
  'liveWait': 'live_wait',
  'pipHome': 'pip_home',
  'wifiOnly': 'wifi_only',
  'downloadWifiOnly': 'download_wifi_only',
  'videoRecord': 'video_record',
  'audioRecord': 'audio_record',
  'scheduleEnabled': 'schedule_enabled',
  'notificationDetail': 'notification_detail',
  'usageStatsSend': 'usage_stats_send',
  'showControls': 'show_controls',
  'backgroundRecord': 'background_record',
};

Future<void> _applyNativeSettings(AppState state, Map<String, dynamic> native) async {
  final bridge = state.nativeBridge;
  for (final entry in native.entries) {
    final key = entry.key;
    final v = entry.value;
    if (key == 'launcherIcon') {
      if (v is String) await bridge.setLauncherIcon(v);
    } else if (_nativeSettingKeys.containsKey(key)) {
      await bridge.setPlaybackSetting(_nativeSettingKeys[key]!, v as Object);
    } else if (key == 'liveIntervalSec') {
      await bridge.setPlaybackSetting('live_interval', '$v');
    } else if (key == 'videoFormat' || key == 'liveAutoRecord' || key == 'orientation') {
      final nativeKey = switch (key) {
        'videoFormat' => 'video_format',
        'liveAutoRecord' => 'live_auto_record',
        _ => 'orientation',
      };
      await bridge.setPlaybackSetting(nativeKey, v as Object);
    }
  }
}

/// Restores a validated backup. Local data is written first; if any later step
/// fails, the previous local data, settings and schedules are put back.
Future<bool> restoreBackup(AppState state, BackupData data) async {
  final store = state.store;
  final bridge = state.nativeBridge;
  final localSnapshot = store.snapshotBackupKeys();
  final nativeBefore = await bridge.exportNativeSettings();
  final schedulesBefore = data.hasSchedules ? await bridge.exportSchedules() : null;
  try {
    await store.applyLocalSettings(data.settings);
    if (data.hasPlaylists) await store.saveUserPlaylists(data.playlists);
    if (data.hasBookmarks) await store.saveBookmarks(data.bookmarks);
    if (data.hasResumeMap) await store.saveResumeMap(data.resumeMap);
    await _applyNativeSettings(state, data.nativeSettings);
    if (data.hasSchedules) {
      final ok = await bridge.restoreSchedules(data.schedules);
      if (!ok) throw StateError('schedules');
    }
  } catch (_) {
    await store.restoreBackupKeys(localSnapshot);
    try {
      await _applyNativeSettings(state, nativeBefore);
      if (schedulesBefore != null) await bridge.restoreSchedules(schedulesBefore);
    } catch (_) {}
    state.reloadFromStore();
    await state.refreshPlaybackSettings();
    return false;
  }
  state.reloadFromStore();
  await state.refreshPlaybackSettings();
  return true;
}
