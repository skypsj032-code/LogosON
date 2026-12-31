import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/church_guide_screen.dart';
import 'package:logosbox_app/screens/live_alarm.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/services/recording_event_223.dart';
import 'package:logosbox_app/services/universal_preferences.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBulletinGuideApi extends ChurchGuideApi {
  _FakeBulletinGuideApi(this.body)
      : super(client: MockClient((_) async => http.Response('', 200)));

  final String body;

  @override
  Future<GuidePage> bulletins(int page) async => const GuidePage(
        entries: [
          GuideEntry(
            id: '66165',
            title: '2026년 12월 27일 교회 주보',
            date: '2026-12-23',
            url: 'https://app.yonsei.or.kr/page/subp.html?cd=YN002&mo=_view&seq=66165',
          ),
        ],
        hasMore: false,
      );

  @override
  Future<String> issue(String id) async => body;
}



void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    UniversalPreferences.dataSaver.value = false;
  });

  group('5.26.225 version bump', () {
    test('pubspec, logosbox_version.properties, and whats_new match 5.26.225 (11082)', () {
      expect(kCurrentReleaseVersion, '5.26.225');
      expect(kWhatsNewNotes['5.26.225'], isNotEmpty);
      expect(File('pubspec.yaml').readAsStringSync(), contains('version: 5.26.225+11082'));
      final props = File('../church-tv-mod/logosbox_version.properties').readAsStringSync();
      expect(props, contains('versionCode=11082'));
      expect(props, contains('versionName=5.26.225'));
    });
  });

  group('5.26.223 bulletin paragraphs (정정안)', () {
    test('keeps the original bulletin text and line breaks without added paragraphs', () {
      const sample = '하나님은 선하시고 의로우신 분이시다.\r\n'
          '또한 전지하셔서 모든 것을 알고 계신다.\n\n'
          '아멘!';
      expect(
        ChurchGuideApi.bulletinBody(sample),
        '하나님은 선하시고 의로우신 분이시다.\n또한 전지하셔서 모든 것을 알고 계신다.\n\n아멘!',
      );
    });

    test('inserts U+2060 word joiners inside Hangul words and strips on copy', () {
      const input = '나를 생각하소서 (www.yonsei.or.kr)\n심판하신다(히9:27)';
      final joined = ChurchGuideApi.insertWordJoiners(input);
      expect(joined, contains('생\u2060각\u2060하\u2060소\u2060서'));
      expect(joined, contains('나\u2060를 생\u2060각\u2060하\u2060소\u2060서'));
      expect(joined, contains('(www.yonsei.or.kr)'));
      expect(joined, contains('\n'));
      expect(ChurchGuideApi.stripWordJoiners(joined), input);
    });

    test('formats bulletin upload date as M월 D일 올림', () {
      expect(ChurchGuideApi.bulletinUploadedLabel('2026-12-23'), '12월 23일 올림');
      expect(ChurchGuideApi.bulletinUploadedLabel('2026-02-05'), '2월 5일 올림');
      expect(ChurchGuideApi.bulletinUploadedLabel('미상'), '미상');
    });

    testWidgets('bulletin detail renders original line breaks, word joiners, and upload date', (tester) async {
      const body = '하나님은 선하시고 의로우신 분이시다.\n'
          '그가 하신 선한 말씀대로\n'
          '선과 악을 심판하신다(히9:27).';
      final store = LocalStore(await SharedPreferences.getInstance());
      final state = AppState(
        store: store,
        api: ChurchApi(client: MockClient((_) async => http.Response('[]', 200))),
        guideApi: _FakeBulletinGuideApi(body),
        playback: PlaybackController(store: store),
      );
      const entry = GuideEntry(
        id: '66165',
        title: '2026년 12월 27일 교회 주보',
        date: '2026-12-23',
        url: 'https://app.yonsei.or.kr/page/subp.html?cd=YN002&mo=_view&seq=66165',
      );
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            theme: LogosTheme.build(Brightness.light),
            home: ChurchGuideScreen(
              section: ChurchGuideSection.bulletins,
              initialEntry: entry,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('12월 23일 올림'), findsOneWidget);
      final texts = tester.widgetList<Text>(find.byType(Text)).where(
        (t) => (t.data ?? '').contains('\u2060'),
      ).toList();
      expect(texts.length, 1);
      expect(texts.first.style?.height, 1.68);
      expect(ChurchGuideApi.stripWordJoiners(texts.first.data!), body);
    });
  });

  group('5.26.223 event-based recording file naming', () {
    test('builds NN_<event> YYYYMMDD<slot> with am, pm, and Sunday 4부 sun4', () {
      const event = RecordingEventPeriod(
        name: '설날 축복 대성회',
        startDate: '2026-02-15',
        endDate: '2026-02-19',
      );
      expect(
        RecordingEventNaming.buildEventTitle(
          localStart: DateTime(2026, 2, 16, 10, 0),
          manualEvent: event,
        ),
        '01_설날 축복 대성회 20260216am',
      );
      expect(
        RecordingEventNaming.buildEventTitle(
          localStart: DateTime(2026, 2, 16, 19, 30),
          manualEvent: event,
          existingFileNames: const [
            '01_설날 축복 대성회 20260216am.m4a',
            '01_다른 행사 20260216am.m4a',
          ],
        ),
        '02_설날 축복 대성회 20260216pm',
      );
      expect(
        RecordingEventNaming.buildEventTitle(
          localStart: DateTime(2026, 2, 15, 15, 40),
          manualEvent: event,
          existingFileNames: const [
            '01_설날 축복 대성회 20260215am.m4a',
            '02_설날 축복 대성회 20260215pm.m4a',
          ],
        ),
        '03_설날 축복 대성회 20260215sun4',
      );
    });

    test('returns null outside event period so regular naming stays unchanged', () {
      const event = RecordingEventPeriod(
        name: '설날 축복 대성회',
        startDate: '2026-02-16',
        endDate: '2026-02-19',
      );
      expect(
        RecordingEventNaming.buildEventTitle(
          localStart: DateTime(2026, 2, 20, 10, 0),
          manualEvent: event,
          liveBr: '월,화,수,목,금,토,주일 (04:00 ~ 07:30) 매일 새벽예배',
        ),
        isNull,
      );
    });

    test('sanitizes forbidden filesystem characters and extracts livebr only for special events', () {
      expect(
        RecordingEventNaming.sanitizeEventName('  신년/축복:대성회*2026?  '),
        '신년 축복 대성회 2026',
      );
      expect(
        RecordingEventNaming.extractEventFromLiveBr(
          '월,화,수,목,금,토,주일 (04:00 ~ 07:30) 매일 새벽예배',
        ),
        isNull,
      );
      expect(
        RecordingEventNaming.extractEventFromLiveBr(
          '월~수 (10:00 ~ 21:00) 2026 신년 축복 대성회',
        ),
        '2026 신년 축복 대성회',
      );
    });

    testWidgets('예약 관리 shows 행사 이름 붙이기 direct-input dialog and saves/clears', (tester) async {
      const channel = MethodChannel('com.church.logosbox/native_engine');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'scheduleList') return <Map<String, dynamic>>[];
        return {'status': 'ok'};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(MaterialApp(theme: LogosTheme.build(Brightness.light), home: const ScheduleList(live: true)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const ValueKey('recording-event-entry')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('recording-event-entry')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(
        find.byKey(const ValueKey('recording-event-name-field')),
        '신년 축복 대성회',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('recording-event-save-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final saved = await RecordingEventStore.load();
      expect(saved, isNotNull);
      expect(saved!.name, '신년 축복 대성회');
      expect(find.textContaining('신년 축복 대성회'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('recording-event-entry')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const ValueKey('recording-event-clear-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(await RecordingEventStore.load(), isNull);
    });
  });

  test('Android LiveCaptureService keeps event-based recording names', () {
    final svc = File(
      'android/app/src/main/kotlin/com/church/logosbox/logosbox_app/LiveCaptureService.kt',
    ).readAsStringSync();
    expect(svc, contains('RecordingEventNaming.buildEventTitle'));
  });
}
