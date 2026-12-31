import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/screens/sermon_review_screen.dart';
import 'package:logosbox_app/screens/settings_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/audio_preferences_209.dart';
import 'package:logosbox_app/services/auto_download_service.dart';
import 'package:logosbox_app/services/backup_codec.dart';
import 'package:logosbox_app/services/backup_service.dart';
import 'package:logosbox_app/services/drive_backup_sync_214.dart';
import 'package:logosbox_app/services/easy_mode.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/sermon_ai.dart';
import 'package:logosbox_app/services/stt_models.dart';
import 'package:logosbox_app/services/stt_transcript_store.dart';
import 'package:logosbox_app/services/timestamp_note_service.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _read(String path) => File(path).readAsStringSync();

const _v1 = VideoItem(
  title: '주일 2부 설교 1',
  date: '2026-12-20',
  url: 'https://cdn.yonsei.or.kr/1.mp4',
  seq: '1',
  category: '설교',
);
const _v2 = VideoItem(
  title: '수요 설교 2',
  date: '2026-12-23',
  url: 'https://cdn.yonsei.or.kr/2.mp4',
  seq: '2',
  category: '설교',
);
const _v3 = VideoItem(
  title: '금요 철야 3',
  date: '2026-12-25',
  url: 'https://cdn.yonsei.or.kr/3.mp4',
  seq: '3',
  category: '설교',
);

Future<AppState> _makeState() async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = MockClient((_) async => http.Response('{}', 404));
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
}

Widget _wrap(AppState state, Widget home) => AppStateScope(
      state: state,
      child: MaterialApp(theme: LogosTheme.build(Brightness.light), home: home),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TimestampNoteService.instance.resetForTest();
    AudioPreferences209.instance.resetForTest();
  });

  group('5.26.215 P0 privacy link & doc alignment', () {
    test('more_screen uses privacy-policy.html instead of broken privacy.html', () {
      final more = _read('lib/screens/more_screen.dart');
      expect(more, contains('https://logoson.pages.dev/privacy-policy.html'));
      expect(more, isNot(contains('/LogosON/privacy.html')));
    });

    test('Play Store checklist and submission docs align on default no-Worker collection', () {
      final checklist = _read('../docs/playstore/PLAY_STORE_CHECKLIST.md');
      final submission = _read('../docs/play-console-submission.md');
      expect(checklist, contains('WORKER_BASE_URL'));
      expect(submission, contains('WORKER_BASE_URL'));
      expect(submission, contains('선택 사항'));
      expect(File('../docs/drive-oauth-setup.md').existsSync(), isTrue);
    });
  });

  group('5.26.215 P0 expanded backup, restore & Drive merge', () {
    test('backup encode/parse/restore roundtrips notes, transcripts, reviews and extended settings', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final state = await _makeState();
      addTearDown(state.dispose);
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.church.logosbox/native_engine'),
        (call) async {
          if (call.method == 'exportNativeSettings') return <String, Object?>{};
          if (call.method == 'backupSchedules') return <Object?>[];
          if (call.method == 'restoreSchedules') return true;
          if (call.method == 'playbackSettings') return <String, Object?>{};
          return null;
        },
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('logoson/worship213'),
        (_) async => null,
      );

      await TimestampNoteService.instance.add(_v1, 95000, memo: '은혜 메모');
      final sttStore = await SttTranscriptStore.open();
      await sttStore.saveTranscript(const SttTranscript(
        recordingUri: 'content://media/1',
        recordingTitle: '주일 설교',
        recordedAtSeconds: 1700000000,
        providerId: SttProviderId.openai,
        providerLabel: 'OpenAI',
        model: 'gpt-4o-mini-transcribe',
        language: 'ko',
        text: '테스트 설교 원고 본문입니다.',
        createdAtMs: 1700000001000,
        chunkCount: 1,
        durationMs: 60000,
      ));
      final reviewStore = await SermonReviewStore.open();
      await reviewStore.save(const SermonReviewNote(
        recordingUri: 'content://media/1',
        title: '주일 설교',
        summary: ['핵심 1'],
        updatedAtMs: 1700000002000,
      ));
      await EasyModeSettings.set(true);
      await AudioPreferences209.instance.setOledWorship(true);
      await AutoDownloadService.instance.setAudioOnly(true);
      await AutoDownloadService.instance.setAutoClean(false);

      final exported = await buildBackupJson(state);
      final parsed = parseBackup(exported);
      expect(parsed.hasTimestampNotes, isTrue);
      expect(parsed.timestampNotes.length, 1);
      expect(parsed.timestampNotes.first.memo, '은혜 메모');
      expect(parsed.hasTranscripts, isTrue);
      expect(parsed.transcripts['content://media/1']?.text, contains('테스트 설교 원고'));
      expect(parsed.hasReviewNotes, isTrue);
      expect(parsed.reviewNotes['content://media/1']?.summary, ['핵심 1']);
      expect(restoreConfirmMessage(parsed), contains('메모 1개'));
      expect(restoreConfirmMessage(parsed), contains('원고 1개'));
      expect(restoreConfirmMessage(parsed), contains('복습 노트 1개'));

      // Wipe and restore
      await TimestampNoteService.instance.replaceAll(const []);
      await sttStore.replaceAllTranscripts(const {});
      await reviewStore.replaceAll(const {});
      await EasyModeSettings.set(false);
      await AudioPreferences209.instance.setOledWorship(false);
      await AutoDownloadService.instance.setAudioOnly(false);
      await AutoDownloadService.instance.setAutoClean(true);

      final ok = await restoreBackup(state, parsed);
      expect(ok, isTrue);
      expect(TimestampNoteService.instance.notes.first.memo, '은혜 메모');
      expect(sttStore.getTranscript('content://media/1')?.text, contains('테스트 설교 원고'));
      expect(reviewStore.get('content://media/1')?.summary, ['핵심 1']);
      expect(EasyModeSettings.enabled.value, isTrue);
      expect(AudioPreferences209.instance.oledWorship, isTrue);
      // 5.26.222: restoring an old backup keeps the fixed download behavior.
      expect(AutoDownloadService.instance.audioOnly, isFalse);
      expect(AutoDownloadService.instance.autoClean, isTrue);

      await EasyModeSettings.set(false);
    });

    test('Drive merge unions timestampNotes and merges transcripts and reviewNotes (local wins)', () {
      final local = jsonEncode({
        'format': 'logoson-backup',
        'version': 1,
        'settings': {'themeMode': 'dark'},
        'playlists': [],
        'schedules': [],
        'bookmarks': [],
        'timestampNotes': [
          {'id': 'n1', 'video': _v1.toJson(), 'positionMs': 1000, 'memo': '로컬 메모', 'createdAtMs': 2},
        ],
        'transcripts': {
          'u1': {
            'recordingUri': 'u1',
            'recordingTitle': 'A',
            'text': '로컬 원고',
            'createdAtMs': 2,
          },
        },
        'reviewNotes': {
          'u1': {'recordingUri': 'u1', 'title': 'A', 'summary': ['로컬 요약']},
        },
      });
      final remote = jsonEncode({
        'format': 'logoson-backup',
        'version': 1,
        'settings': {'themeMode': 'light'},
        'playlists': [],
        'schedules': [],
        'bookmarks': [],
        'timestampNotes': [
          {'id': 'n1', 'video': _v1.toJson(), 'positionMs': 1000, 'memo': '원격 메모', 'createdAtMs': 1},
          {'id': 'n2', 'video': _v2.toJson(), 'positionMs': 2000, 'memo': '다른 기기 메모', 'createdAtMs': 3},
        ],
        'transcripts': {
          'u1': {'recordingUri': 'u1', 'recordingTitle': 'A', 'text': '원격 원고', 'createdAtMs': 1},
          'u2': {'recordingUri': 'u2', 'recordingTitle': 'B', 'text': '원격 B', 'createdAtMs': 1},
        },
        'reviewNotes': {
          'u2': {'recordingUri': 'u2', 'title': 'B', 'summary': ['원격 B 요약']},
        },
      });
      final merged = parseBackup(mergeBackupJson(local, remote));
      expect(merged.timestampNotes.map((n) => n.id), containsAll(['n1', 'n2']));
      expect(merged.timestampNotes.firstWhere((n) => n.id == 'n1').memo, '로컬 메모');
      expect(merged.transcripts['u1']?.text, '로컬 원고');
      expect(merged.transcripts['u2']?.text, '원격 B');
      expect(merged.reviewNotes.keys, containsAll(['u1', 'u2']));
    });
  });

  group('5.26.215 auto download audioOnly, autoClean & native job', () {
    test('audioOnly and autoClean persist and pickPruneTargets prefers completed then oldest tracked only', () async {
      SharedPreferences.setMockInitialValues({});
      final svc = AutoDownloadService.instance;
      await svc.load();
      await svc.setAudioOnly(true);
      await svc.setAutoClean(false);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(AutoDownloadService.audioOnlyKey), isTrue);
      expect(prefs.getBool(AutoDownloadService.autoCleanKey), isFalse);

      final targets = AutoDownloadService.pickPruneTargets(
        trackedOrder: ['설교 1', '설교 2', '설교 3'],
        savedNameToUri: {
          '설교 1.m4a': 'uri://1',
          '설교 2.m4a': 'uri://2',
          '설교 3.m4a': 'uri://3',
          '수동 녹음.m4a': 'uri://manual',
        },
        completedNames: {'설교 2'},
        maxKeep: 3,
        incomingCount: 2,
      );
      expect(targets, ['uri://2', 'uri://1']);
      expect(targets, isNot(contains('uri://manual')));

      await svc.setAudioOnly(false);
      await svc.setAutoClean(true);
    });

    testWidgets('Library menu shows one auto-download switch and no audio-only or auto-clean toggles', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(412, 1200);
        addTearDown(tester.view.reset);

        final state = await _makeState();
        addTearDown(state.dispose);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('com.church.logosbox/native_engine'),
          (call) async {
            if (call.method == 'getCapabilities') return {'platform': 'android', 'sdkInt': 34};
            if (call.method == 'playbackSettings') return <String, Object?>{};
            if (call.method == 'getLauncherIcon') return 'record';
            return null;
          },
        );
        await state.initCapabilities();
        await AutoDownloadService.instance.load();
        await AutoDownloadService.instance.setEnabled(true);

        await tester.pumpWidget(_wrap(state, const SettingsScreen()));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('auto-download-audio-only-toggle')), findsNothing);
        expect(find.byKey(const ValueKey('auto-download-auto-clean-toggle')), findsNothing);
        expect(find.text('Wi-Fi 전용 자동 다운로드'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(_wrap(state, const Scaffold(body: LibraryScreen())));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('library-more-menu')));
        await tester.pumpAndSettle();
        final menu = find.byKey(const ValueKey('library-download-settings'));
        expect(menu, findsOneWidget);
        expect(find.descendant(of: menu, matching: find.byType(Switch)), findsOneWidget);
        expect(tester.widget<Switch>(find.descendant(of: menu, matching: find.byType(Switch))).value, isTrue);
        expect(find.text('음성 전용으로 받기'), findsNothing);
        expect(find.text('오래된 자동 저장 자동 정리'), findsNothing);
        expect(AutoDownloadService.instance.audioOnly, isFalse);
        expect(AutoDownloadService.instance.autoClean, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        await AutoDownloadService.instance.setEnabled(false);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('5.26.215 library batch delete & completed cleanup', () {
    test('findCompletedSavedRows skips legacy files and matches completed progress', () {
      final rows = <Map<Object?, Object?>>[
        {'uri': 'content://media/1', 'name': '로마서 강해 1.mp3', 'origin': 'download'},
        {'uri': 'content://media/2', 'name': '창세기 강해 2.mp3', 'origin': 'download'},
        {'uri': 'content://media/3', 'name': '로마서 강해 1.mp3', 'legacy': true, 'origin': 'recording'},
      ];
      final res = findCompletedSavedRows(
        rows,
        resumeMap: const {
          'k1': ResumeRecord(
            key: 'k1',
            title: '로마서 강해 1',
            url: 'https://cdn.yonsei.or.kr/1.mp4',
            date: '',
            thumbnail: '',
            positionMs: 950,
            durationMs: 1000,
            updatedAtMs: 1,
          ),
        },
        isCompleted: (_) => false,
      );
      expect(res.map((r) => r['uri']), ['content://media/1']);
    });

    testWidgets('Library selection mode toggles batch bar and deletes selected rows after confirm', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(412, 900);
        addTearDown(tester.view.reset);

        final deleted = <String>[];
        final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          const MethodChannel('com.church.logosbox/native_engine'),
          (call) async {
            if (call.method == 'getCapabilities') return {'platform': 'android', 'sdkInt': 34};
            if (call.method == 'playbackSettings') return <String, Object?>{};
            if (call.method == 'listRecordings') {
              return <Map<String, Object?>>[
                {'uri': 'content://media/1', 'name': '주일 설교 1.m4a', 'kind': 'audio', 'origin': 'download', 'bytes': 1048576, 'dateSeconds': 100},
                {'uri': 'content://media/2', 'name': '수요 설교 2.m4a', 'kind': 'audio', 'origin': 'recording', 'bytes': 2097152, 'dateSeconds': 200},
              ].where((r) => !deleted.contains(r['uri'])).toList();
            }
            if (call.method == 'deleteRecording') {
              deleted.add((call.arguments as Map)['uri'] as String);
              return true;
            }
            return null;
          },
        );
        final state = await _makeState();
        await state.initCapabilities();
        addTearDown(state.dispose);

        await tester.pumpWidget(_wrap(state, const Scaffold(body: LibraryScreen())));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('library-select-mode-toggle')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('library-batch-bar')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('library-batch-select-all')));
        await tester.pumpAndSettle();
        expect(find.text('선택 삭제 (2)'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('library-batch-delete-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('library-batch-delete-confirm')));
        await tester.pumpAndSettle();

        expect(deleted, containsAll(['content://media/1', 'content://media/2']));
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('5.26.215 playback queue reorder/remove & VOD review CTA', () {
    test('PlaybackController reorders and removes items keeping current index accurate', () async {
      final state = await _makeState();
      addTearDown(state.dispose);
      final p = state.playback;
      await p.open(_v2, playlist: const [_v1, _v2, _v3], fromAuto: true);
      expect(p.activeQueue.map((v) => v.seq), ['1', '2', '3']);
      expect(p.activeQueueIndex, 1);

      // Move first item (_v1) after _v2 (final index 2).
      p.reorderQueue(0, 2);
      expect(p.activeQueue.map((v) => v.seq), ['2', '3', '1']);
      expect(p.activeQueueIndex, 0);

      // Cannot remove currently playing item (index 0).
      expect(p.removeFromQueue(0), isFalse);
      expect(p.removeFromQueue(1), isTrue);
      expect(p.activeQueue.map((v) => v.seq), ['2', '1']);
      expect(p.activeQueueIndex, 0);
    });

    testWidgets('SermonReviewScreen empty state shows 1-tap STT start CTA', (tester) async {
      final state = await _makeState();
      addTearDown(state.dispose);
      await tester.pumpWidget(_wrap(
        state,
        const SermonReviewScreen(
          recordingUri: 'https://cdn.yonsei.or.kr/sermon.mp4',
          recordingTitle: '온라인 설교',
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('review-start-stt-btn')), findsOneWidget);
      expect(find.text('음성 받아쓰기 시작 → 복습 노트 만들기'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('5.26.215 PWA, Wear OS, native VOD STT & excluded feature check', () {
    test('PWA includes search, 66 Bible books, worship schedule, JSON backup and bumped cache', () {
      final html = _read('../docs/pwa/index.html');
      final js = _read('../docs/pwa/app.js');
      final sw = _read('../docs/pwa/sw.js');
      expect(html, contains('id="search-form"'));
      expect(html, contains('id="bible66-card"'));
      expect(html, contains('id="church-guide-card"'));
      expect(html, contains('id="pwa-backup-card"'));
      expect(html, contains('id="player-stage"'));
      expect(html, contains('id="mini-player"'));
      expect(html, contains('id="oled-overlay"'));
      expect(html, contains('id="confirm-dialog"'));
      expect(html, contains('5.26.220'));
      expect(html, isNot(contains('player-slot-praise')));
      expect(html, isNot(contains('getUserMedia')));
      expect(js, contains('BIBLE_BOOKS'));
      expect(js, contains('exportPwaBackup'));
      expect(js, contains('renderNextWorship'));
      expect(js, contains('mediaSession'));
      expect(js, isNot(contains('getUserMedia')));
      expect(js, isNot(contains('MediaRecorder')));
      expect(sw, contains('logoson-pwa-5.26.223-v9'));
      expect(sw, contains('SKIP_WAITING'));
    });

    test('Wear OS and native Kotlin sources include speed/volume, worship tile, VOD STT, Drive stub', () {
      expect(_read('../church-tv-mod/wear/src/shared/java/com/church/logosbox/wear/RecordingLink.java'), contains('SPEED = "speed"'));
      expect(_read('../church-tv-mod/wear/src/main/java/com/church/logosbox/wear/WearMainActivity.java'), contains('RecordingLink.VOL_UP'));
      expect(_read('../church-tv-mod/wear/src/main/java/com/church/logosbox/wear/LogosBoxTileService.java'), contains('nextWorshipSummary'));
      expect(_read('android/app/src/main/kotlin/com/church/logosbox/logosbox_app/WatchLink.kt'), contains('"vol:up"'));
      expect(_read('android/app/src/main/kotlin/com/church/logosbox/logosbox_app/MediaTools.kt'), contains('vod_source'));
      expect(_read('android/app/src/main/kotlin/com/church/logosbox/logosbox_app/AutoDownloadJobService215.kt'), contains('AutoDownloadJobService215'));
      expect(_read('android/app/src/main/kotlin/com/church/logosbox/logosbox_app/DriveOAuthBridge214.kt'), contains('logoson/drive_backup_214'));
    });

    test('5.26.221 short prayer dictation sheet is removed', () {
      expect(File('lib/screens/local_short_stt_sheet.dart').existsSync(), isFalse);
    });
  });
}
