import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'stt_models.dart';

/// 5.26.207: AI sermon review suite - pure, testable logic.
/// Nothing here stores or logs API keys; keys stay in the native
/// KeyStore-backed logoson_stt_secrets store.

// ---------------------------------------------------------------------------
// Timestamps
// ---------------------------------------------------------------------------

final RegExp kBracketTimestampPattern =
    RegExp(r'[\[\(]\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})\s*[\]\)]');

/// Parses mm:ss, hh:mm:ss, [mm:ss], (hh:mm:ss) into seconds.
int? parseTimestampSeconds(String raw) {
  final m = RegExp(r'^\s*[\[\(]?\s*(?:(\d{1,2}):)?(\d{1,2}):(\d{2})\s*[\]\)]?\s*$')
      .firstMatch(raw);
  if (m == null) return null;
  final h = int.tryParse(m.group(1) ?? '0') ?? 0;
  final mi = int.parse(m.group(2)!);
  final s = int.parse(m.group(3)!);
  if (s >= 60) return null;
  if (m.group(1) != null && mi >= 60) return null;
  return h * 3600 + mi * 60 + s;
}

String _two(int n) => n.toString().padLeft(2, '0');

String formatTimestamp(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  if (h > 0) return '$h:${_two(m)}:${_two(sec)}';
  return '${_two(m)}:${_two(sec)}';
}

class TimestampHit {
  const TimestampHit(this.seconds, this.start, this.end);
  final int seconds;
  final int start;
  final int end;
}

/// Finds bracketed timestamps such as [12:34] or [1:02:03].
List<TimestampHit> findBracketTimestamps(String text) {
  final out = <TimestampHit>[];
  for (final m in kBracketTimestampPattern.allMatches(text)) {
    final sec = parseTimestampSeconds(m.group(0)!);
    if (sec != null) out.add(TimestampHit(sec, m.start, m.end));
  }
  return out;
}

String stripBracketTimestamps(String text) => text
    .replaceAll(kBracketTimestampPattern, ' ')
    .replaceAll(RegExp(r'\s{2,}'), ' ')
    .trim();

// ---------------------------------------------------------------------------
// 1. 4단 설교 복습 노트
// ---------------------------------------------------------------------------

class SermonVerseRef {
  const SermonVerseRef({required this.text, this.seconds});
  final String text;
  final int? seconds;

  Map<String, dynamic> toJson() => {'text': text, if (seconds != null) 'seconds': seconds};

  static SermonVerseRef fromJson(Map<String, dynamic> j) => SermonVerseRef(
        text: (j['text'] as String?) ?? '',
        seconds: (j['seconds'] as num?)?.toInt(),
      );
}

class SermonChapter {
  const SermonChapter({required this.title, required this.startSeconds});
  final String title;
  final int startSeconds;

  Map<String, dynamic> toJson() => {'title': title, 'startSeconds': startSeconds};

  static SermonChapter fromJson(Map<String, dynamic> j) => SermonChapter(
        title: (j['title'] as String?) ?? '',
        startSeconds: (j['startSeconds'] as num?)?.toInt() ?? 0,
      );
}

class SermonReviewNote {
  const SermonReviewNote({
    required this.recordingUri,
    required this.title,
    this.summary = const [],
    this.verses = const [],
    this.prayers = const [],
    this.questions = const [],
    this.chapters = const [],
    this.fallbackText = '',
    this.structured = true,
    this.updatedAtMs = 0,
  });

  final String recordingUri;
  final String title;
  final List<String> summary;
  final List<SermonVerseRef> verses;
  final List<String> prayers;
  final List<String> questions;
  final List<SermonChapter> chapters;

  /// Original text, kept for plain-text fallback display and search.
  final String fallbackText;
  final bool structured;
  final int updatedAtMs;

  bool get isEmpty =>
      summary.isEmpty &&
      verses.isEmpty &&
      prayers.isEmpty &&
      questions.isEmpty &&
      fallbackText.trim().isEmpty;

  /// Representative verse for the 은혜 말씀 card.
  String get graceQuote {
    if (verses.isNotEmpty) return stripBracketTimestamps(verses.first.text);
    if (summary.isNotEmpty) return summary.first;
    final t = fallbackText.trim();
    return t.length > 120 ? '${t.substring(0, 120)}…' : t;
  }

  SermonReviewNote copyWith({List<SermonChapter>? chapters, int? updatedAtMs}) =>
      SermonReviewNote(
        recordingUri: recordingUri,
        title: title,
        summary: summary,
        verses: verses,
        prayers: prayers,
        questions: questions,
        chapters: chapters ?? this.chapters,
        fallbackText: fallbackText,
        structured: structured,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      );

  String get searchableText {
    final b = StringBuffer()..writeln(title);
    for (final s in summary) {
      b.writeln(s);
    }
    for (final v in verses) {
      b.writeln(v.text);
    }
    for (final p in prayers) {
      b.writeln(p);
    }
    for (final q in questions) {
      b.writeln(q);
    }
    if (!structured) b.writeln(fallbackText);
    return b.toString();
  }

  /// KakaoTalk / SMS friendly plain text.
  String toShareText() {
    final b = StringBuffer()..writeln('[설교 복습 노트] $title');
    if (!structured) {
      b
        ..writeln()
        ..writeln(fallbackText.trim());
      return b.toString().trim();
    }
    void section(String head, List<String> items) {
      if (items.isEmpty) return;
      b
        ..writeln()
        ..writeln(head);
      for (var i = 0; i < items.length; i++) {
        b.writeln('${i + 1}. ${items[i]}');
      }
    }

    section('1) 핵심 메시지 3줄 요약', summary);
    if (verses.isNotEmpty) {
      b
        ..writeln()
        ..writeln('2) 인용 성경 구절');
      for (final v in verses) {
        b.writeln('- ${v.text}');
      }
    }
    section('3) 이번 주 기도 제목', prayers);
    section('4) 구역·가족 나눔 질문', questions);
    if (chapters.isNotEmpty) {
      b
        ..writeln()
        ..writeln('설교 목차');
      for (final c in chapters) {
        b.writeln('[${formatTimestamp(c.startSeconds)}] ${c.title}');
      }
    }
    b
      ..writeln()
      ..write('- 로고스온');
    return b.toString().trim();
  }

  Map<String, dynamic> toJson() => {
        'recordingUri': recordingUri,
        'title': title,
        'summary': summary,
        'verses': [for (final v in verses) v.toJson()],
        'prayers': prayers,
        'questions': questions,
        'chapters': [for (final c in chapters) c.toJson()],
        'fallbackText': fallbackText,
        'structured': structured,
        'updatedAtMs': updatedAtMs,
      };

  static List<String> _strs(Object? v) =>
      v is List ? [for (final e in v) if (e is String) e] : const [];

  static SermonReviewNote? fromJson(Map<String, dynamic> j) {
    final uri = (j['recordingUri'] as String?) ?? '';
    if (uri.isEmpty) return null;
    return SermonReviewNote(
      recordingUri: uri,
      title: (j['title'] as String?) ?? '설교',
      summary: _strs(j['summary']),
      verses: j['verses'] is List
          ? [
              for (final e in j['verses'] as List)
                if (e is Map) SermonVerseRef.fromJson(Map<String, dynamic>.from(e)),
            ]
          : const [],
      prayers: _strs(j['prayers']),
      questions: _strs(j['questions']),
      chapters: j['chapters'] is List
          ? [
              for (final e in j['chapters'] as List)
                if (e is Map) SermonChapter.fromJson(Map<String, dynamic>.from(e)),
            ]
          : const [],
      fallbackText: (j['fallbackText'] as String?) ?? '',
      structured: j['structured'] != false,
      updatedAtMs: (j['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

enum _NoteSection { none, summary, verses, prayers, questions, chapters }

_NoteSection _headingOf(String line) {
  final l = line.replaceAll(RegExp(r'[#*_>]'), ' ').trim();
  if (l.length > 40) return _NoteSection.none;
  if (RegExp(r'목차|챕터|chapter', caseSensitive: false).hasMatch(l)) {
    return _NoteSection.chapters;
  }
  if (RegExp(r'핵심\s*(메시지|내용)|3줄\s*요약|요약').hasMatch(l)) return _NoteSection.summary;
  if (RegExp(r'성경\s*구절|인용\s*성경|본문\s*말씀|말씀\s*구절').hasMatch(l)) {
    return _NoteSection.verses;
  }
  if (RegExp(r'기도\s*제목').hasMatch(l)) return _NoteSection.prayers;
  if (RegExp(r'나눔\s*질문|토론\s*질문|적용\s*질문').hasMatch(l)) {
    return _NoteSection.questions;
  }
  return _NoteSection.none;
}

String _stripBullet(String line) {
  var l = line.trim();
  l = l.replaceFirst(RegExp(r'^(?:[-*•·▪◦]|\(?\d{1,2}[\.\)]|[①-⑳])\s*'), '');
  return l.replaceAll('**', '').trim();
}

void _addNoteItem(
  _NoteSection section,
  String item,
  List<String> summary,
  List<SermonVerseRef> verses,
  List<String> prayers,
  List<String> questions,
  List<String> chapterLines,
) {
  switch (section) {
    case _NoteSection.summary:
      summary.add(item);
    case _NoteSection.verses:
      final hits = findBracketTimestamps(item);
      verses.add(SermonVerseRef(text: item, seconds: hits.isEmpty ? null : hits.first.seconds));
    case _NoteSection.prayers:
      prayers.add(item);
    case _NoteSection.questions:
      questions.add(item);
    case _NoteSection.chapters:
      chapterLines.add(item);
    case _NoteSection.none:
      break;
  }
}

/// Parses AI output (Markdown / numbered headings) into a 4-part note.
/// Plain text without recognizable headings falls back gracefully.
SermonReviewNote parseSermonReviewNote(
  String raw, {
  required String recordingUri,
  required String title,
  int? durationSeconds,
}) {
  final text = raw.replaceAll('\r\n', '\n').trim();
  final summary = <String>[];
  final verses = <SermonVerseRef>[];
  final prayers = <String>[];
  final questions = <String>[];
  final chapterLines = <String>[];
  var current = _NoteSection.none;
  var headings = 0;

  for (final rawLine in text.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final head = _headingOf(line);
    if (head != _NoteSection.none) {
      current = head;
      headings++;
      final idx = line.indexOf(RegExp(r'[:：]'));
      if (idx > 0 && idx < line.length - 1) {
        final rest = _stripBullet(line.substring(idx + 1));
        if (rest.isNotEmpty) {
          _addNoteItem(current, rest, summary, verses, prayers, questions, chapterLines);
        }
      }
      continue;
    }
    if (current == _NoteSection.none) continue;
    final item = _stripBullet(line);
    if (item.isEmpty) continue;
    _addNoteItem(current, item, summary, verses, prayers, questions, chapterLines);
  }

  final structured = headings >= 2 &&
      (summary.isNotEmpty || verses.isNotEmpty || prayers.isNotEmpty || questions.isNotEmpty);
  final chapters = structured
      ? validateChapters(parseChapterLines(chapterLines.join('\n')),
          durationSeconds: durationSeconds)
      : const <SermonChapter>[];

  var checkedVerses = verses;
  if (durationSeconds != null && durationSeconds > 0) {
    checkedVerses = [
      for (final v in verses)
        if (v.seconds != null && v.seconds! > durationSeconds)
          SermonVerseRef(text: stripBracketTimestamps(v.text))
        else
          v,
    ];
  }

  return SermonReviewNote(
    recordingUri: recordingUri,
    title: title,
    summary: structured ? summary : const [],
    verses: structured ? checkedVerses : const [],
    prayers: structured ? prayers : const [],
    questions: structured ? questions : const [],
    chapters: chapters,
    fallbackText: text,
    structured: structured,
    updatedAtMs: DateTime.now().millisecondsSinceEpoch,
  );
}

// ---------------------------------------------------------------------------
// 2. 자동 목차 + 타임스탬프 검증
// ---------------------------------------------------------------------------

/// Parses chapter lines: [12:34] 제목, 12:34 제목, 제목 - 12:34, 제목 [12:34].
List<SermonChapter> parseChapterLines(String raw) {
  final out = <SermonChapter>[];
  final lead = RegExp(r'^\s*(?:[-*•]\s*)?(?:\d{1,2}[\.\)]\s*)?[\[\(]?((?:(?:\d{1,2}):)?\d{1,2}:\d{2})[\]\)]?\s*[-–:.]?\s*(.+)$');
  final tail = RegExp(r'^\s*(?:[-*•]\s*)?(.+?)\s*[-–]?\s*[\(\[]?((?:(?:\d{1,2}):)?\d{1,2}:\d{2})[\)\]]?\s*$');
  for (final rawLine in raw.replaceAll('\r\n', '\n').split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    String? t;
    String? title;
    final m1 = lead.firstMatch(line);
    if (m1 != null) {
      t = m1.group(1);
      title = m1.group(2);
    } else {
      final m2 = tail.firstMatch(line);
      if (m2 != null) {
        title = m2.group(1);
        t = m2.group(2);
      }
    }
    if (t == null || title == null) continue;
    final sec = parseTimestampSeconds(t);
    if (sec == null) continue;
    final clean =
        title.replaceAll('**', '').replaceAll(RegExp(r'^[-–:.\s]+|[-–\s]+$'), '').trim();
    if (clean.isEmpty) continue;
    out.add(SermonChapter(title: clean, startSeconds: sec));
  }
  return out;
}

/// Anti-hallucination: drops negative or out-of-duration timestamps, removes
/// duplicate starts, and sorts by start time. When [durationSeconds] is
/// unknown (null or <= 0) only negative values are dropped.
List<SermonChapter> validateChapters(
  List<SermonChapter> chapters, {
  int? durationSeconds,
}) {
  final seen = <int>{};
  final out = <SermonChapter>[];
  for (final c in chapters) {
    if (c.startSeconds < 0) continue;
    if (durationSeconds != null && durationSeconds > 0 && c.startSeconds > durationSeconds) {
      continue;
    }
    if (c.title.trim().isEmpty) continue;
    if (!seen.add(c.startSeconds)) continue;
    out.add(c);
  }
  out.sort((a, b) => a.startSeconds.compareTo(b.startSeconds));
  return out;
}

/// Builds chapters from transcript lines that start with [mm:ss].
List<SermonChapter> chaptersFromTranscript(String transcript, {int? durationSeconds}) {
  final list = <SermonChapter>[];
  for (final line in transcript.split('\n')) {
    final hits = findBracketTimestamps(line);
    if (hits.isEmpty || hits.first.start > 2) continue;
    var title = line.substring(hits.first.end).trim();
    if (title.length > 28) title = '${title.substring(0, 28).trim()}…';
    if (title.isEmpty) title = '구간 ${list.length + 1}';
    list.add(SermonChapter(title: title, startSeconds: hits.first.seconds));
  }
  return validateChapters(list, durationSeconds: durationSeconds);
}

/// Local (no-AI) outline: splits the transcript into [count] parts by text
/// position and maps them onto the real audio duration. Returns an empty list
/// when the duration is unknown, so guessed timestamps are never shown.
List<SermonChapter> generateLocalChapters(
  String transcript, {
  required int? durationSeconds,
  int count = 5,
}) {
  final text = transcript.trim();
  if (text.isEmpty || durationSeconds == null || durationSeconds <= 0) return const [];
  final fromTs = chaptersFromTranscript(text, durationSeconds: durationSeconds);
  if (fromTs.length >= 2) return fromTs;
  final paragraphs =
      text.split(RegExp(r'\n+')).map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
  final units = paragraphs.length >= count
      ? paragraphs
      : text
          .split(RegExp(r'(?<=[.!?])\s+'))
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();
  if (units.isEmpty) return const [];
  final n = units.length < count ? units.length : count;
  final totalChars = units.fold<int>(0, (a, b) => a + b.length);
  if (totalChars == 0) return const [];
  final out = <SermonChapter>[];
  for (var i = 0; i < n; i++) {
    final target = (totalChars * i / n).floor();
    var consumed = 0;
    var unitIdx = 0;
    while (unitIdx < units.length - 1 && consumed + units[unitIdx].length <= target) {
      consumed += units[unitIdx].length;
      unitIdx++;
    }
    var title = units[unitIdx];
    if (title.length > 26) title = '${title.substring(0, 26).trim()}…';
    final start = i == 0 ? 0 : (durationSeconds * consumed / totalChars).round();
    out.add(SermonChapter(title: title, startSeconds: start));
  }
  return validateChapters(out, durationSeconds: durationSeconds);
}

// ---------------------------------------------------------------------------
// 3. 저장된 설교 원고 통합 전문 검색
// ---------------------------------------------------------------------------

class TranscriptSearchDoc {
  const TranscriptSearchDoc({
    required this.recordingUri,
    required this.title,
    required this.text,
    this.source = '받아쓰기',
    this.durationSeconds,
  });

  final String recordingUri;
  final String title;
  final String text;
  final String source;
  final int? durationSeconds;
}

class TranscriptSearchHit {
  const TranscriptSearchHit({
    required this.recordingUri,
    required this.title,
    required this.source,
    required this.snippet,
    required this.matchStart,
    required this.matchEnd,
    this.seconds,
  });

  final String recordingUri;
  final String title;
  final String source;
  final String snippet;
  final int matchStart;
  final int matchEnd;
  final int? seconds;
}

List<TranscriptSearchHit> searchTranscripts(
  List<TranscriptSearchDoc> docs,
  String query, {
  int maxHits = 60,
  int contextChars = 40,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final hits = <TranscriptSearchHit>[];
  for (final doc in docs) {
    final flat = doc.text.replaceAll('\n', ' ');
    final lower = flat.toLowerCase();
    var from = 0;
    var perDoc = 0;
    while (perDoc < 5) {
      final idx = lower.indexOf(q, from);
      if (idx < 0) break;
      final start = (idx - contextChars).clamp(0, flat.length);
      final end = (idx + q.length + contextChars).clamp(0, flat.length);
      final prefix = start > 0 ? '…' : '';
      final suffix = end < flat.length ? '…' : '';
      final snippet = '$prefix${flat.substring(start, end)}$suffix';
      final matchStart = idx - start + prefix.length;
      int? seconds;
      final before = findBracketTimestamps(flat.substring(0, idx));
      if (before.isNotEmpty) {
        seconds = before.last.seconds;
        final d = doc.durationSeconds;
        if (d != null && d > 0 && seconds > d) seconds = null;
      }
      hits.add(TranscriptSearchHit(
        recordingUri: doc.recordingUri,
        title: doc.title,
        source: doc.source,
        snippet: snippet,
        matchStart: matchStart,
        matchEnd: matchStart + q.length,
        seconds: seconds,
      ));
      perDoc++;
      from = idx + q.length;
      if (hits.length >= maxHits) return hits;
    }
    if (perDoc == 0 && doc.title.toLowerCase().contains(q)) {
      final at = doc.title.toLowerCase().indexOf(q);
      hits.add(TranscriptSearchHit(
        recordingUri: doc.recordingUri,
        title: doc.title,
        source: doc.source,
        snippet: doc.title,
        matchStart: at,
        matchEnd: at + q.length,
      ));
    }
  }
  return hits;
}

// ---------------------------------------------------------------------------
// 5. 교회·성경 고유명사 보정 사전
// ---------------------------------------------------------------------------

class SermonTerminologyCorrector {
  const SermonTerminologyCorrector._();

  static const List<String> bibleBooks = [
    '창세기', '출애굽기', '레위기', '민수기', '신명기', '여호수아', '사사기', '룻기',
    '사무엘상', '사무엘하', '열왕기상', '열왕기하', '역대상', '역대하', '에스라', '느헤미야',
    '에스더', '욥기', '시편', '잠언', '전도서', '아가', '이사야', '예레미야',
    '예레미야애가', '에스겔', '다니엘', '호세아', '요엘', '아모스', '오바댜', '요나',
    '미가', '나훔', '하박국', '스바냐', '학개', '스가랴', '말라기',
    '마태복음', '마가복음', '누가복음', '요한복음', '사도행전', '로마서', '고린도전서', '고린도후서',
    '갈라디아서', '에베소서', '빌립보서', '골로새서', '데살로니가전서', '데살로니가후서', '디모데전서', '디모데후서',
    '디도서', '빌레몬서', '히브리서', '야고보서', '베드로전서', '베드로후서', '요한일서', '요한이서',
    '요한삼서', '유다서', '요한계시록',
  ];

  /// Wrong / spaced form → correct form. Applied longest-first.
  static const Map<String, String> dictionary = {
    '연세 중앙 교회': '연세중앙교회',
    '연세중앙 교회': '연세중앙교회',
    '연세 중앙교회': '연세중앙교회',
    '연세중항교회': '연세중앙교회',
    '윤석 전 목사': '윤석전 목사',
    '윤 석전 목사': '윤석전 목사',
    '윤석전목사': '윤석전 목사',
    '성 령': '성령',
    '성녕': '성령',
    '성령 님': '성령님',
    '십자 가': '십자가',
    '십짜가': '십자가',
    '예물 찬양': '예물찬양',
    '예물 창양': '예물찬양',
    '헌금 송': '헌금송',
    '삼일 예배': '삼일예배',
    '3일 예배': '삼일예배',
    '금요 철야': '금요철야',
    '금요철 야': '금요철야',
    '수요 예배': '수요예배',
    '새벽 예배': '새벽예배',
    '여 호와': '여호와',
    '할렐루 야': '할렐루야',
    '아 멘': '아멘',
    '성경 대학': '성경대학',
  };

  static String correct(String text) {
    if (text.isEmpty) return text;
    var out = text;
    final keys = dictionary.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    // Two passes so chained fixes apply, e.g. '성 령 님' -> '성령 님' -> '성령님'.
    for (var pass = 0; pass < 2; pass++) {
      for (final k in keys) {
        out = out.replaceAll(k, dictionary[k]!);
      }
    }
    // Collapse spaces inside Bible book names split by ASR, e.g. '베드로 전서'.
    for (final book in bibleBooks) {
      if (book.length < 3) continue;
      for (var i = 1; i < book.length; i++) {
        final spaced = '${book.substring(0, i)} ${book.substring(i)}';
        if (out.contains(spaced)) out = out.replaceAll(spaced, book);
      }
    }
    return out;
  }
}

// ---------------------------------------------------------------------------
// 5. 장시간 구간 분할·이어받기
// ---------------------------------------------------------------------------

class SttChunkProgress {
  const SttChunkProgress({
    required this.recordingUri,
    required this.providerId,
    required this.model,
    required this.chunkCount,
    required this.chunkStartsMs,
    required this.completed,
    required this.updatedAtMs,
  });

  final String recordingUri;
  final String providerId;
  final String model;
  final int chunkCount;
  final List<int> chunkStartsMs;

  /// chunk index → transcribed text
  final Map<int, String> completed;
  final int updatedAtMs;

  int get completedCount => completed.length;

  /// True when the saved progress belongs to the same audio split & engine.
  bool matches({
    required String providerId,
    required String model,
    required List<SttAudioChunk> chunks,
  }) {
    if (this.providerId != providerId || this.model != model) return false;
    if (chunkCount != chunks.length) return false;
    if (chunkStartsMs.length != chunks.length) return false;
    for (var i = 0; i < chunks.length; i++) {
      if (chunkStartsMs[i] != chunks[i].startMs) return false;
    }
    return true;
  }

  /// First chunk index not yet completed (chunkCount when all done).
  int get nextChunkIndex {
    var i = 0;
    while (completed.containsKey(i)) {
      i++;
    }
    return i;
  }

  SttChunkProgress withChunk(int index, String text) => SttChunkProgress(
        recordingUri: recordingUri,
        providerId: providerId,
        model: model,
        chunkCount: chunkCount,
        chunkStartsMs: chunkStartsMs,
        completed: {...completed, index: text},
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );

  Map<String, dynamic> toJson() => {
        'recordingUri': recordingUri,
        'providerId': providerId,
        'model': model,
        'chunkCount': chunkCount,
        'chunkStartsMs': chunkStartsMs,
        'completed': {for (final e in completed.entries) '${e.key}': e.value},
        'updatedAtMs': updatedAtMs,
      };

  static SttChunkProgress? fromJson(Map<String, dynamic> j) {
    final uri = (j['recordingUri'] as String?) ?? '';
    if (uri.isEmpty) return null;
    final done = <int, String>{};
    final rawDone = j['completed'];
    if (rawDone is Map) {
      for (final e in rawDone.entries) {
        final k = int.tryParse('${e.key}');
        if (k != null && e.value is String) done[k] = e.value as String;
      }
    }
    return SttChunkProgress(
      recordingUri: uri,
      providerId: (j['providerId'] as String?) ?? '',
      model: (j['model'] as String?) ?? '',
      chunkCount: (j['chunkCount'] as num?)?.toInt() ?? 0,
      chunkStartsMs: j['chunkStartsMs'] is List
          ? [for (final v in j['chunkStartsMs'] as List) (v as num).toInt()]
          : const [],
      completed: done,
      updatedAtMs: (j['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  static SttChunkProgress start({
    required String recordingUri,
    required String providerId,
    required String model,
    required List<SttAudioChunk> chunks,
  }) =>
      SttChunkProgress(
        recordingUri: recordingUri,
        providerId: providerId,
        model: model,
        chunkCount: chunks.length,
        chunkStartsMs: [for (final c in chunks) c.startMs],
        completed: const {},
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
}

/// Non-secret persisted chunk progress (transcript text only, never keys).
class SttChunkProgressStore {
  SttChunkProgressStore._(this._prefs);
  final SharedPreferences _prefs;
  static const _key = 'logosbox.stt_chunk_progress_v1';

  static Future<SttChunkProgressStore> open() async =>
      SttChunkProgressStore._(await SharedPreferences.getInstance());

  Map<String, dynamic> _all() {
    final raw = _prefs.getString(_key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final d = jsonDecode(raw);
      return d is Map ? Map<String, dynamic>.from(d) : {};
    } catch (_) {
      return {};
    }
  }

  SttChunkProgress? load(String recordingUri) {
    final v = _all()[recordingUri];
    if (v is! Map) return null;
    return SttChunkProgress.fromJson(Map<String, dynamic>.from(v));
  }

  Future<void> save(SttChunkProgress p) async {
    final all = _all();
    all[p.recordingUri] = p.toJson();
    await _prefs.setString(_key, jsonEncode(all));
  }

  Future<void> clear(String recordingUri) async {
    final all = _all();
    if (all.remove(recordingUri) != null) {
      await _prefs.setString(_key, jsonEncode(all));
    }
  }
}

/// Saved 4-part review notes (non-secret).
class SermonReviewStore {
  SermonReviewStore._(this._prefs);
  final SharedPreferences _prefs;
  static const _key = 'logosbox.sermon_review_notes_v1';

  static Future<SermonReviewStore> open() async =>
      SermonReviewStore._(await SharedPreferences.getInstance());

  Map<String, SermonReviewNote> loadAll() {
    final raw = _prefs.getString(_key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final d = jsonDecode(raw);
      if (d is! Map) return {};
      final out = <String, SermonReviewNote>{};
      for (final e in d.entries) {
        if (e.value is Map) {
          final n = SermonReviewNote.fromJson(Map<String, dynamic>.from(e.value as Map));
          if (n != null) out['${e.key}'] = n;
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  SermonReviewNote? get(String recordingUri) => loadAll()[recordingUri];

  Future<void> save(SermonReviewNote note) async {
    final all = loadAll();
    all[note.recordingUri] = note;
    await _prefs.setString(
      _key,
      jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
    );
  }

  Future<void> delete(String recordingUri) async {
    final all = loadAll();
    if (all.remove(note(recordingUri)?.recordingUri ?? recordingUri) != null) {
      await _prefs.setString(
        _key,
        jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
      );
    }
  }

  SermonReviewNote? note(String uri) => loadAll()[uri];

  /// Replaces all saved sermon review notes (used by backup restore).
  Future<void> replaceAll(Map<String, SermonReviewNote> items) async {
    await _prefs.setString(
      _key,
      jsonEncode({for (final e in items.entries) e.key: e.value.toJson()}),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. 성경대학 강의 요약 + 5문항 복습 퀴즈
// ---------------------------------------------------------------------------

enum QuizKind { multipleChoice, ox }

class QuizQuestion {
  const QuizQuestion({
    required this.kind,
    required this.prompt,
    required this.choices,
    required this.answerIndex,
    required this.explanation,
  });

  final QuizKind kind;
  final String prompt;
  final List<String> choices;
  final int answerIndex;
  final String explanation;
}

class LectureQuiz {
  const LectureQuiz({required this.title, required this.summary, required this.questions});
  final String title;
  final List<String> summary;
  final List<QuizQuestion> questions;
}

/// Interactive quiz progress: answer → check → next → score.
class QuizSession {
  QuizSession(this.questions);
  final List<QuizQuestion> questions;
  int index = 0;
  int? selected;
  bool checked = false;
  int correct = 0;
  bool finished = false;
  final List<bool> results = [];

  QuizQuestion get current => questions[index];
  int get total => questions.length;

  void select(int choice) {
    if (checked || finished) return;
    if (choice < 0 || choice >= current.choices.length) return;
    selected = choice;
  }

  /// Returns true when the selected answer is correct.
  bool check() {
    if (finished || selected == null) return false;
    if (checked) return results.isNotEmpty && results.last;
    checked = true;
    final ok = selected == current.answerIndex;
    if (ok) correct++;
    results.add(ok);
    return ok;
  }

  void next() {
    if (!checked) return;
    if (index + 1 >= questions.length) {
      finished = true;
      return;
    }
    index++;
    selected = null;
    checked = false;
  }

  void restart() {
    index = 0;
    selected = null;
    checked = false;
    correct = 0;
    finished = false;
    results.clear();
  }
}

List<String> splitSentences(String text) {
  final cleaned = text.replaceAll('\r\n', '\n');
  final parts = <String>[];
  for (final line in cleaned.split('\n')) {
    for (final s in line.split(RegExp(r'(?<=[.!?。])\s+'))) {
      final t = s.replaceFirst(RegExp(r'^\s*(?:[-*•·]|\d{1,2}[\.\)])\s*'), '').trim();
      if (t.length >= 8) parts.add(t);
    }
  }
  return parts;
}

const List<String> _stopWords = [
  '그리고', '그러나', '그래서', '하지만', '우리는', '여러분', '때문에',
  '것입니다', '합니다', '있습니다', '됩니다', '하는', '것은', '것이', '그것', '이것',
];

List<String> _keywords(String sentence) {
  final words = sentence
      .replaceAll(RegExp(r'[^가-힣A-Za-z0-9\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.length >= 2 && !_stopWords.contains(w))
      .toList();
  words.sort((a, b) => b.length.compareTo(a.length));
  return words;
}

/// Deterministic local summary + review quiz from lecture notes/transcript.
/// Works without any API key.
LectureQuiz buildLectureQuiz(String source, {required String title, int questionCount = 5}) {
  final sentences = splitSentences(SermonTerminologyCorrector.correct(source));
  final summary = <String>[];
  if (sentences.isNotEmpty) {
    final step = sentences.length <= 3 ? 1.0 : sentences.length / 3;
    for (var i = 0; i < 3; i++) {
      final idx = (i * step).floor();
      if (idx < sentences.length && !summary.contains(sentences[idx])) summary.add(sentences[idx]);
    }
  }

  final questions = <QuizQuestion>[];
  final pool = <String>[];
  for (final s in sentences) {
    if (!pool.contains(s)) pool.add(s);
  }
  final allKeywords = <String>[];
  for (final s in pool) {
    for (final k in _keywords(s)) {
      if (!allKeywords.contains(k)) allKeywords.add(k);
    }
  }

  var qi = 0;
  var si = 0;
  while (questions.length < questionCount && pool.isNotEmpty && si < pool.length * 4) {
    final sentence = pool[si % pool.length];
    si++;
    final kws = _keywords(sentence);
    if (kws.isEmpty) continue;
    if (qi % 3 != 2) {
      final answer = kws.first;
      final distractors = <String>[];
      for (var k = 0; k < allKeywords.length && distractors.length < 3; k++) {
        final cand = allKeywords[(k + qi * 3 + 1) % allKeywords.length];
        if (cand != answer && !distractors.contains(cand) && !sentence.contains(cand)) {
          distractors.add(cand);
        }
      }
      if (distractors.length < 3) {
        qi++;
        continue;
      }
      final blanked = sentence.replaceFirst(answer, '(    )');
      final correctPos = (qi + 1) % 4;
      final choices = [...distractors]..insert(correctPos, answer);
      questions.add(QuizQuestion(
        kind: QuizKind.multipleChoice,
        prompt: '빈칸에 들어갈 알맞은 말은?\n$blanked',
        choices: choices,
        answerIndex: correctPos,
        explanation: '원래 문장: $sentence',
      ));
    } else {
      final makeFalse = qi % 2 == 0 || questions.length.isOdd;
      String? swapped;
      if (makeFalse) {
        for (final cand in allKeywords) {
          if (cand != kws.first && !sentence.contains(cand)) {
            swapped = cand;
            break;
          }
        }
      }
      final isFalse = swapped != null;
      final shown = isFalse ? sentence.replaceFirst(kws.first, swapped) : sentence;
      questions.add(QuizQuestion(
        kind: QuizKind.ox,
        prompt: '다음 내용이 강의와 맞으면 O, 틀리면 X를 고르세요.\n$shown',
        choices: const ['O', 'X'],
        answerIndex: isFalse ? 1 : 0,
        explanation: isFalse ? '강의 내용: $sentence' : '강의에 나온 내용입니다.',
      ));
    }
    qi++;
  }
  return LectureQuiz(title: title, summary: summary, questions: questions);
}

// ---------------------------------------------------------------------------
// 6. Zero-Key prompt + API key prefix detection
// ---------------------------------------------------------------------------

class ZeroKeyPromptBuilder {
  const ZeroKeyPromptBuilder._();

  static const String geminiUrl = 'https://gemini.google.com/app';
  static const String chatGptUrl = 'https://chatgpt.com/';
  static const String notebookLmUrl = 'https://notebooklm.google.com/';
  static const String aiStudioKeyUrl = 'https://aistudio.google.com/apikey';

  static String build({
    required String title,
    required String transcript,
    String dateText = '',
    int maxTranscriptChars = 24000,
  }) {
    var body = transcript.trim();
    var truncated = false;
    if (body.length > maxTranscriptChars) {
      body = body.substring(0, maxTranscriptChars);
      truncated = true;
    }
    final b = StringBuffer()
      ..writeln('아래 설교 받아쓰기 원고를 읽고, 한국어로 다음 형식에 맞춰 설교 복습 노트를 만들어 주세요.')
      ..writeln()
      ..writeln('1) 핵심 메시지 3줄 요약')
      ..writeln('2) 인용 성경 구절 (원고에 시간 표시가 있으면 [mm:ss] 형식으로 함께 적기)')
      ..writeln('3) 이번 주 기도 제목 3가지')
      ..writeln('4) 구역·가족 나눔 질문 2~3가지')
      ..writeln('5) 설교 목차 (원고에 실제로 있는 시간 표시만 사용하고, 없는 시간은 지어내지 않기)')
      ..writeln()
      ..writeln('원고에 없는 내용은 추가하지 말고, 교회·성경 용어는 정확하게 적어 주세요.')
      ..writeln()
      ..writeln('---')
      ..writeln('설교 제목: $title');
    if (dateText.trim().isNotEmpty) b.writeln('녹음일: ${dateText.trim()}');
    b
      ..writeln('---')
      ..writeln(body);
    if (truncated) {
      b
        ..writeln()
        ..writeln('(원고가 길어 일부만 붙였습니다.)');
    }
    return b.toString().trim();
  }

  static String buildLecturePrompt({required String title, required String notes}) {
    final b = StringBuffer()
      ..writeln('아래 성경대학 강의 필기/원고를 읽고 한국어로 정리해 주세요.')
      ..writeln()
      ..writeln('1) 강의 핵심 요약 3~5줄')
      ..writeln('2) 복습 퀴즈 5문항 (객관식 또는 OX), 각 문항의 정답과 해설 포함')
      ..writeln()
      ..writeln('---')
      ..writeln('강의 제목: $title')
      ..writeln('---')
      ..writeln(notes.trim());
    return b.toString().trim();
  }
}

class DetectedApiKey {
  const DetectedApiKey({required this.provider, required this.key, required this.defaultModel});
  final SttProviderId provider;
  final String key;
  final String defaultModel;
}

/// Extracts an API key from clipboard text and detects its provider by prefix:
/// AIza… → Gemini, gsk_… → Groq, sk-… → OpenAI. Returns null if none.
DetectedApiKey? detectApiKeyFromClipboard(String? clipboardText) {
  final text = clipboardText ?? '';
  if (text.trim().isEmpty) return null;
  final gemini = RegExp(r'AIza[0-9A-Za-z_\-]{20,}').firstMatch(text);
  final groq = RegExp(r'gsk_[0-9A-Za-z]{20,}').firstMatch(text);
  final openai = RegExp(r'sk-[0-9A-Za-z_\-]{20,}').firstMatch(text);
  DetectedApiKey make(SttProviderId p, String key) => DetectedApiKey(
        provider: p,
        key: key,
        defaultModel: SttProviderPresets.byId(p).defaultModel,
      );
  if (gemini != null) return make(SttProviderId.gemini, gemini.group(0)!);
  if (groq != null) return make(SttProviderId.groq, groq.group(0)!);
  if (openai != null) return make(SttProviderId.openai, openai.group(0)!);
  return null;
}

/// Family QR payload. Encoded/decoded only on-device.
class ApiKeyQrPayload {
  const ApiKeyQrPayload(this.provider, this.key);
  static const prefix = 'LOGOSON-KEY1';

  final SttProviderId provider;
  final String key;

  String encode() => '$prefix|${provider.wireId}|$key';

  static ApiKeyQrPayload? decode(String? raw) {
    final text = (raw ?? '').trim();
    if (!text.startsWith('$prefix|')) return null;
    final parts = text.split('|');
    if (parts.length < 3) return null;
    final key = parts.sublist(2).join('|').trim();
    if (key.isEmpty) return null;
    final wire = parts[1].trim();
    if (!SttProviderPresets.allWireIds.contains(wire)) return null;
    return ApiKeyQrPayload(SttProviderId.fromWireId(wire), key);
  }
}
