import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/theme/logos_typography.dart';
import 'package:logosbox_app/widgets/logos_motion.dart';
import 'package:logosbox_app/widgets/sanctuary_widgets.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.206 release version & WhatsNew notes', () {
    test('kCurrentReleaseVersion is 5.26.206 with release notes', () {
      expect(kCurrentReleaseVersion, '5.26.224');
      final notes = kWhatsNewNotes['5.26.206'];
      expect(notes, isNotNull);
      expect(notes, isNotEmpty);
    });
  });

  group('5.26.206 교우소식 4-category filter & prefix strip', () {
    test('newsDisplayTitle strips numeric and bracket prefixes cleanly', () {
      expect(
        ChurchGuideApi.newsDisplayTitle('94. [결혼 장례] 홍길동 성도 모친 소천'),
        '홍길동 성도 모친 소천',
      );
      expect(
        ChurchGuideApi.newsDisplayTitle('102. [출산] 김철수 집사 득남'),
        '김철수 집사 득남',
      );
      expect(
        ChurchGuideApi.newsDisplayTitle('[결혼] 이영희 청년 혼인'),
        '이영희 청년 혼인',
      );
      expect(
        ChurchGuideApi.newsDisplayTitle('일반 교우소식 제목'),
        '일반 교우소식 제목',
      );
    });

    test('newsListTopic classifies condolence, wedding, birth, other', () {
      expect(ChurchGuideApi.newsListTopic('홍길동 성도 모친 소천'), NewsTopic.condolence);
      expect(ChurchGuideApi.newsListTopic('[장례] 별세 안내'), NewsTopic.condolence);
      expect(ChurchGuideApi.newsListTopic('이영희 청년 결혼 감사'), NewsTopic.wedding);
      expect(ChurchGuideApi.newsListTopic('김철수 집사 득남 출산'), NewsTopic.birth);
      expect(ChurchGuideApi.newsListTopic('감사 인사드립니다'), NewsTopic.other);
      expect(ChurchGuideApi.newsTopicLabel(NewsTopic.condolence), '장례');
      expect(ChurchGuideApi.newsTopicLabel(NewsTopic.wedding), '결혼');
      expect(ChurchGuideApi.newsTopicLabel(NewsTopic.birth), '출산');
      expect(ChurchGuideApi.newsTopicLabel(NewsTopic.other), '기타');
    });
  });

  group('5.26.206 VideoPosterCard thumbnail overlay & protected keys', () {
    testWidgets('VideoPosterCard renders overlay stack and preserves 3 action keys', (tester) async {
      const item = VideoItem(
        title: '주일 2부 예배 말씀',
        date: '2026-12-27',
        url: 'https://ybsvod.vcast.im/vod/test.mp4/index.m3u8',
        category: '주일예배',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 340,
                child: VideoPosterCard(
                  video: item,
                  onPlay: () {},
                  onListen: () {},
                  onAddToPlaylist: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('card-overlay-stack')), findsOneWidget);
      expect(find.byKey(const ValueKey('card-slim-actions')), findsOneWidget);
      expect(find.byKey(const ValueKey('card-listen-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('card-playlist-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('card-save-button')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('5.26.206 Home screen deduplication & featured cards', () {
    testWidgets('Home has exactly 1 설교 다시보기 entry, topbar search, and no overflow at 360dp', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SharedPreferences.setMockInitialValues({
        'logoson.phone_options_imported_v1': true,
        'app_guide_seen_v1': true,
        kWhatsNewSeenKey: kCurrentReleaseVersion,
      });
      final store = await LocalStore.open();
      final mockClient = MockClient((_) async => http.Response('', 200));
      final state = AppState(
        store: store,
        api: ChurchApi(client: mockClient),
        guideApi: ChurchGuideApi(client: mockClient),
        playback: PlaybackController(store: store),
      );
      addTearDown(state.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          home: AppStateScope(
            state: state,
            child: const Scaffold(body: HomeScreen()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('설교 다시보기'), findsOneWidget);
      expect(find.text('성경대학'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-topbar-search')), findsOneWidget);
      expect(find.text('홈 편집'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-edit-layout')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('5.26.206 Typography, Motion & Android Auto Backup rules', () {
    test('LogosTypography 5-step scale has minimum 12sp', () {
      expect(LogosTypography.title, 20);
      expect(LogosTypography.section, 17);
      expect(LogosTypography.body, 15);
      expect(LogosTypography.sub, 13);
      expect(LogosTypography.caption, 12);
      expect(LogosTypography.minSize, 12);
      expect(LogosTypography.snap(9), 12);
    });

    test('LogosSheetRoute duration is 340ms', () {
      final route = LogosSheetRoute<void>(builder: (_) => const SizedBox());
      expect(route.transitionDuration, const Duration(milliseconds: 340));
    });

    test('Android Auto Backup rules include app prefs and exclude STT secrets', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:allowBackup="true"'));
      expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
      expect(manifest, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));

      final backupRules = File('android/app/src/main/res/xml/backup_rules.xml').readAsStringSync();
      expect(backupRules, contains('<include domain="sharedpref" path="FlutterSharedPreferences.xml"'));
      expect(backupRules, contains('<include domain="sharedpref" path="church_tv_user_options_v3.xml"'));
      expect(backupRules, isNot(contains('<include domain="sharedpref" path="logoson_stt_secrets.xml"')));
      expect(backupRules, isNot(contains('<exclude ')));

      final dataRules = File('android/app/src/main/res/xml/data_extraction_rules.xml').readAsStringSync();
      expect(dataRules, contains('<include domain="sharedpref" path="FlutterSharedPreferences.xml"'));
      expect(dataRules, contains('<include domain="sharedpref" path="church_tv_user_options_v3.xml"'));
      expect(dataRules, isNot(contains('<include domain="sharedpref" path="logoson_stt_secrets.xml"')));
      expect(dataRules, isNot(contains('<exclude ')));
    });

    test('MoreScreen displays natural Korean STT label', () {
      final moreSrc = File('lib/screens/more_screen.dart').readAsStringSync();
      expect(moreSrc, contains('음성 받아쓰기 · 설교 요약'));
      expect(moreSrc, isNot(contains('AI 음성 받아쓰기 (STT)')));
    });
  });
}
