import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';

/// 5.26.210: a memo pinned to a playback moment (타임스탬프 메모).
@immutable
class TimestampNote {
  const TimestampNote({
    required this.id,
    required this.video,
    required this.positionMs,
    required this.memo,
    required this.createdAtMs,
    this.updatedAtMs = 0,
    this.audioOnly = false,
  });

  final String id;
  final VideoItem video;
  final int positionMs;
  final String memo;
  final int createdAtMs;
  final int updatedAtMs;
  final bool audioOnly;

  TimestampNote copyWith({String? memo, int? updatedAtMs}) => TimestampNote(
        id: id,
        video: video,
        positionMs: positionMs,
        memo: memo ?? this.memo,
        createdAtMs: createdAtMs,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
        audioOnly: audioOnly,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'video': video.toJson(),
        'positionMs': positionMs,
        'memo': memo,
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
        'audioOnly': audioOnly,
      };

  static TimestampNote? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final videoRaw = json['video'];
    if (videoRaw is! Map) return null;
    final video = VideoItem.fromJson(Map<String, dynamic>.from(videoRaw));
    if (video.url.isEmpty) return null;
    final created = (json['createdAtMs'] as num?)?.toInt() ?? 0;
    final ms = (json['positionMs'] as num?)?.toInt() ?? 0;
    final id = (json['id'] as String?) ?? '';
    return TimestampNote(
      id: id.isNotEmpty ? id : 'ts_${created}_$ms',
      video: video,
      positionMs: ms < 0 ? 0 : ms,
      memo: (json['memo'] as String?) ?? '',
      createdAtMs: created,
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
      audioOnly: json['audioOnly'] == true,
    );
  }
}

/// 5.26.210: persistent timestamp memos in SharedPreferences (newest first).
class TimestampNoteService extends ChangeNotifier {
  TimestampNoteService._();
  static final TimestampNoteService instance = TimestampNoteService._();

  static const String prefsKey = 'logoson_timestamp_notes_210';

  List<TimestampNote> _notes = <TimestampNote>[];
  bool _loaded = false;
  int _seq = 0;

  List<TimestampNote> get notes => List.unmodifiable(_notes);
  bool get loaded => _loaded;

  List<TimestampNote> notesFor(VideoItem video) => _notes
      .where((n) =>
          n.video.resumeKey == video.resumeKey ||
          (n.video.url.isNotEmpty && n.video.url == video.url))
      .toList(growable: false)
    ..sort((a, b) => a.positionMs.compareTo(b.positionMs));

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      final parsed = <TimestampNote>[];
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final note = TimestampNote.fromJson(item);
            if (note != null) parsed.add(note);
          }
        }
      }
      parsed.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
      _notes = parsed;
    } catch (_) {
      _notes = <TimestampNote>[];
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        prefsKey,
        jsonEncode(_notes.map((n) => n.toJson()).toList(growable: false)),
      );
    } catch (_) {}
  }

  Future<TimestampNote> add(
    VideoItem video,
    int positionMs, {
    String memo = '',
    bool audioOnly = false,
  }) async {
    await load();
    final now = DateTime.now().millisecondsSinceEpoch;
    final note = TimestampNote(
      id: 'ts_${now}_${_seq++}',
      video: video,
      positionMs: positionMs < 0 ? 0 : positionMs,
      memo: memo.trim(),
      createdAtMs: now,
      audioOnly: audioOnly,
    );
    _notes = [note, ..._notes];
    await _save();
    notifyListeners();
    return note;
  }

  Future<void> updateMemo(String id, String memo) async {
    await load();
    final idx = _notes.indexWhere((n) => n.id == id);
    if (idx < 0) return;
    final updated = List<TimestampNote>.from(_notes);
    updated[idx] = updated[idx].copyWith(
      memo: memo.trim(),
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _notes = updated;
    await _save();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    await load();
    final before = _notes.length;
    _notes = _notes.where((n) => n.id != id).toList();
    if (_notes.length == before) return;
    await _save();
    notifyListeners();
  }

  /// Replaces all saved timestamp notes (used by backup restore).
  Future<void> replaceAll(List<TimestampNote> items) async {
    final sorted = List<TimestampNote>.from(items)
      ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    _notes = sorted;
    _loaded = true;
    await _save();
    notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    _notes = <TimestampNote>[];
    _loaded = false;
  }
}
