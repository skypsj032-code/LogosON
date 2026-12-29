import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;

import 'app_state.dart';
import 'audio_preferences_209.dart';
import 'auto_download_service.dart';
import 'backup_codec.dart';
import 'easy_mode.dart';
import 'sermon_ai.dart';
import 'stt_transcript_store.dart';
import 'timestamp_note_service.dart';
import 'universal_preferences.dart';
import 'worship_reminder_213.dart';

bool get _inFlutterTest => !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

Future<Map<Object?, Object?>?> _safeGetWorshipSettings() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    return await WorshipReminderBridge213.getSettings().timeout(
      _inFlutterTest ? Duration.zero : const Duration(seconds: 3),
      onTimeout: () => null,
    );
  } catch (_) {
    return null;
  }
}

Future<void> _safeSetWorshipEnabled(WorshipReminderCategory213 cat, bool val) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await WorshipReminderBridge213.setEnabled(cat, val).timeout(
      _inFlutterTest ? Duration.zero : const Duration(seconds: 3),
      onTimeout: () => null,
    );
  } catch (_) {}
}

/// 5.26.183: builds the backup JSON from current app data (never includes API keys).
Future<String> buildBackupJson(AppState state) async {
  final bridge = state.nativeBridge;
  final native = await bridge.exportNativeSettings();
  final schedules = await bridge.exportSchedules();

  final notesSvc = TimestampNoteService.instance;
  await notesSvc.load();
  final sttStore = await SttTranscriptStore.open();
  final reviewStore = await SermonReviewStore.open();
  final audioPrefs = AudioPreferences209.instance;
  await audioPrefs.load();
  final autoDl = AutoDownloadService.instance;
  await autoDl.load();
  await EasyModeSettings.load();
  await UniversalPreferences.load();

  Map<String, bool>? worshipReminders;
  final rawWorship = await _safeGetWorshipSettings();
  final enabledMap = rawWorship?['enabled'];
  if (enabledMap is Map) {
    worshipReminders = {
      for (final cat in WorshipReminderCategory213.values)
        cat.key: enabledMap[cat.key] == true,
    };
  }

  final settings = <String, dynamic>{
    ...state.store.exportLocalSettings(),
    'easyMode': EasyModeSettings.enabled.value,
    'dataSaver': UniversalPreferences.dataSaver.value,
    'highContrast': UniversalPreferences.highContrast.value,
    'reduceMotion': UniversalPreferences.reduceMotion.value,
    'languageCode': UniversalPreferences.languageCode.value,
    'oledWorship': audioPrefs.oledWorship,
    'audioStabilize': audioPrefs.stabilize,
    'audioVocalBoost': audioPrefs.vocalBoost,
    'audioSkipSilence': audioPrefs.skipSilence,
    'audioCrossfadeSeconds': audioPrefs.crossfadeSeconds,
    'audioCategorySpeedMemory': audioPrefs.categorySpeedMemory,
    'autoDownloadWifi': autoDl.enabled,
    'autoDownloadMaxKeep': autoDl.maxKeep,
    'autoDownloadAudioOnly': autoDl.audioOnly,
    'autoDownloadAutoClean': autoDl.autoClean,
    'worshipReminders': ?worshipReminders,
  };

  return encodeBackup(
    settings: settings,
    nativeSettings: native,
    playlists: state.userPlaylists,
    schedules: schedules,
    bookmarks: state.bookmarks,
    resumeMap: state.store.loadResumeMap(),
    timestampNotes: notesSvc.notes,
    transcripts: sttStore.loadAllTranscripts(),
    reviewNotes: reviewStore.loadAll(),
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
      if (v is bool) await bridge.setPlaybackSetting(_nativeSettingKeys[key]!, v);
    } else if (key == 'liveIntervalSec') {
      if (v is int || v is String) await bridge.setPlaybackSetting('live_interval', '$v');
    } else if (key == 'videoFormat' || key == 'liveAutoRecord' || key == 'orientation') {
      if (v is String) {
        final nativeKey = switch (key) {
          'videoFormat' => 'video_format',
          'liveAutoRecord' => 'live_auto_record',
          _ => 'orientation',
        };
        await bridge.setPlaybackSetting(nativeKey, v);
      }
    }
  }
}

Future<void> _applyExtendedSettings(Map<String, dynamic> settings) async {
  final easy = settings['easyMode'];
  if (easy is bool) await EasyModeSettings.set(easy);
  final saver = settings['dataSaver'];
  if (saver is bool) await UniversalPreferences.setDataSaver(saver);
  final hc = settings['highContrast'];
  if (hc is bool) await UniversalPreferences.setHighContrast(hc);
  final rm = settings['reduceMotion'];
  if (rm is bool) await UniversalPreferences.setReduceMotion(rm);
  final lang = settings['languageCode'];
  if (lang is String && (lang == 'ko' || lang == 'en')) {
    await UniversalPreferences.setLanguageCode(lang);
  }

  final audioPrefs = AudioPreferences209.instance;
  final oled = settings['oledWorship'];
  if (oled is bool) await audioPrefs.setOledWorship(oled);
  final stabilize = settings['audioStabilize'];
  if (stabilize is bool) await audioPrefs.setStabilize(stabilize);
  final vocal = settings['audioVocalBoost'];
  if (vocal is bool) await audioPrefs.setVocalBoost(vocal);
  final skip = settings['audioSkipSilence'];
  if (skip is bool) await audioPrefs.setSkipSilence(skip);
  final crossfade = settings['audioCrossfadeSeconds'];
  if (crossfade is num) await audioPrefs.setCrossfadeSeconds(crossfade.toInt());
  final speedMem = settings['audioCategorySpeedMemory'];
  if (speedMem is bool) await audioPrefs.setCategorySpeedMemory(speedMem);

  final autoDl = AutoDownloadService.instance;
  final dlOn = settings['autoDownloadWifi'];
  if (dlOn is bool) await autoDl.setEnabled(dlOn);
  final dlMax = settings['autoDownloadMaxKeep'];
  if (dlMax is num) await autoDl.setMaxKeep('${dlMax.toInt()}');
  final dlAudio = settings['autoDownloadAudioOnly'];
  if (dlAudio is bool) await autoDl.setAudioOnly(dlAudio);
  final dlClean = settings['autoDownloadAutoClean'];
  if (dlClean is bool) await autoDl.setAutoClean(dlClean);

  final worship = settings['worshipReminders'];
  if (worship is Map) {
    for (final cat in WorshipReminderCategory213.values) {
      final val = worship[cat.key];
      if (val is bool) {
        await _safeSetWorshipEnabled(cat, val);
      }
    }
  }
}

/// Labels of rollback steps that failed during the most recent [restoreBackup].
List<String> lastBackupRollbackFailures = const [];

/// Restores a validated backup. Local data is written first; if any later step
/// fails, the previous local data, settings and schedules are put back.
Future<bool> restoreBackup(AppState state, BackupData data) async {
  lastBackupRollbackFailures = const [];
  final store = state.store;
  final bridge = state.nativeBridge;
  final notesSvc = TimestampNoteService.instance;
  await notesSvc.load();
  final sttStore = await SttTranscriptStore.open();
  final reviewStore = await SermonReviewStore.open();
  final audioPrefs = AudioPreferences209.instance;
  await audioPrefs.load();
  final autoDl = AutoDownloadService.instance;
  await autoDl.load();

  final localSnapshot = store.snapshotBackupKeys();
  final notesBefore = List<TimestampNote>.from(notesSvc.notes);
  final transcriptsBefore = sttStore.loadAllTranscripts();
  final reviewsBefore = reviewStore.loadAll();
  final extBefore = <String, dynamic>{
    'easyMode': EasyModeSettings.enabled.value,
    'dataSaver': UniversalPreferences.dataSaver.value,
    'highContrast': UniversalPreferences.highContrast.value,
    'reduceMotion': UniversalPreferences.reduceMotion.value,
    'languageCode': UniversalPreferences.languageCode.value,
    'oledWorship': audioPrefs.oledWorship,
    'audioStabilize': audioPrefs.stabilize,
    'audioVocalBoost': audioPrefs.vocalBoost,
    'audioSkipSilence': audioPrefs.skipSilence,
    'audioCrossfadeSeconds': audioPrefs.crossfadeSeconds,
    'audioCategorySpeedMemory': audioPrefs.categorySpeedMemory,
    'autoDownloadWifi': autoDl.enabled,
    'autoDownloadMaxKeep': autoDl.maxKeep,
    'autoDownloadAudioOnly': autoDl.audioOnly,
    'autoDownloadAutoClean': autoDl.autoClean,
  };
  final rawWorshipBefore = await _safeGetWorshipSettings();
  if (rawWorshipBefore?['enabled'] is Map) {
    final m = rawWorshipBefore!['enabled'] as Map;
    extBefore['worshipReminders'] = {
      for (final cat in WorshipReminderCategory213.values) cat.key: m[cat.key] == true,
    };
  }
  final nativeBefore = await bridge.exportNativeSettings();
  final schedulesBefore = data.hasSchedules ? await bridge.exportSchedules() : null;
  try {
    await store.applyLocalSettings(data.settings);
    if (data.hasPlaylists) await store.saveUserPlaylists(data.playlists);
    if (data.hasBookmarks) await store.saveBookmarks(data.bookmarks);
    if (data.hasResumeMap) await store.saveResumeMap(data.resumeMap);
    if (data.hasTimestampNotes) await notesSvc.replaceAll(data.timestampNotes);
    if (data.hasTranscripts) await sttStore.replaceAllTranscripts(data.transcripts);
    if (data.hasReviewNotes) await reviewStore.replaceAll(data.reviewNotes);
    await _applyExtendedSettings(data.settings);
    await _applyNativeSettings(state, data.nativeSettings);
    if (data.hasSchedules) {
      final ok = await bridge.restoreSchedules(data.schedules);
      if (!ok) throw StateError('schedules');
    }
  } catch (_) {
    // Isolate each rollback step so one failing restore does not skip the rest.
    final failures = <String>[];
    Future<void> bestEffort(String label, Future<void> Function() step) async {
      try {
        await step();
      } catch (_) {
        failures.add(label);
      }
    }

    await bestEffort('기본 설정·목록', () => store.restoreBackupKeys(localSnapshot));
    await bestEffort('타임스탬프 메모', () => notesSvc.replaceAll(notesBefore));
    await bestEffort('원고', () => sttStore.replaceAllTranscripts(transcriptsBefore));
    await bestEffort('복습 노트', () => reviewStore.replaceAll(reviewsBefore));
    await bestEffort('확장 설정', () => _applyExtendedSettings(extBefore));
    await bestEffort('기기 설정', () => _applyNativeSettings(state, nativeBefore));
    if (schedulesBefore != null) {
      await bestEffort('예약', () => bridge.restoreSchedules(schedulesBefore));
    }
    try {
      state.reloadFromStore();
    } catch (_) {
      failures.add('화면 상태');
    }
    await bestEffort('재생 설정', () => state.refreshPlaybackSettings());
    lastBackupRollbackFailures = failures;
    return false;
  }
  state.reloadFromStore();
  await state.refreshPlaybackSettings();
  return true;
}
