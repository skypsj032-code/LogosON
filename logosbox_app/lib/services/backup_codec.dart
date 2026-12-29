import 'dart:convert';

import '../data/models.dart';
import 'sermon_ai.dart';
import 'stt_models.dart';
import 'timestamp_note_service.dart';

/// 5.26.183: versioned JSON backup of settings, playlists, schedules, bookmarks.
const backupFormat = 'logoson-backup';
const backupSchemaVersion = 1;

class BackupFormatException implements Exception {
  const BackupFormatException(this.message);
  final String message;
  @override
  String toString() => 'BackupFormatException: $message';
}

class BackupData {
  const BackupData({
    required this.settings,
    required this.nativeSettings,
    required this.playlists,
    required this.schedules,
    required this.bookmarks,
    this.resumeMap = const {},
    this.timestampNotes = const [],
    this.transcripts = const {},
    this.reviewNotes = const {},
    this.hasPlaylists = true,
    this.hasSchedules = true,
    this.hasBookmarks = true,
    this.hasResumeMap = false,
    this.hasTimestampNotes = false,
    this.hasTranscripts = false,
    this.hasReviewNotes = false,
  });

  final Map<String, dynamic> settings;
  final Map<String, dynamic> nativeSettings;
  final List<UserPlaylist> playlists;
  final List<Map<String, dynamic>> schedules;
  final List<SermonBookmark> bookmarks;
  final Map<String, ResumeRecord> resumeMap;
  final List<TimestampNote> timestampNotes;
  final Map<String, SttTranscript> transcripts;
  final Map<String, SermonReviewNote> reviewNotes;
  final bool hasPlaylists;
  final bool hasSchedules;
  final bool hasBookmarks;
  final bool hasResumeMap;
  final bool hasTimestampNotes;
  final bool hasTranscripts;
  final bool hasReviewNotes;
}

String backupFileName([DateTime? now]) {
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return 'logoson-backup-${d.year}${two(d.month)}${two(d.day)}.json';
}

String encodeBackup({
  required Map<String, dynamic> settings,
  required Map<String, dynamic> nativeSettings,
  required List<UserPlaylist> playlists,
  required List<Map<String, dynamic>> schedules,
  required List<SermonBookmark> bookmarks,
  Map<String, ResumeRecord> resumeMap = const {},
  List<TimestampNote> timestampNotes = const [],
  Map<String, SttTranscript> transcripts = const {},
  Map<String, SermonReviewNote> reviewNotes = const {},
  DateTime? now,
}) {
  return const JsonEncoder.withIndent('  ').convert({
    'format': backupFormat,
    'version': backupSchemaVersion,
    'app': 'logoson',
    'createdAt': (now ?? DateTime.now()).toIso8601String(),
    'settings': {...settings, if (nativeSettings.isNotEmpty) 'native': nativeSettings},
    'playlists': playlists.map((p) => p.toJson()).toList(growable: false),
    'schedules': schedules,
    'bookmarks': bookmarks.map((b) => b.toJson()).toList(growable: false),
    'resumeMap': {for (final e in resumeMap.entries) e.key: e.value.toJson()},
    'timestampNotes': timestampNotes.map((n) => n.toJson()).toList(growable: false),
    'transcripts': {for (final e in transcripts.entries) e.key: e.value.toJson()},
    'reviewNotes': {for (final e in reviewNotes.entries) e.key: e.value.toJson()},
  });
}

const _nativeBoolKeys = {
  'backgroundAudio', 'pipButton', 'liveWait', 'pipHome', 'wifiOnly', 'downloadWifiOnly',
  'videoRecord', 'audioRecord', 'scheduleEnabled', 'notificationDetail', 'usageStatsSend',
  'showControls', 'backgroundRecord',
};

Map<String, dynamic> _cleanNative(Object? raw) {
  if (raw is! Map) return {};
  final out = <String, dynamic>{};
  for (final entry in raw.entries) {
    final key = entry.key.toString();
    final v = entry.value;
    if (_nativeBoolKeys.contains(key) && v is bool) out[key] = v;
    if (key == 'videoFormat' && (v == 'mp4' || v == 'ts')) out[key] = v;
    if (key == 'liveAutoRecord' && const {'off', 'audio', 'video'}.contains(v)) out[key] = v;
    if (key == 'orientation' && const {'auto', 'portrait', 'landscape'}.contains(v)) out[key] = v;
    if (key == 'liveIntervalSec') {
      final n = v is num ? v.toInt() : int.tryParse('$v');
      if (n != null && const {10, 20, 30, 60, 120}.contains(n)) out[key] = n;
    }
    if (key == 'launcherIcon' && (v == 'record' || v == 'original')) out[key] = v;
  }
  return out;
}

/// Parses and validates a backup file. Throws [BackupFormatException] when invalid.
BackupData parseBackup(String text) {
  Object? decoded;
  try {
    decoded = jsonDecode(text.trim().replaceFirst('\uFEFF', ''));
  } catch (_) {
    throw const BackupFormatException('not json');
  }
  if (decoded is! Map) throw const BackupFormatException('not an object');
  final root = Map<String, dynamic>.from(decoded);
  if (root['format'] != backupFormat) throw const BackupFormatException('wrong format');
  final version = root['version'];
  if (version is! num || version.toInt() < 1 || version.toInt() > backupSchemaVersion) {
    throw const BackupFormatException('unsupported version');
  }
  final settingsRaw = root['settings'];
  if (settingsRaw != null && settingsRaw is! Map) throw const BackupFormatException('settings');
  final settings = settingsRaw is Map ? Map<String, dynamic>.from(settingsRaw) : <String, dynamic>{};
  final native = _cleanNative(settings['native']);
  settings.remove('native');

  List<dynamic>? listOf(String key) {
    final v = root[key];
    if (v == null) return null;
    if (v is! List) throw BackupFormatException(key);
    return v;
  }

  final playlistsRaw = listOf('playlists');
  final playlists = <UserPlaylist>[];
  for (final item in playlistsRaw ?? const []) {
    if (item is! Map) throw const BackupFormatException('playlist');
    final p = UserPlaylist.fromJson(Map<String, dynamic>.from(item));
    if (p.id.isEmpty || p.name.isEmpty) throw const BackupFormatException('playlist');
    playlists.add(p);
  }

  final schedulesRaw = listOf('schedules');
  final schedules = <Map<String, dynamic>>[];
  for (final item in schedulesRaw ?? const []) {
    if (item is! Map) throw const BackupFormatException('schedule');
    schedules.add(Map<String, dynamic>.from(item));
  }

  final bookmarksRaw = listOf('bookmarks');
  final bookmarks = <SermonBookmark>[];
  for (final item in bookmarksRaw ?? const []) {
    final b = SermonBookmark.fromJson(item);
    if (b == null) throw const BackupFormatException('bookmark');
    bookmarks.add(b);
  }

  final resumeRaw = root.containsKey('resumeMap') ? root['resumeMap'] : root['resume_map'];
  if (resumeRaw != null && resumeRaw is! Map) {
    throw const BackupFormatException('resumeMap');
  }
  final resumeMap = <String, ResumeRecord>{};
  if (resumeRaw is Map) {
    for (final entry in resumeRaw.entries) {
      final val = entry.value;
      if (val is! Map) throw const BackupFormatException('resumeMap');
      final parsed = ResumeRecord.fromJson(Map<String, dynamic>.from(val));
      if (parsed.key.isNotEmpty && parsed.url.isNotEmpty) {
        resumeMap[entry.key.toString()] = parsed;
      }
    }
  }

  final timestampNotesRaw = listOf('timestampNotes');
  final timestampNotes = <TimestampNote>[];
  for (final item in timestampNotesRaw ?? const []) {
    final n = TimestampNote.fromJson(item);
    if (n != null) timestampNotes.add(n);
  }

  final transcriptsRaw = root['transcripts'];
  if (transcriptsRaw != null && transcriptsRaw is! Map) {
    throw const BackupFormatException('transcripts');
  }
  final transcripts = <String, SttTranscript>{};
  if (transcriptsRaw is Map) {
    for (final entry in transcriptsRaw.entries) {
      if (entry.value is! Map) throw const BackupFormatException('transcripts');
      final t = SttTranscript.fromJson(Map<String, dynamic>.from(entry.value as Map));
      if (t != null) transcripts[entry.key.toString()] = t;
    }
  }

  final reviewNotesRaw = root['reviewNotes'];
  if (reviewNotesRaw != null && reviewNotesRaw is! Map) {
    throw const BackupFormatException('reviewNotes');
  }
  final reviewNotes = <String, SermonReviewNote>{};
  if (reviewNotesRaw is Map) {
    for (final entry in reviewNotesRaw.entries) {
      if (entry.value is! Map) throw const BackupFormatException('reviewNotes');
      final r = SermonReviewNote.fromJson(Map<String, dynamic>.from(entry.value as Map));
      if (r != null) reviewNotes[entry.key.toString()] = r;
    }
  }

  if (settingsRaw == null &&
      playlistsRaw == null &&
      schedulesRaw == null &&
      bookmarksRaw == null &&
      resumeRaw == null &&
      timestampNotesRaw == null &&
      transcriptsRaw == null &&
      reviewNotesRaw == null) {
    throw const BackupFormatException('empty');
  }

  return BackupData(
    settings: settings,
    nativeSettings: native,
    playlists: playlists,
    schedules: schedules,
    bookmarks: bookmarks,
    resumeMap: resumeMap,
    timestampNotes: timestampNotes,
    transcripts: transcripts,
    reviewNotes: reviewNotes,
    hasPlaylists: playlistsRaw != null,
    hasSchedules: schedulesRaw != null,
    hasBookmarks: bookmarksRaw != null,
    hasResumeMap: resumeRaw != null,
    hasTimestampNotes: timestampNotesRaw != null,
    hasTranscripts: transcriptsRaw != null,
    hasReviewNotes: reviewNotesRaw != null,
  );
}

String restoreConfirmMessage(BackupData data) =>
    '설정 · 재생목록 ${data.playlists.length}개 · 예약 ${data.schedules.length}개 · 북마크 ${data.bookmarks.length}개'
    '${data.resumeMap.isNotEmpty ? ' · 이어보기 ${data.resumeMap.length}개' : ''}'
    '${data.timestampNotes.isNotEmpty ? ' · 메모 ${data.timestampNotes.length}개' : ''}'
    '${data.transcripts.isNotEmpty ? ' · 원고 ${data.transcripts.length}개' : ''}'
    '${data.reviewNotes.isNotEmpty ? ' · 복습 노트 ${data.reviewNotes.length}개' : ''}를 불러옵니다. '
    '현재 목록을 덮어쓸까요? (저장한 영상·녹음 파일은 지워지지 않아요)';
