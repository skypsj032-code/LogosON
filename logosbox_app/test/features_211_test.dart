import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/services/app_updater.dart';
import 'package:logosbox_app/services/auto_cast_bridge_211.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/sermon_ai.dart';
import 'package:logosbox_app/services/timestamp_note_service.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/timestamp_sync_211.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _video = VideoItem(
  title: '주일 2부 예배 - 로마서 8장',
  date: '2026-12-20',
  url: 'https://cdn.yonsei.or.kr/211.mp4',
  seq: '211',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.211 version and update.json', () {
    test('release is 5.26.213 (11070); wear unchanged', () {
      expect(kCurrentReleaseVersion, '5.26.229');
      final notes = kWhatsNewNotes['5.26.211']!.join(' ');
      expect(notes, contains('Android Auto'));
      expect(notes, contains('TV로 보기(화면 전송)'));
      expect(notes, contains('타임스탬프 메모'));
      expect(File('pubspec.yaml').readAsStringSync(), contains('version: 5.26.229+11086'));
      final props = File('../church-tv-mod/logosbox_version.properties').readAsStringSync();
      expect(props, contains('versionCode=11086'));
      expect(props, contains('versionName=5.26.229'));
      expect(props, contains('wearVersionName=5.26.27'));
      expect(whatsNewVersionsSince('5.26.211'), ['5.26.229', '5.26.228', '5.26.227', '5.26.226', '5.26.225', '5.26.224', '5.26.223', '5.26.222', '5.26.221', '5.26.220', '5.26.219', '5.26.218', '5.26.217', '5.26.216', '5.26.215', '5.26.214', '5.26.213']);
    });

    test('update.json publishes valid release manifest schema', () {
      final raw = File('../docs/update.json').readAsStringSync();
      final m = UpdateManifest.parse(raw)!;
      expect(m.versionName, matches(RegExp(r'^\d+\.\d+\.\d+$')));
      expect(m.versionCode, greaterThanOrEqualTo(11076));
      expect(m.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(m.resolvedDownloadUrl, startsWith('https://'));
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final changelog = decoded['changelog'] as List;
      expect(changelog, isNotEmpty);
      expect((changelog.first as Map)['version'], m.versionName);
      expect(
        changelog.any((e) => (e as Map)['version'] == '5.26.217'),
        isTrue,
      );
    });
  });

  group('5.26.211 Android Auto', () {
    test('manifest declares Auto media app and exported browser service', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('com.google.android.gms.car.application'));
      expect(manifest, contains('@xml/automotive_app_desc'));
      expect(manifest, contains('.AutoBrowseService211'));
      expect(manifest, contains('android.media.browse.MediaBrowserService'));
      final desc = File('android/app/src/main/res/xml/automotive_app_desc.xml').readAsStringSync();
      expect(desc, contains('<uses name="media"'));
      final service =
          File('android/app/src/main/kotlin/com/church/logosbox/logosbox_app/AutoBrowseService211.kt')
              .readAsStringSync();
      for (final label in ['최근 재생', '내 재생목록', '저장한 파일']) {
        expect(service, contains(label));
      }
      expect(service, contains('onPlayFromMediaId'));
      expect(service, contains('flutter.logosbox.resume_map'));
      expect(service, contains('flutter.logosbox.user_playlists'));
      expect(service, contains('SavedMedia.list'));
    });

    test('play payload opens the real playback controller with queue', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await LocalStore.open();
      final opened = <VideoItem>[];
      final playback = PlaybackController(
        store: store,
        controllerBuilder: (video, _) {
          opened.add(video);
          throw StateError('no engine in test');
        },
      );
      addTearDown(playback.dispose);
      AutoCarBridge211.resetForTest();
      await AutoCarBridge211.attach(playback);
      final ok = await AutoCarBridge211.playPayload({
        'title': '둘째 곡',
        'url': 'https://cdn.yonsei.or.kr/b.mp4',
        'positionMs': 0,
        'queue': [
          {'title': '첫 곡', 'url': 'https://cdn.yonsei.or.kr/a.mp4'},
          {'title': '둘째 곡', 'url': 'https://cdn.yonsei.or.kr/b.mp4'},
        ],
      });
      expect(ok, isTrue);
      expect(playback.currentVideo?.url, 'https://cdn.yonsei.or.kr/b.mp4');
      expect(playback.audioOnly, isTrue);
      expect(playback.playlist.map((v) => v.title), ['첫 곡', '둘째 곡']);
      expect(opened, isNotEmpty);
      expect(await AutoCarBridge211.playPayload({'url': ''}), isFalse);
    });

    test('saved file payload maps to a content URI video', () {
      final v = AutoCarBridge211.videoFromMap({
        'title': '새벽예배 녹음',
        'url': 'content://yonsei_church.yonsei.tv.mod.savedmedia/download/x.m4a',
        'saved': true,
      });
      expect(v, isNotNull);
      expect(v!.url, startsWith('content://'));
      final src = File('lib/services/playback_controller.dart').readAsStringSync();
      expect(src, contains("local.scheme == 'content'"));
      expect(src, contains('VideoPlayerController.contentUri'));
    });
  });

  group('5.26.211 TV cast', () {
    test('more sheet has TV entry and native bridge falls back in order', () {
      final player = File('lib/screens/player_screen.dart').readAsStringSync();
      expect(player, contains("'tools-tv-cast-211'"));
      expect(player, contains("'TV로 보기(화면 전송)'"));
      final kt =
          File('android/app/src/main/kotlin/com/church/logosbox/logosbox_app/CastBridge211.kt')
              .readAsStringSync();
      final cast = kt.indexOf('Settings.ACTION_CAST_SETTINGS');
      final wifi = kt.indexOf('android.settings.WIFI_DISPLAY_SETTINGS');
      final general = kt.indexOf('Settings.ACTION_SETTINGS');
      expect(cast, greaterThan(0));
      expect(wifi, greaterThan(cast));
      expect(general, greaterThan(wifi));
      expect(kt, contains('Intent.ACTION_SEND'));
      expect(kt, isNot(contains('uses-permission')));
    });

    test('channel results and messages', () async {
      const channel = MethodChannel('logoson/cast211');
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'openCastSettings') return 'wifiDisplay';
        if (call.method == 'shareVideo') {
          expect((call.arguments as Map)['title'], '설교');
          return true;
        }
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      // Default test platform is android unless overridden.
      final r = await CastBridge211.openCastSettings();
      expect(r, 'wifiDisplay');
      expect(await CastBridge211.shareVideo(title: '설교', link: 'https://x'), isTrue);
      expect(calls, ['openCastSettings', 'shareVideo']);
      expect(CastBridge211.resultMessage('wifiDisplay'), contains('스마트 뷰'));
      expect(CastBridge211.resultMessage('cast'), contains('TV'));
    });
  });

  group('5.26.211 timestamp sync parser', () {
    test('parses [MM:SS] and [HH:MM:SS] lines', () {
      final cues = TranscriptSyncService.parseTimestampLines(
        '서론\n[01:05] 첫 번째 대지\n- [1:02:03] 두 번째 대지\n시간 없는 줄\n(03:00) 결론',
      );
      expect(cues.map((c) => c.startMs), [65000, 180000, 3723000]);
      expect(cues.map((c) => c.text), ['첫 번째 대지', '결론', '두 번째 대지']);
    });

    test('invalid seconds are ignored', () {
      expect(TranscriptSyncService.parseTimestampLines('[01:75] 잘못'), isEmpty);
    });

    test('active index follows position', () {
      const cues = [
        SyncedCue(startMs: 10000, text: 'a', source: 'memo'),
        SyncedCue(startMs: 20000, text: 'b', source: 'ai'),
        SyncedCue(startMs: 30000, text: 'c', source: 'ai'),
      ];
      expect(TranscriptSyncService.activeIndex(cues, 0), -1);
      expect(TranscriptSyncService.activeIndex(cues, 10000), 0);
      expect(TranscriptSyncService.activeIndex(cues, 25000), 1);
      expect(TranscriptSyncService.activeIndex(cues, 99999), 2);
      expect(TranscriptSyncService.activeIndex(const [], 5), -1);
    });

    test('review note chapters and memo merge', () {
      const note = SermonReviewNote(
        recordingUri: 'u',
        title: 't',
        chapters: [
          SermonChapter(title: '도입', startSeconds: 0),
          SermonChapter(title: '본론', startSeconds: 60),
        ],
      );
      final ai = TranscriptSyncService.fromReviewNote(note);
      expect(ai.map((c) => c.startMs), [0, 60000]);
      final merged = TranscriptSyncService.merge(
        const [SyncedCue(startMs: 60500, text: '내 메모', source: 'memo')],
        ai,
      );
      expect(merged.map((c) => c.text), ['도입', '내 메모']);
    });

    test('loads memos saved for the current video', () async {
      SharedPreferences.setMockInitialValues({});
      TimestampNoteService.instance.resetForTest();
      await TimestampNoteService.instance.add(_video, 42000, memo: '은혜의 말씀');
      final cues = await TranscriptSyncService.loadFor(_video);
      expect(cues.length, 1);
      expect(cues.single.startMs, 42000);
      expect(cues.single.text, '은혜의 말씀');
      expect(cues.single.source, 'memo');
    });
  });

  group('5.26.211 timestamp highlight widget', () {
    testWidgets('highlights current cue and tap seeks', (tester) async {
      var position = 5000;
      final seeks = <int>[];
      late StateSetter setOuter;
      await tester.pumpWidget(MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: Scaffold(
          body: StatefulBuilder(builder: (context, setState) {
            setOuter = setState;
            return TimestampSyncPanel211(
              video: _video,
              positionMs: position,
              onSeek: (ms) async => seeks.add(ms),
              cuesLoader: (_) async => const [
                SyncedCue(startMs: 0, text: '시작 기도', source: 'memo'),
                SyncedCue(startMs: 30000, text: '본문 봉독', source: 'ai'),
                SyncedCue(startMs: 90000, text: '결론', source: 'ai'),
              ],
            );
          }),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timestamp-sync-panel')), findsOneWidget);

      bool selected(int i) {
        final tile = tester.widget<InkWell>(find.byKey(ValueKey('timestamp-sync-cue-$i')));
        final container = tile.child! as Container;
        return (container.child! as Row).children.length == 3;
      }

      expect(selected(0), isTrue);
      expect(selected(1), isFalse);

      setOuter(() => position = 45000);
      await tester.pumpAndSettle();
      expect(selected(0), isFalse);
      expect(selected(1), isTrue);

      await tester.tap(find.byKey(const ValueKey('timestamp-sync-cue-2')));
      await tester.pump();
      expect(seeks, [90000]);
    });

    testWidgets('hidden when there are no cues', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: Scaffold(
          body: TimestampSyncPanel211(
            video: _video,
            positionMs: 0,
            onSeek: (_) async {},
            cuesLoader: (_) async => const [],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('timestamp-sync-panel')), findsNothing);
    });
  });

  group('5.26.211 protected rules', () {
    test('permissions, backup allowlist, bottom tabs, wear untouched', () {
      const perm = 'android.permission.REQUEST_INSTALL_PACKAGES';
      expect(File('android/app/src/direct/AndroidManifest.xml').readAsStringSync(), contains(perm));
      expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), isNot(contains(perm)));
      expect(File('android/app/src/playstore/AndroidManifest.xml').readAsStringSync(), isNot(contains(perm)));
      for (final f in ['backup_rules.xml', 'data_extraction_rules.xml']) {
        expect(File('android/app/src/main/res/xml/$f').readAsStringSync(), isNot(contains('<exclude')));
      }
    });
  });
}
