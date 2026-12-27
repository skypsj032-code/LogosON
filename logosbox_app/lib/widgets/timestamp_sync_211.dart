import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';
import '../services/sermon_ai.dart';
import '../services/stt_transcript_store.dart';
import '../services/timestamp_note_service.dart';
import '../theme/logos_tokens.dart';

/// 5.26.211: one timestamped line shown in the player (timestamp memo or AI note).
@immutable
class SyncedCue {
  const SyncedCue({
    required this.startMs,
    required this.text,
    required this.source,
  });

  final int startMs;
  final String text;

  /// 'memo' (타임스탬프 메모) or 'ai' (AI 설교 노트 / 원고 타임스탬프 줄).
  final String source;
}

/// 5.26.211: parses [MM:SS] / [HH:MM:SS] lines and finds the active cue.
class TranscriptSyncService {
  TranscriptSyncService._();

  static final RegExp _bracket = RegExp(
    r'[\[\(]\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})\s*[\]\)]',
  );

  static int? _toMs(String? h, String m, String s) {
    final hh = int.tryParse(h ?? '0') ?? 0;
    final mm = int.parse(m);
    final ss = int.parse(s);
    if (ss >= 60) return null;
    if (h != null && mm >= 60) return null;
    return ((hh * 3600) + (mm * 60) + ss) * 1000;
  }

  /// Lines that contain a bracketed timestamp. Text is the line without the stamp.
  static List<SyncedCue> parseTimestampLines(String text, {String source = 'ai'}) {
    final out = <SyncedCue>[];
    for (final raw in text.replaceAll('\r\n', '\n').split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final m = _bracket.firstMatch(line);
      if (m == null) continue;
      final ms = _toMs(m.group(1), m.group(2)!, m.group(3)!);
      if (ms == null) continue;
      var label = ('${line.substring(0, m.start)} ${line.substring(m.end)}')
          .replaceAll('**', '')
          .replaceAll(RegExp(r'^\s*(?:[-*•]\s*)?(?:\d{1,2}[\.\)]\s*)?'), '')
          .replaceAll(RegExp(r'^[\s\-–:.]+|[\s\-–:]+$'), '')
          .trim();
      if (label.isEmpty) label = formatCueTime(ms);
      out.add(SyncedCue(startMs: ms, text: label, source: source));
    }
    out.sort((a, b) => a.startMs.compareTo(b.startMs));
    return out;
  }

  static List<SyncedCue> fromNotes(List<TimestampNote> notes) {
    final out = [
      for (final n in notes)
        SyncedCue(
          startMs: n.positionMs < 0 ? 0 : n.positionMs,
          text: n.memo.trim().isEmpty ? '메모 · ${formatCueTime(n.positionMs)}' : n.memo.trim(),
          source: 'memo',
        ),
    ]..sort((a, b) => a.startMs.compareTo(b.startMs));
    return out;
  }

  static List<SyncedCue> fromReviewNote(SermonReviewNote? note) {
    if (note == null) return const [];
    final out = <SyncedCue>[
      for (final c in note.chapters)
        if (c.startSeconds >= 0 && c.title.trim().isNotEmpty)
          SyncedCue(startMs: c.startSeconds * 1000, text: c.title.trim(), source: 'ai'),
    ];
    if (out.isEmpty) out.addAll(parseTimestampLines(note.fallbackText));
    out.sort((a, b) => a.startMs.compareTo(b.startMs));
    return out;
  }

  /// Memo cues first; AI cues at the same second are kept only if no memo exists there.
  static List<SyncedCue> merge(List<SyncedCue> memos, List<SyncedCue> ai) {
    final out = <SyncedCue>[...memos];
    final memoSeconds = memos.map((c) => c.startMs ~/ 1000).toSet();
    for (final c in ai) {
      if (!memoSeconds.contains(c.startMs ~/ 1000)) out.add(c);
    }
    out.sort((a, b) => a.startMs.compareTo(b.startMs));
    return out;
  }

  /// Index of the cue covering [positionMs] (last cue whose start <= position),
  /// or -1 before the first cue / when empty.
  static int activeIndex(List<SyncedCue> cues, int positionMs) {
    var active = -1;
    for (var i = 0; i < cues.length; i++) {
      if (cues[i].startMs <= positionMs) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  static String formatCueTime(int ms) {
    final total = ms < 0 ? 0 : ms ~/ 1000;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  /// Loads cues for [video] from timestamp memos, the AI review note and the transcript.
  static Future<List<SyncedCue>> loadFor(VideoItem video) async {
    final memos = <SyncedCue>[];
    try {
      final svc = TimestampNoteService.instance;
      await svc.load();
      memos.addAll(fromNotes(svc.notesFor(video)));
    } catch (_) {}
    final ai = <SyncedCue>[];
    try {
      final store = await SermonReviewStore.open();
      final note = store.get(video.url) ??
          (video.detailUrl.isNotEmpty ? store.get(video.detailUrl) : null);
      ai.addAll(fromReviewNote(note));
    } catch (_) {}
    if (ai.isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final t = SttTranscriptStore.fromPrefs(prefs).getTranscript(video.url);
        if (t != null) ai.addAll(parseTimestampLines(t.text));
      } catch (_) {}
    }
    return merge(memos, ai);
  }
}

/// 5.26.211: player panel that highlights the cue for the current position.
/// Hidden when the current video has no timestamped memo or AI note lines.
class TimestampSyncPanel211 extends StatefulWidget {
  const TimestampSyncPanel211({
    super.key,
    required this.video,
    required this.positionMs,
    required this.onSeek,
    this.cuesLoader,
  });

  final VideoItem video;
  final int positionMs;
  final Future<void> Function(int positionMs) onSeek;

  @visibleForTesting
  final Future<List<SyncedCue>> Function(VideoItem video)? cuesLoader;

  @override
  State<TimestampSyncPanel211> createState() => _TimestampSyncPanel211State();
}

class _TimestampSyncPanel211State extends State<TimestampSyncPanel211> {
  List<SyncedCue> _cues = const [];
  String _loadedKey = '';
  int _seenRevision = -1;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    TimestampNoteService.instance.addListener(_onNotesChanged);
    _reload();
  }

  @override
  void didUpdateWidget(covariant TimestampSyncPanel211 oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.video.url != widget.video.url ||
        oldWidget.video.resumeKey != widget.video.resumeKey) {
      _reload();
    }
  }

  @override
  void dispose() {
    TimestampNoteService.instance.removeListener(_onNotesChanged);
    super.dispose();
  }

  void _onNotesChanged() {
    if (mounted) _reload();
  }

  Future<void> _reload() async {
    final key = '${widget.video.resumeKey}|${widget.video.url}';
    _loadedKey = key;
    final revision = ++_seenRevision;
    List<SyncedCue> cues;
    try {
      cues = await (widget.cuesLoader ?? TranscriptSyncService.loadFor)(widget.video);
    } catch (_) {
      cues = const [];
    }
    if (!mounted || _loadedKey != key || revision != _seenRevision) return;
    setState(() => _cues = cues);
  }

  List<int> _visibleIndices(int active) {
    if (_expanded || _cues.length <= 3) {
      return List<int>.generate(_cues.length, (i) => i);
    }
    final center = active < 0 ? 0 : active;
    final start = (center - 1).clamp(0, _cues.length - 3);
    return <int>[start, start + 1, start + 2];
  }

  @override
  Widget build(BuildContext context) {
    if (_cues.isEmpty) return const SizedBox.shrink();
    final c = context.logos;
    final active = TranscriptSyncService.activeIndex(_cues, widget.positionMs);
    final indices = _visibleIndices(active);
    return Padding(
      key: const ValueKey('timestamp-sync-panel'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '타임스탬프 메모 · 자막',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: c.ink),
                ),
              ),
              if (_cues.length > 3)
                TextButton(
                  key: const ValueKey('timestamp-sync-toggle'),
                  onPressed: () => setState(() => _expanded = !_expanded),
                  child: Text(_expanded ? '접기' : '전체 보기 (${_cues.length})'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (final i in indices)
            _CueTile(
              cue: _cues[i],
              index: i,
              active: i == active,
              onTap: () => widget.onSeek(_cues[i].startMs),
            ),
        ],
      ),
    );
  }
}

class _CueTile extends StatelessWidget {
  const _CueTile({
    required this.cue,
    required this.index,
    required this.active,
    required this.onTap,
  });

  final SyncedCue cue;
  final int index;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Semantics(
      selected: active,
      button: true,
      label: '${active ? '지금 재생 구간, ' : ''}${TranscriptSyncService.formatCueTime(cue.startMs)} ${cue.text}',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: active ? c.softRed : Colors.transparent,
          borderRadius: BorderRadius.circular(LogosGeometry.subCardRadius),
          child: InkWell(
            key: ValueKey('timestamp-sync-cue-$index'),
            borderRadius: BorderRadius.circular(LogosGeometry.subCardRadius),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: active ? c.softRed : c.surfaceMuted.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(LogosGeometry.subCardRadius),
              ),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 64),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                      TranscriptSyncService.formatCueTime(cue.startMs),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        color: active ? c.accent : c.secondary,
                      ),
                    ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      cue.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                        color: c.ink,
                      ),
                    ),
                  ),
                  if (active)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(Icons.graphic_eq_rounded, size: 18, color: c.accent),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
