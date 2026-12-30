import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/screens/bible_college_quiz_screen.dart';
import 'package:logosbox_app/screens/sermon_review_screen.dart';
import 'package:logosbox_app/screens/transcript_search_screen.dart';
import 'package:logosbox_app/services/sermon_ai.dart';
import 'package:logosbox_app/services/stt_models.dart';
import 'package:logosbox_app/services/stt_service.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNative implements SttNativeAdapter {
  _FakeNative(this.chunks);
  final List<SttAudioChunk> chunks;
  int prepareCalls = 0;

  @override
  Future<String?> getApiKey(String providerId) async => 'test-key-value';

  @override
  Future<SttPreparedAudio> prepareChunks(String uri, {required int maxChunkBytes}) async {
    prepareCalls++;
    return SttPreparedAudio(
      sessionDir: '/cache/stt_chunks/s$prepareCalls',
      chunks: chunks,
      totalDurationMs: 3900000,
    );
  }

  @override
  Future<void> cleanupChunks(String sessionDir) async {}
}

const _sampleNote = '''
## 1) 핵심 메시지 3줄 요약
- 하나님은 우리의 기도를 들으십니다.
- 믿음은 삶으로 드러나야 합니다.
- 이웃을 사랑하는 것이 예배입니다.

## 2) 인용 성경 구절
1. 시편 23:1 [03:15]
2. 요한복음 3:16 [1:02:03]
3. 로마서 8:28 [2:10:00]

## 3) 이번 주 기도 제목
- 가정 예배의 회복
- 아픈 교우를 위해
- 다음 세대의 믿음

## 4) 구역·가족 나눔 질문
1. 이번 주 들은 말씀 중 마음에 남은 것은?
2. 이웃 사랑을 어떻게 실천할까요?

## 설교 목차
[00:00] 인사와 본문
[12:30] 믿음의 삶
[3:00:00] 지어낸 시간
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.207 version', () {
    test('release version is 5.26.208 with notes', () {
      expect(kCurrentReleaseVersion, '5.26.220');
      expect(kWhatsNewNotes['5.26.207'], isNotEmpty);
      expect(kWhatsNewNotes['5.26.206'], isNotEmpty);
    });
  });

  group('4-part sermon review note', () {
    test('parses structured AI output into four sections', () {
      final note = parseSermonReviewNote(
        _sampleNote,
        recordingUri: 'content://rec/1',
        title: '주일 설교',
        durationSeconds: 4000,
      );
      expect(note.structured, isTrue);
      expect(note.summary.length, 3);
      expect(note.verses.length, 3);
      expect(note.verses[0].seconds, 195);
      expect(note.verses[1].seconds, 3723);
      // 2:10:00 is beyond the 1h duration -> fabricated timestamp removed.
      expect(note.verses[2].seconds, isNull);
      expect(note.verses[2].text.contains('2:10:00'), isFalse);
      expect(note.prayers.length, 3);
      expect(note.questions.length, 2);
      expect(note.chapters.map((c) => c.startSeconds), [0, 750]);
    });

    test('plain text falls back gracefully', () {
      final note = parseSermonReviewNote(
        '오늘은 믿음에 대해 함께 나누었습니다. 기도합시다.',
        recordingUri: 'content://rec/2',
        title: ' plain',
      );
      expect(note.structured, isFalse);
      expect(note.fallbackText, contains('믿음'));
      expect(note.toShareText(), contains('믿음'));
      expect(note.graceQuote, contains('믿음'));
    });

    test('share text is KakaoTalk friendly and round-trips JSON', () {
      final note = parseSermonReviewNote(
        _sampleNote,
        recordingUri: 'content://rec/1',
        title: '주일 설교',
        durationSeconds: 4000,
      );
      final share = note.toShareText();
      expect(share, contains('[설교 복습 노트] 주일 설교'));
      expect(share, contains('1) 핵심 메시지 3줄 요약'));
      expect(share, contains('3) 이번 주 기도 제목'));
      expect(share, contains('4) 구역·가족 나눔 질문'));
      final back = SermonReviewNote.fromJson(jsonDecode(jsonEncode(note.toJson())) as Map<String, dynamic>);
      expect(back, isNotNull);
      expect(back!.summary, note.summary);
      expect(back.verses.length, note.verses.length);
      expect(back.chapters.length, 2);
    });

    test('review store saves and loads notes', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SermonReviewStore.open();
      final note = parseSermonReviewNote(_sampleNote, recordingUri: 'u1', title: 't');
      await store.save(note);
      expect(store.get('u1')?.summary.length, 3);
      await store.delete('u1');
      expect(store.get('u1'), isNull);
    });
  });

  group('chapters anti-hallucination', () {
    test('drops timestamps outside duration, negatives and duplicates', () {
      final parsed = parseChapterLines('[00:00] 시작\n12:30 중간\n끝 인사 - 55:00\n[1:30:00] 범위 밖');
      expect(parsed.length, 4);
      final checked = validateChapters(
        [...parsed, const SermonChapter(title: '중복', startSeconds: 750), const SermonChapter(title: '음수', startSeconds: -5)],
        durationSeconds: 3600,
      );
      expect(checked.map((c) => c.startSeconds), [0, 750, 3300]);
      expect(checked.any((c) => c.title == '중복'), isFalse);
    });

    test('local chapters never exceed duration and need known duration', () {
      final text = List.generate(12, (i) => '이것은 ${i + 1}번째 문단의 설교 내용입니다.').join('\n');
      expect(generateLocalChapters(text, durationSeconds: null), isEmpty);
      final chapters = generateLocalChapters(text, durationSeconds: 1800);
      expect(chapters.length, greaterThanOrEqualTo(2));
      expect(chapters.first.startSeconds, 0);
      for (final c in chapters) {
        expect(c.startSeconds, lessThanOrEqualTo(1800));
      }
    });

    test('timestamp helpers parse and format', () {
      expect(parseTimestampSeconds('[03:15]'), 195);
      expect(parseTimestampSeconds('1:02:03'), 3723);
      expect(parseTimestampSeconds('12:75'), isNull);
      expect(formatTimestamp(3723), '1:02:03');
      expect(formatTimestamp(195), '03:15');
    });
  });

  group('unified transcript search', () {
    test('finds keyword with snippet, highlight and preceding timestamp', () {
      final docs = [
        const TranscriptSearchDoc(
          recordingUri: 'a',
          title: '주일 설교',
          text: '[00:10] 서론입니다. [05:00] 십자가의 사랑을 기억합시다. 그리고 십자가 앞에 섭니다.',
          durationSeconds: 3600,
        ),
        const TranscriptSearchDoc(recordingUri: 'b', title: '수요예배', text: '기도에 관한 말씀'),
      ];
      final hits = searchTranscripts(docs, '십자가');
      expect(hits.length, 2);
      expect(hits.first.recordingUri, 'a');
      expect(hits.first.seconds, 300);
      expect(hits.first.snippet.substring(hits.first.matchStart, hits.first.matchEnd), '십자가');
      expect(searchTranscripts(docs, '수요'), hasLength(1));
      expect(searchTranscripts(docs, '   '), isEmpty);
    });
  });

  group('Bible college quiz', () {
    const notes = '''
하나님은 사랑이십니다. 우리는 믿음으로 살아갑니다.
아브라함은 하나님의 부르심에 순종했습니다. 순종은 믿음의 열매입니다.
다윗은 시편에서 여호와를 찬양했습니다. 찬양은 삶의 고백입니다.
예수님은 제자들에게 서로 사랑하라고 말씀하셨습니다. 사랑은 섬김으로 나타납니다.
바울은 로마서에서 복음을 전했습니다. 복음은 모든 믿는 자에게 구원을 줍니다.
기도는 하나님과 나누는 대화입니다. 성령님께서 우리의 기도를 도우십니다.
''';

    test('builds summary and five questions', () {
      final quiz = buildLectureQuiz(notes, title: '창세기 강의');
      expect(quiz.summary, isNotEmpty);
      expect(quiz.questions.length, 5);
      for (final q in quiz.questions) {
        expect(q.answerIndex, inInclusiveRange(0, q.choices.length - 1));
        expect(q.explanation, isNotEmpty);
      }
    });

    test('quiz session tracks answers, checks and score', () {
      final quiz = buildLectureQuiz(notes, title: '창세기 강의');
      final session = QuizSession(quiz.questions);
      session.next(); // ignored before check
      expect(session.index, 0);
      var expected = 0;
      for (var i = 0; i < session.total; i++) {
        final q = session.current;
        final pick = i.isEven ? q.answerIndex : (q.answerIndex + 1) % q.choices.length;
        session.select(pick);
        final ok = session.check();
        if (pick == q.answerIndex) expected++;
        expect(ok, pick == q.answerIndex);
        session.next();
      }
      expect(session.finished, isTrue);
      expect(session.correct, expected);
      session.restart();
      expect(session.finished, isFalse);
      expect(session.correct, 0);
    });

    testWidgets('quiz screen answers, shows explanation and score', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(
        home: BibleCollegeQuizScreen(title: '창세기 강의', sourceText: notes),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('bible-quiz-summary')), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.byKey(const ValueKey('bible-quiz-choice-0')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('bible-quiz-check')));
        await tester.pump();
        expect(find.byKey(const ValueKey('bible-quiz-feedback')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('bible-quiz-next')));
        await tester.pump();
      }
      expect(find.byKey(const ValueKey('bible-quiz-score')), findsOneWidget);
      expect(find.textContaining('5문제 중'), findsOneWidget);
    });
  });

  group('chunked STT resume', () {
    const chunks = [
      SttAudioChunk(path: '/tmp/c0.mp3', mime: 'audio/mpeg', bytes: 10, startMs: 0, endMs: 1000),
      SttAudioChunk(path: '/tmp/c1.mp3', mime: 'audio/mpeg', bytes: 10, startMs: 1000, endMs: 2000),
      SttAudioChunk(path: '/tmp/c2.mp3', mime: 'audio/mpeg', bytes: 10, startMs: 2000, endMs: 3000),
    ];

    test('progress matches only same split and engine', () {
      final p = SttChunkProgress.start(
        recordingUri: 'r',
        providerId: 'openai',
        model: 'whisper-1',
        chunks: chunks,
      ).withChunk(0, 'a');
      expect(p.nextChunkIndex, 1);
      expect(p.matches(providerId: 'openai', model: 'whisper-1', chunks: chunks), isTrue);
      expect(p.matches(providerId: 'groq', model: 'whisper-1', chunks: chunks), isFalse);
      expect(p.matches(providerId: 'openai', model: 'whisper-1', chunks: chunks.sublist(0, 2)), isFalse);
      final back = SttChunkProgress.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
      expect(back!.completed[0], 'a');
    });

    test('interrupted transcription resumes after last completed chunk', () async {
      SharedPreferences.setMockInitialValues({});
      final progressStore = await SttChunkProgressStore.open();
      var calls = 0;
      final native = _FakeNative(chunks);
      final failing = SttService(
        native: native,
        chunkMaxRetries: 0,
        readChunkBytes: (_) async => Uint8List.fromList([1, 2, 3]),
        client: MockClient((req) async {
          calls++;
          if (calls == 2) return http.Response('{"error":"boom"}', 500);
          return http.Response(jsonEncode({'text': '구간 $calls'}), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      );
      await expectLater(
        () => failing.transcribeRecording(
          recordingUri: 'content://rec/long',
          recordingTitle: '주일 설교.mp3',
          recordedAtSeconds: 0,
          settings: const SttSettings(providerId: SttProviderId.openai, model: 'whisper-1'),
          chunkProgressStore: progressStore,
        ),
        throwsA(isA<SttException>()),
      );
      final saved = progressStore.load('content://rec/long');
      expect(saved, isNotNull);
      expect(saved!.completedCount, 1);
      expect(saved.nextChunkIndex, 1);

      var resumeCalls = 0;
      final resumed = SttService(
        native: native,
        readChunkBytes: (_) async => Uint8List.fromList([1, 2, 3]),
        client: MockClient((req) async {
          resumeCalls++;
          return http.Response(jsonEncode({'text': '이어 $resumeCalls'}), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      );
      final t = await resumed.transcribeRecording(
        recordingUri: 'content://rec/long',
        recordingTitle: '주일 설교.mp3',
        recordedAtSeconds: 0,
        settings: const SttSettings(providerId: SttProviderId.openai, model: 'whisper-1'),
        chunkProgressStore: progressStore,
      );
      expect(resumeCalls, 2);
      expect(t.text, '구간 1\n\n이어 1\n\n이어 2');
      expect(t.durationMs, 3900000);
      expect(progressStore.load('content://rec/long'), isNull);
    });
  });

  group('terminology correction', () {
    test('corrects church and Bible terms', () {
      const raw = '연세 중앙 교회 윤석전목사 설교입니다. 성 령 님과 십자 가, 예물 찬양, 삼일 예배, 금요 철야.';
      final out = SermonTerminologyCorrector.correct(raw);
      expect(out, contains('연세중앙교회'));
      expect(out, contains('윤석전 목사'));
      expect(out, contains('성령님'));
      expect(out, contains('십자가'));
      expect(out, contains('예물찬양'));
      expect(out, contains('삼일예배'));
      expect(out, contains('금요철야'));
      expect(SermonTerminologyCorrector.correct('고린도 전서 13장과 요한 복음'), '고린도전서 13장과 요한복음');
      expect(SermonTerminologyCorrector.bibleBooks.length, 66);
    });
  });

  group('API key detection & Zero-Key prompt', () {
    test('detects provider by prefix', () {
      final g = detectApiKeyFromClipboard('AIzaSyD-1234567890abcdefghijklmnop');
      expect(g?.provider, SttProviderId.gemini);
      expect(g?.defaultModel, SttProviderPresets.byId(SttProviderId.gemini).defaultModel);
      final q = detectApiKeyFromClipboard('key: gsk_abcdefghijklmnopqrstuvwxyz0123');
      expect(q?.provider, SttProviderId.groq);
      final o = detectApiKeyFromClipboard('sk-proj-abcdefghijklmnopqrstuvwxyz');
      expect(o?.provider, SttProviderId.openai);
      expect(detectApiKeyFromClipboard('hello world'), isNull);
      expect(detectApiKeyFromClipboard(null), isNull);
    });

    test('family transfer payload round-trips', () {
      const payload = ApiKeyQrPayload(SttProviderId.groq, 'gsk_abcdefghijklmnopqrstuvwxyz0123');
      final decoded = ApiKeyQrPayload.decode(payload.encode());
      expect(decoded?.provider, SttProviderId.groq);
      expect(decoded?.key, 'gsk_abcdefghijklmnopqrstuvwxyz0123');
      expect(ApiKeyQrPayload.decode('random'), isNull);
    });

    test('Zero-Key prompt includes transcript, title and four sections', () {
      final prompt = ZeroKeyPromptBuilder.build(
        title: '주일 설교',
        transcript: '오늘 본문은 시편입니다.',
        dateText: '2026-12-27',
      );
      expect(prompt, contains('설교 제목: 주일 설교'));
      expect(prompt, contains('오늘 본문은 시편입니다.'));
      expect(prompt, contains('핵심 메시지 3줄 요약'));
      expect(prompt, contains('기도 제목'));
      expect(prompt, contains('나눔 질문'));
      expect(prompt, contains('녹음일: 2026-12-27'));
      expect(ZeroKeyPromptBuilder.aiStudioKeyUrl, 'https://aistudio.google.com/apikey');
    });
  });

  group('widgets', () {
    testWidgets('review screen shows saved 4-part note and chapters', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await SermonReviewStore.open();
      await store.save(parseSermonReviewNote(
        _sampleNote,
        recordingUri: 'content://rec/1',
        title: '주일 설교',
        durationSeconds: 4000,
      ));
      tester.view.physicalSize = const Size(1080, 3000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(
        home: SermonReviewScreen(
          recordingUri: 'content://rec/1',
          recordingTitle: '주일 설교',
          transcriptText: '설교 원고',
          durationSeconds: 4000,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('review-section-summary')), findsOneWidget);
      expect(find.byKey(const ValueKey('review-section-verses')), findsOneWidget);
      expect(find.byKey(const ValueKey('review-verse-time-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('review-section-chapters')), findsOneWidget);
      expect(find.byKey(const ValueKey('grace-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('zero-key-copy-prompt-btn')), findsOneWidget);
      // 5.26.215 (P1-8): Gemini/ChatGPT/NotebookLM grouped under AI 앱 열기 menu.
      expect(find.byKey(const ValueKey('zero-key-open-ai-menu')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('zero-key-open-ai-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('zero-key-open-gemini')), findsOneWidget);
      expect(find.byKey(const ValueKey('review-share-text-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('review-share-card-btn')), findsOneWidget);
    });

    testWidgets('search screen shows highlighted hits', (tester) async {
      SharedPreferences.setMockInitialValues({
        'logosbox.stt_transcript_cache_v1': jsonEncode({
          'content://rec/9': {
            'recordingUri': 'content://rec/9',
            'recordingTitle': '금요철야 설교',
            'text': '[01:00] 기도의 능력을 믿으십시오.',
            'providerId': 'openai',
            'createdAtMs': 1,
          },
        }),
      });
      await tester.pumpWidget(const MaterialApp(home: TranscriptSearchScreen()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('transcript-search-field')), '기도');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('transcript-search-hit-0')), findsOneWidget);
      expect(find.text('금요철야 설교'), findsOneWidget);
    });
  });
}
