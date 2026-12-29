import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/services/auto_download_service.dart';
import 'package:logosbox_app/services/backup_codec.dart';
import 'package:logosbox_app/services/catalog_cache_service.dart';
import 'package:logosbox_app/services/drive_backup_sync_214.dart';
import 'package:logosbox_app/services/stt_models.dart';
import 'package:logosbox_app/services/stt_service.dart';
import 'package:logosbox_app/services/universal_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AutoDownloadService seq matching', () {
    test('trackedTokenFor prefers seq when available and falls back to title', () {
      const withSeq = VideoItem(
        title: '주일예배 설교',
        date: '2026-12-27',
        url: 'https://example.com/1',
        thumbnail: '',
        seq: 'AB123',
      );
      const noSeq = VideoItem(
        title: '금요철야 말씀',
        date: '2026-12-25',
        url: 'https://example.com/2',
        thumbnail: '',
        seq: '',
      );
      expect(AutoDownloadService.trackedTokenFor(withSeq), 'seq:ab123');
      expect(AutoDownloadService.trackedTokenFor(noSeq), '금요철야 말씀');
    });

    test('matchesTracked avoids false positive collision when seq differs', () {
      expect(
        AutoDownloadService.matchesTracked(
          'seq:1001',
          '주일예배_설교_2026.mp4',
          savedSeq: '1002',
        ),
        isFalse,
      );
      expect(
        AutoDownloadService.matchesTracked(
          'seq:1001',
          '주일예배_설교_2026.mp4',
          savedSeq: '1001',
        ),
        isTrue,
      );
      expect(
        AutoDownloadService.matchesTracked(
          '주일예배',
          '주일예배_설교_2026.mp4',
        ),
        isTrue,
      );
    });

    test('pickPruneTargets matches by savedUriToSeq accurately', () {
      final targets = AutoDownloadService.pickPruneTargets(
        trackedOrder: const ['seq:1', 'seq:2'],
        savedNameToUri: const {
          '같은 제목.mp4': 'content://media/1',
          '같은 제목 (2).mp4': 'content://media/2',
        },
        savedUriToSeq: const {
          'content://media/1': '1',
          'content://media/2': '2',
        },
        completedNames: const {},
        maxKeep: 2,
        incomingCount: 1,
      );
      expect(targets, ['content://media/1']);
    });
  });

  group('DriveBackupSync214 scoped scrub', () {
    test('preserves email and keyword text in user notes/transcripts while stripping real secrets', () {
      final raw = encodeBackup(
        settings: {
          'easyMode': true,
          'apiKey': 'should-be-removed',
          'contactEmail': 'removed@example.com',
          'note': 'private@example.com',
        },
        nativeSettings: const {},
        playlists: const [],
        schedules: const [],
        bookmarks: const [],
        timestampNotes: const [],
        transcripts: {
          'rec://1': SttTranscript(
            recordingUri: 'rec://1',
            recordingTitle: '주일 설교',
            recordedAtSeconds: 1000,
            providerId: SttProviderId.groq,
            providerLabel: 'Groq',
            model: 'whisper-large-v3',
            language: 'ko',
            text: '문의는 pastor@church.org 로 주세요. 키 예시 gsk_1234567890abcdef',
            createdAtMs: 12345,
          ),
        },
      );

      final scrubbed = jsonDecode(sanitizeBackupForDrive(raw)) as Map<String, dynamic>;
      final settings = scrubbed['settings'] as Map<String, dynamic>;
      expect(settings.containsKey('apiKey'), isFalse);
      expect(settings.containsKey('contactEmail'), isFalse);
      expect(settings['note'], '');

      final transcripts = scrubbed['transcripts'] as Map<String, dynamic>;
      final text = (transcripts['rec://1'] as Map<String, dynamic>)['text'] as String;
      expect(text, contains('pastor@church.org'));
      expect(text, isNot(contains('gsk_1234567890abcdef')));
    });
  });

  group('UniversalPreferences backup keys', () {
    test('load and setters update ValueNotifiers cleanly', () async {
      await UniversalPreferences.setDataSaver(true);
      await UniversalPreferences.setHighContrast(true);
      await UniversalPreferences.setReduceMotion(true);
      await UniversalPreferences.setLanguageCode('en');

      UniversalPreferences.dataSaver.value = false;
      UniversalPreferences.highContrast.value = false;
      UniversalPreferences.reduceMotion.value = false;
      UniversalPreferences.languageCode.value = 'ko';

      await UniversalPreferences.load();
      expect(UniversalPreferences.dataSaver.value, isTrue);
      expect(UniversalPreferences.highContrast.value, isTrue);
      expect(UniversalPreferences.reduceMotion.value, isTrue);
      expect(UniversalPreferences.languageCode.value, 'en');
    });
  });

  group('SttService transient error classification', () {
    test('retries transient errors but not auth/cancel errors', () {
      expect(SttService.isTransientError(TimeoutException('timeout')), isTrue);
      expect(SttService.isTransientError(const SocketException('offline')), isTrue);
      expect(SttService.isTransientError(const SttException('HTTP 503 오류')), isTrue);
      expect(SttService.isTransientError(const SttException('HTTP 429 rate limit')), isTrue);
      expect(SttService.isTransientError(const SttException('HTTP 401 unauthorized')), isFalse);
      expect(SttService.isTransientError(const SttException('API 키가 올바르지 않아요')), isFalse);
      expect(SttService.isTransientError(const SttCancelledException()), isFalse);
    });

    test('transcribeRecording retries transient 503 once and succeeds', () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        if (calls == 1) {
          return http.Response('temporary error', 503);
        }
        return http.Response(
          jsonEncode({'text': '재시도 성공 말씀'}),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final service = SttService(
        client: client,
        native: _FakeSttNative(),
        readChunkBytes: (_) async => Uint8List.fromList([1, 2, 3]),
        chunkMaxRetries: 2,
        chunkRetryDelay: Duration.zero,
      );
      addTearDown(service.dispose);

      final result = await service.transcribeRecording(
        recordingUri: 'content://rec/1',
        recordingTitle: '테스트 녹음',
        recordedAtSeconds: 100,
        settings: const SttSettings(providerId: SttProviderId.groq),
      );
      expect(result.text, contains('재시도 성공'));
      expect(calls, 2);
    });
  });

  group('CatalogCacheService persistence', () {
    test('writeRaw returns true and reads back from configured directory', () async {
      final dir = await Directory.systemTemp.createTemp('logoson_cache_test_');
      addTearDown(() async {
        CatalogCacheService.debugDirectory = null;
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      CatalogCacheService.debugDirectory = dir;

      final ok = await CatalogCacheService.instance.writeRaw('test_cat', '{"items":[1,2]}');
      expect(ok, isTrue);
      final raw = await CatalogCacheService.instance.readRaw('test_cat');
      expect(raw, '{"items":[1,2]}');
    });
  });
}

class _FakeSttNative implements SttNativeAdapter {
  @override
  Future<String?> getApiKey(String providerId) async => 'gsk_testkey123456';

  @override
  Future<SttPreparedAudio> prepareChunks(String uri, {required int maxChunkBytes}) async {
    return const SttPreparedAudio(
      sessionDir: '',
      totalDurationMs: 1000,
      chunks: [
        SttAudioChunk(
          path: '/fake/chunk0.mp3',
          mime: 'audio/mpeg',
          bytes: 3,
          startMs: 0,
          endMs: 1000,
        ),
      ],
    );
  }

  @override
  Future<void> cleanupChunks(String sessionDir) async {}
}
