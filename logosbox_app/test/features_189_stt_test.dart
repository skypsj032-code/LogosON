import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/screens/more_screen.dart';
import 'package:logosbox_app/screens/stt_settings_screen.dart';
import 'package:logosbox_app/screens/stt_transcript_screen.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/backup_service.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/stt_models.dart';
import 'package:logosbox_app/services/stt_service.dart';
import 'package:logosbox_app/services/stt_transcript_store.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSttNativeAdapter implements SttNativeAdapter {
  _FakeSttNativeAdapter({
    this.chunks = const [
      SttAudioChunk(path: '/tmp/chunk_0.m4a', mime: 'audio/mp4', bytes: 1024),
    ],
  });

  String? apiKey = 'sk-test-secret-9876';
  List<SttAudioChunk> chunks;
  final List<String> cleanedDirs = [];

  @override
  Future<String?> getApiKey(String providerId) async => apiKey;

  @override
  Future<SttPreparedAudio> prepareChunks(
    String uri, {
    required int maxChunkBytes,
  }) async {
    return SttPreparedAudio(
      sessionDir: '/cache/stt_chunks/session-1',
      chunks: chunks,
      totalDurationMs: 120000,
    );
  }

  @override
  Future<void> cleanupChunks(String sessionDir) async {
    cleanedDirs.add(sessionDir);
  }
}


AppState _buildTestState(LocalStore store) {
  return AppState(
    api: ChurchApi(),
    guideApi: ChurchGuideApi(),
    store: store,
    playback: PlaybackController(store: store),
    nativeBridge: NativeBridge(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.189 STT presets & endpoint normalization', () {
    test('catalog contains all 7 Korean presets plus custom OpenAI endpoint', () {
      expect(SttProviderPresets.all.length, 9);
      final ids = SttProviderPresets.all.map((p) => p.id).toSet();
      expect(
        ids,
        containsAll([
          SttProviderId.openai,
          SttProviderId.gemini,
          SttProviderId.groq,
          SttProviderId.deepgram,
          SttProviderId.assemblyai,
          SttProviderId.elevenlabs,
          SttProviderId.clova,
          SttProviderId.customOpenai,
        ]),
      );
    });

    test('normalizeOpenAiEndpoint normalizes base URL, /v1, and full path', () {
      expect(
        SttProviderPresets.normalizeOpenAiEndpoint('https://stt.example.com').toString(),
        'https://stt.example.com/v1/audio/transcriptions',
      );
      expect(
        SttProviderPresets.normalizeOpenAiEndpoint('https://stt.example.com/').toString(),
        'https://stt.example.com/v1/audio/transcriptions',
      );
      expect(
        SttProviderPresets.normalizeOpenAiEndpoint('https://stt.example.com/v1').toString(),
        'https://stt.example.com/v1/audio/transcriptions',
      );
      expect(
        SttProviderPresets.normalizeOpenAiEndpoint('https://stt.example.com/openai/v1/').toString(),
        'https://stt.example.com/openai/v1/audio/transcriptions',
      );
      expect(
        SttProviderPresets.normalizeOpenAiEndpoint(
          'https://stt.example.com/v1/audio/transcriptions',
        ).toString(),
        'https://stt.example.com/v1/audio/transcriptions',
      );
      expect(
        () => SttProviderPresets.normalizeOpenAiEndpoint(''),
        throwsFormatException,
      );
      expect(
        () => SttProviderPresets.normalizeOpenAiEndpoint('ftp://bad.example.com'),
        throwsFormatException,
      );
    });

    test('normalizeClovaEndpoint appends /recognizer/upload when missing', () {
      expect(
        SttProviderPresets.normalizeClovaEndpoint(
          'https://clovaspeech-gw.ncloud.com/external/v1/1234/abcd',
        ).toString(),
        'https://clovaspeech-gw.ncloud.com/external/v1/1234/abcd/recognizer/upload',
      );
      expect(
        SttProviderPresets.normalizeClovaEndpoint(
          'https://clovaspeech-gw.ncloud.com/external/v1/1234/abcd/recognizer/upload',
        ).toString(),
        'https://clovaspeech-gw.ncloud.com/external/v1/1234/abcd/recognizer/upload',
      );
    });
  });

  group('5.26.189 STT HTTP request building & response parsing for all 8 providers', () {
    final sampleAudio = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);

    test('1. OpenAI multipart request & response', () async {
      late http.Request captured;
      final service = SttService(
        client: MockClient((req) async {
          captured = req;
          return http.Response(
            jsonEncode({'text': '주일 예배 설교 말씀입니다.'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final text = await service.transcribeChunkBytes(
        bytes: sampleAudio,
        fileName: 'sermon.m4a',
        mimeType: 'audio/mp4',
        settings: const SttSettings(
          providerId: SttProviderId.openai,
          model: 'gpt-4o-transcribe',
          language: 'ko',
        ),
        apiKey: 'sk-openai-1234',
      );
      expect(text, '주일 예배 설교 말씀입니다.');
      expect(captured.url.toString(), 'https://api.openai.com/v1/audio/transcriptions');
      expect(captured.headers['Authorization'], 'Bearer sk-openai-1234');
      expect(captured.body, contains('gpt-4o-transcribe'));
      expect(captured.body, contains('name="language"'));
    });

    test('2. Google Gemini inline audio request (key in header, not URL) & response', () async {
      late http.Request captured;
      final service = SttService(
        client: MockClient((req) async {
          captured = req;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': '은혜로운 찬양과 말씀'},
                    ],
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final text = await service.transcribeChunkBytes(
        bytes: sampleAudio,
        fileName: 'sermon.m4a',
        mimeType: 'audio/mp4',
        settings: const SttSettings(
          providerId: SttProviderId.gemini,
          model: 'gemini-2.5-flash',
          language: 'ko',
        ),
        apiKey: 'AIza-secret-key',
      );
      expect(text, '은혜로운 찬양과 말씀');
      expect(
        captured.url.toString(),
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent',
      );
      expect(captured.url.toString(), isNot(contains('AIza-secret-key')));
      expect(captured.headers['x-goog-api-key'], 'AIza-secret-key');
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      final parts = (body['contents'] as List).first['parts'] as List;
      expect(parts[1]['inline_data']['data'], base64Encode(sampleAudio));
    });

    test('3. Groq Whisper multipart request & response', () async {
      late http.Request captured;
      final service = SttService(
        client: MockClient((req) async {
          captured = req;
          return http.Response(
            jsonEncode({'text': '그록 위스퍼 변환 텍스트'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final text = await service.transcribeChunkBytes(
        bytes: sampleAudio,
        fileName: 'sermon.mp3',
        mimeType: 'audio/mpeg',
        settings: const SttSettings(
          providerId: SttProviderId.groq,
          model: 'whisper-large-v3-turbo',
          language: 'ko',
        ),
        apiKey: 'gsk_groq_5678',
      );
      expect(text, '그록 위스퍼 변환 텍스트');
      expect(captured.url.toString(), 'https://api.groq.com/openai/v1/audio/transcriptions');
      expect(captured.headers['Authorization'], 'Bearer gsk_groq_5678');
    });

    test('4. Deepgram binary audio request & response', () async {
      late http.Request captured;
      final service = SttService(
        client: MockClient((req) async {
          captured = req;
          return http.Response(
            jsonEncode({
              'results': {
                'channels': [
                  {
                    'alternatives': [
                      {'transcript': '딥그램 노바 한국어 인식 결과'},
                    ],
                  },
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final text = await service.transcribeChunkBytes(
        bytes: sampleAudio,
        fileName: 'sermon.m4a',
        mimeType: 'audio/mp4',
        settings: const SttSettings(
          providerId: SttProviderId.deepgram,
          model: 'nova-3',
          language: 'ko',
        ),
        apiKey: 'dg-token-123',
      );
      expect(text, '딥그램 노바 한국어 인식 결과');
      expect(captured.url.host, 'api.deepgram.com');
      expect(captured.url.queryParameters['model'], 'nova-3');
      expect(captured.url.queryParameters['language'], 'ko');
      expect(captured.headers['Authorization'], 'Token dg-token-123');
      expect(captured.bodyBytes, sampleAudio);
    });

    test('5. AssemblyAI upload -> create -> poll flow', () async {
      var pollCount = 0;
      final urls = <String>[];
      final service = SttService(
        assemblyPollInterval: const Duration(milliseconds: 1),
        client: MockClient((req) async {
          urls.add('${req.method} ${req.url.path}');
          if (req.url.path == '/v2/upload') {
            expect(req.headers['Authorization'], 'aai-key-999');
            return http.Response(jsonEncode({'upload_url': 'https://cdn.aai/audio.m4a'}), 200);
          }
          if (req.method == 'POST' && req.url.path == '/v2/transcript') {
            final payload = jsonDecode(req.body) as Map<String, dynamic>;
            expect(payload['language_code'], 'ko');
            expect(payload['speech_model'], 'universal-2');
            return http.Response(jsonEncode({'id': 'tx-42'}), 200);
          }
          if (req.method == 'GET' && req.url.path == '/v2/transcript/tx-42') {
            pollCount++;
            if (pollCount < 2) {
              return http.Response(jsonEncode({'status': 'processing'}), 200);
            }
            return http.Response(
              jsonEncode({'status': 'completed', 'text': '어셈블리AI 비동기 결과'}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('not found', 404);
        }),
      );
      final text = await service.transcribeChunkBytes(
        bytes: sampleAudio,
        fileName: 'sermon.m4a',
        mimeType: 'audio/mp4',
        settings: const SttSettings(
          providerId: SttProviderId.assemblyai,
          model: 'universal-2',
          language: 'ko',
        ),
        apiKey: 'aai-key-999',
      );
      expect(text, '어셈블리AI 비동기 결과');
      expect(pollCount, 2);
      expect(urls, [
        'POST /v2/upload',
        'POST /v2/transcript',
        'GET /v2/transcript/tx-42',
        'GET /v2/transcript/tx-42',
      ]);
    });

    test('6. ElevenLabs Scribe multipart request & response', () async {
      late http.Request captured;
      final service = SttService(
        client: MockClient((req) async {
          captured = req;
          return http.Response(
            jsonEncode({'text': '일레븐랩스 스크라이브 한국어'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final text = await service.transcribeChunkBytes(
        bytes: sampleAudio,
        fileName: 'sermon.m4a',
        mimeType: 'audio/mp4',
        settings: const SttSettings(
          providerId: SttProviderId.elevenlabs,
          model: 'scribe_v1',
          language: 'ko',
        ),
        apiKey: 'sk_eleven_111',
      );
      expect(text, '일레븐랩스 스크라이브 한국어');
      expect(captured.url.toString(), 'https://api.elevenlabs.io/v1/speech-to-text');
      expect(captured.headers['xi-api-key'], 'sk_eleven_111');
      expect(captured.body, contains('scribe_v1'));
    });

    test('7. Naver Clova Speech multipart request & response', () async {
      late http.Request captured;
      final service = SttService(
        client: MockClient((req) async {
          captured = req;
          return http.Response(
            jsonEncode({
              'text': '네이버 클로바 스피치 한국어 결과',
              'segments': [
                {'text': '네이버 클로바 스피치'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final text = await service.transcribeChunkBytes(
        bytes: sampleAudio,
        fileName: 'sermon.m4a',
        mimeType: 'audio/mp4',
        settings: const SttSettings(
          providerId: SttProviderId.clova,
          language: 'ko',
          clovaInvokeUrl: 'https://clovaspeech-gw.ncloud.com/external/v1/999/domain',
        ),
        apiKey: 'clova-secret-777',
      );
      expect(text, '네이버 클로바 스피치 한국어 결과');
      expect(
        captured.url.toString(),
        'https://clovaspeech-gw.ncloud.com/external/v1/999/domain/recognizer/upload',
      );
      expect(captured.headers['X-CLOVASPEECH-API-KEY'], 'clova-secret-777');
      expect(captured.body, contains('ko-KR'));
      expect(captured.body, contains('name="media"'));
    });

    test('8. Custom OpenAI-compatible endpoint normalizes URL & sends Bearer token', () async {
      late http.Request captured;
      final service = SttService(
        client: MockClient((req) async {
          captured = req;
          return http.Response(
            jsonEncode({'text': '커스텀 서버 변환 완료'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final text = await service.transcribeChunkBytes(
        bytes: sampleAudio,
        fileName: 'sermon.m4a',
        mimeType: 'audio/mp4',
        settings: const SttSettings(
          providerId: SttProviderId.customOpenai,
          model: 'faster-whisper-large-v3',
          language: 'ko',
          customBaseUrl: 'https://my-whisper.internal:8080/v1',
        ),
        apiKey: 'custom-bearer-token',
      );
      expect(text, '커스텀 서버 변환 완료');
      expect(
        captured.url.toString(),
        'https://my-whisper.internal:8080/v1/audio/transcriptions',
      );
      expect(captured.headers['Authorization'], 'Bearer custom-bearer-token');
      expect(captured.body, contains('faster-whisper-large-v3'));
    });

    test('API key is never leaked in thrown SttException messages', () async {
      const secret = 'sk-super-secret-do-not-leak-9999';
      final service = SttService(
        client: MockClient((req) async {
          return http.Response(
            jsonEncode({'error': {'message': 'Bad request for key $secret'}}),
            400,
          );
        }),
      );
      await expectLater(
        () => service.transcribeChunkBytes(
          bytes: sampleAudio,
          fileName: 'a.m4a',
          mimeType: 'audio/mp4',
          settings: const SttSettings(providerId: SttProviderId.openai),
          apiKey: secret,
        ),
        throwsA(
          isA<SttException>().having(
            (e) => e.message,
            'message',
            allOf(isNot(contains(secret)), contains('[REDACTED]')),
          ),
        ),
      );
    });
  });

  group('5.26.189 formatting, chunk stitching, local cache & backup exclusion', () {
    test('toPlainText, toMarkdown, safeExportFileName, and stitchChunkTexts', () {
      final t = SttTranscript(
        recordingUri: 'content://media/external/audio/101',
        recordingTitle: '주일 2부 예배 설교.m4a',
        recordedAtSeconds: 1766541600,
        providerId: SttProviderId.openai,
        providerLabel: 'OpenAI',
        model: 'gpt-4o-transcribe',
        language: 'ko',
        text: '첫 번째 문단입니다.\n\n두 번째 문단입니다.',
        createdAtMs: 1766542000000,
        chunkCount: 2,
      );

      final txt = t.toPlainText();
      expect(txt, contains('주일 2부 예배 설교.m4a'));
      expect(txt, contains('변환 AI: OpenAI (gpt-4o-transcribe)'));
      expect(txt, contains('첫 번째 문단입니다.'));

      final md = t.toMarkdown();
      expect(md, startsWith('# 주일 2부 예배 설교.m4a'));
      expect(md, contains('- 변환 AI: OpenAI (gpt-4o-transcribe)'));
      expect(md, contains('---'));

      expect(t.safeExportFileName('md'), '주일 2부 예배 설교.md');
      expect(t.safeExportFileName('.txt'), '주일 2부 예배 설교.txt');

      expect(
        SttService.stitchChunkTexts(['  첫 구간  ', '', '   ', '둘째 구간']),
        '첫 구간\n\n둘째 구간',
      );
    });

    test('multi-chunk transcribeRecording caches result and always cleans temp dir', () async {
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      final store = await SttTranscriptStore.open();
      final native = _FakeSttNativeAdapter(
        chunks: const [
          SttAudioChunk(path: '/tmp/c0.m4a', mime: 'audio/mp4', bytes: 100),
          SttAudioChunk(path: '/tmp/c1.m4a', mime: 'audio/mp4', bytes: 120),
        ],
      );
      var callIdx = 0;
      final service = SttService(
        native: native,
        readChunkBytes: (_) async => Uint8List.fromList([1, 2, 3]),
        client: MockClient((req) async {
          callIdx++;
          return http.Response(
            jsonEncode({'text': '구간 $callIdx 내용'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );

      final stages = <SttStage>[];
      final transcript = await service.transcribeRecording(
        recordingUri: 'content://media/external/audio/55',
        recordingTitle: '수요예배.m4a',
        recordedAtSeconds: 1766541600,
        settings: const SttSettings(providerId: SttProviderId.openai),
        cacheStore: store,
        onProgress: (p) => stages.add(p.stage),
      );

      expect(transcript.text, '구간 1 내용\n\n구간 2 내용');
      expect(transcript.chunkCount, 2);
      expect(native.cleanedDirs, ['/cache/stt_chunks/session-1']);
      expect(stages, containsAll([SttStage.preparing, SttStage.transcribing, SttStage.done]));

      final reloaded = store.getTranscript('content://media/external/audio/55');
      expect(reloaded, isNotNull);
      expect(reloaded!.text, transcript.text);
    });

    test('cancellation stops transcription and cleans up temp chunks', () async {
      final native = _FakeSttNativeAdapter(
        chunks: const [
          SttAudioChunk(path: '/tmp/c0.m4a', mime: 'audio/mp4', bytes: 100),
          SttAudioChunk(path: '/tmp/c1.m4a', mime: 'audio/mp4', bytes: 100),
        ],
      );
      final token = SttCancelToken();
      final service = SttService(
        native: native,
        readChunkBytes: (_) async => Uint8List.fromList([1, 2]),
        client: MockClient((req) async {
          token.cancel();
          return http.Response(jsonEncode({'text': '첫 구간'}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      );

      await expectLater(
        () => service.transcribeRecording(
          recordingUri: 'content://media/external/audio/99',
          recordingTitle: '취소 테스트.m4a',
          recordedAtSeconds: 0,
          settings: const SttSettings(providerId: SttProviderId.openai),
          cancelToken: token,
        ),
        throwsA(isA<SttCancelledException>()),
      );
      expect(native.cleanedDirs, ['/cache/stt_chunks/session-1']);
    });

    test('JSON backup NEVER includes any STT API key', () async {
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      final store = await LocalStore.open();
      final sttStore = await SttTranscriptStore.open();
      await sttStore.saveSettings(const SttSettings(
        providerId: SttProviderId.openai,
        model: 'gpt-4o-transcribe',
      ));

      final state = _buildTestState(store);
      final backupJson = await buildBackupJson(state);

      expect(backupJson, isNot(contains('stt_secrets')));
      expect(backupJson, isNot(contains('apiKey')));
      expect(backupJson, isNot(contains('sk-')));
    });
  });

  group('5.26.189 STT Settings & Transcript Viewer widget tests', () {
    const channel = MethodChannel('com.church.logosbox/native_engine');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    testWidgets(
      'MoreScreen shows AI 음성 받아쓰기 (STT) entry',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      final store = await LocalStore.open();
      final state = _buildTestState(store);

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: const Scaffold(body: MoreScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 5.26.215 (P0-5): MoreScreen groups STT under 설교 받아쓰기 · 요약 hub.
      expect(find.byKey(const ValueKey('more-sermon-stt-hub')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('more-sermon-stt-hub')));
      await tester.pumpAndSettle();
      expect(find.text('음성 받아쓰기 · 설교 요약'), findsOneWidget);
    });

    testWidgets(
      'SttSettingsScreen saves API key securely and shows masked status',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      final store = await LocalStore.open();
      final sttStore = await SttTranscriptStore.open();
      final savedKeys = <String, String>{};

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'sttStatus':
            final ids = (call.arguments['providerIds'] as List).cast<String>();
            return {
              for (final id in ids)
                id: {
                  'hasKey': savedKeys.containsKey(id),
                  'masked': savedKeys.containsKey(id) ? 'sk-••••1234' : '',
                },
            };
          case 'sttSaveKey':
            savedKeys[call.arguments['providerId'] as String] =
                call.arguments['apiKey'] as String;
            return true;
          case 'sttDeleteKey':
            savedKeys.remove(call.arguments['providerId'] as String);
            return true;
        }
        return null;
      });

      final state = _buildTestState(store);
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: SttSettingsScreen(store: sttStore),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('등록된 API 키가 없어요'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('stt-key-save')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.byKey(const ValueKey('stt-key-input')),
        'sk-live-secret-1234',
      );
      await tester.tap(find.byKey(const ValueKey('stt-key-save')));
      await tester.pumpAndSettle();

      expect(savedKeys['openai'], 'sk-live-secret-1234');
      expect(find.text('보안 저장됨: sk-••••1234'), findsOneWidget);
      // Plain text key must be cleared from the input after saving.
      final field = tester.widget<TextField>(find.byKey(const ValueKey('stt-key-input')));
      expect(field.controller?.text, isEmpty);
    });

    testWidgets(
      'SttTranscriptScreen displays cached transcript and triggers share & export',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      final store = await LocalStore.open();
      final sttStore = await SttTranscriptStore.open();
      await sttStore.saveTranscript(
        const SttTranscript(
          recordingUri: 'content://media/external/audio/777',
          recordingTitle: '금요철야 예배.m4a',
          recordedAtSeconds: 1766541600,
          providerId: SttProviderId.openai,
          providerLabel: 'OpenAI',
          model: 'gpt-4o-mini-transcribe',
          language: 'ko',
          text: '오늘도 주님의 은혜가 넘칩니다.',
          createdAtMs: 1766542000000,
        ),
      );

      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'sttStatus') {
          return {
            'openai': {'hasKey': true, 'masked': 'sk-••••1234'},
          };
        }
        if (call.method == 'shareText') return true;
        if (call.method == 'saveTextFile') return 'saved';
        if (call.method == 'shareTextFile') return true;
        return null;
      });

      final state = _buildTestState(store);
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: SttTranscriptScreen(
              recordingUri: 'content://media/external/audio/777',
              recordingTitle: '금요철야 예배.m4a',
              recordedAtSeconds: 1766541600,
              store: sttStore,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('오늘도 주님의 은혜가 넘칩니다.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('stt-share-note-btn')));
      await tester.pumpAndSettle();
      expect(calls.any((c) => c.method == 'shareText'), isTrue);

      await tester.tap(find.byKey(const ValueKey('stt-more-export-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stt-export-md-btn')));
      await tester.pumpAndSettle();
      final mdCall = calls.firstWhere((c) => c.method == 'saveTextFile');
      expect(mdCall.arguments['mimeType'], 'text/markdown');
      expect(mdCall.arguments['name'], '금요철야 예배.md');

      await tester.tap(find.byKey(const ValueKey('stt-more-export-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stt-share-file-btn')));
      await tester.pumpAndSettle();
      expect(calls.any((c) => c.method == 'shareTextFile'), isTrue);
    });
  });
}
