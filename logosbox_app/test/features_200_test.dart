import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/screens/library_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBridge extends NativeBridge {
  _FakeBridge({required this.recordings, this.permission = true});

  List<Map<Object?, Object?>> recordings;
  bool permission;
  int listCalls = 0;
  int requestCalls = 0;
  int importCalls = 0;
  final List<String> deleted = [];

  @override
  Future<NativeCapabilities> getCapabilities() async => const NativeCapabilities(
        platform: 'android',
        sdkInt: 34,
        supportsPip: true,
        supportsBackgroundRecording: true,
        supportsWearSync: true,
        engineStage: 'phase2',
      );

  @override
  Future<PlaybackSettings> getPlaybackSettings() async =>
      const PlaybackSettings(usageStatsSend: false);

  @override
  Future<String> getAppVersion() async => '5.26.201';

  @override
  Future<List<Map<Object?, Object?>>?> listRecordings() async {
    listCalls++;
    return recordings;
  }

  @override
  Future<bool> hasLegacyMediaPermission() async => permission;

  @override
  Future<bool> requestLegacyMediaPermission() async {
    requestCalls++;
    permission = true;
    return true;
  }

  @override
  Future<int?> importSavedMedia({bool folder = false}) async {
    importCalls++;
    return 1;
  }

  @override
  Future<bool> deleteRecording(String uri) async {
    deleted.add(uri);
    recordings = recordings.where((r) => r['uri'] != uri).toList();
    return true;
  }
}

const _bridgeChannel = MethodChannel('com.church.logosbox/native_engine');

Future<({AppState state, _FakeBridge bridge})> _harness(
  _FakeBridge bridge,
) async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = MockClient((_) async => http.Response(jsonEncode([]), 200,
      headers: {'content-type': 'application/json; charset=utf-8'}));
  final state = AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
    nativeBridge: bridge,
  );
  await state.initCapabilities();
  return (state: state, bridge: bridge);
}

Widget _wrap(AppState state, Widget child) => AppStateScope(
      state: state,
      child: MaterialApp(
        theme: LogosTheme.build(Brightness.light),
        home: child,
      ),
    );

Future<void> _openLibrary(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_bridgeChannel, (call) async {
    if (call.method == 'listDownloadQueue') return <Map<Object?, Object?>>[];
    if (call.method == 'liveCaptureStatuses') return <String, dynamic>{};
    return null;
  });
  addTearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_bridgeChannel, null);
  });
  await tester.pumpWidget(_wrap(state, const Scaffold(body: LibraryScreen(active: true))));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

final _own = <Object?, Object?>{
  'uri': 'content://media/external/audio/media/1',
  'name': '주일예배.m4a',
  'kind': 'audio',
  'origin': 'recording',
  'bytes': 1048576,
  'dateSeconds': 1700000000,
};
final _legacy = <Object?, Object?>{
  'uri': 'content://media/external/video/media/2',
  'name': '예전녹화.mp4',
  'kind': 'video',
  'origin': 'recording',
  'legacy': true,
  'external': true,
  'bytes': 2097152,
  'dateSeconds': 1600000000,
};
final _imported = <Object?, Object?>{
  'uri': 'content://com.android.externalstorage.documents/document/primary%3ADownload%2Fold.m4a',
  'name': '가져온녹음.m4a',
  'kind': 'audio',
  'origin': 'imported',
  'external': true,
  'bytes': 524288,
  'dateSeconds': 1500000000,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.200 보관함 예전 녹음·녹화', () {
    testWidgets('compact 새로고침 & 불러오기 buttons are present and wired', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final h = await _harness(_FakeBridge(recordings: [_own]));
      addTearDown(h.state.dispose);
      await _openLibrary(tester, h.state);

      final refresh = find.byKey(const ValueKey('library-saved-refresh'));
      final import = find.byKey(const ValueKey('library-saved-import'));
      expect(refresh, findsOneWidget);
      expect(import, findsOneWidget);
      expect(find.descendant(of: refresh, matching: find.text('새로고침')), findsOneWidget);
      expect(find.descendant(of: import, matching: find.text('불러오기')), findsOneWidget);
      expect(find.descendant(of: refresh, matching: find.byIcon(Icons.refresh_rounded)), findsOneWidget);

      final before = h.bridge.listCalls;
      await tester.ensureVisible(refresh);
      await tester.tap(refresh);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.bridge.listCalls, greaterThan(before));
      expect(find.text('저장 파일 1개를 새로고침했어요.'), findsOneWidget);

      await tester.tap(import);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.bridge.importCalls, 1);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('legacy banner shown only when permission is missing', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final h = await _harness(_FakeBridge(recordings: [_own], permission: false));
      addTearDown(h.state.dispose);
      await _openLibrary(tester, h.state);

      final banner = find.byKey(const ValueKey('library-legacy-permission-banner'));
      expect(banner, findsOneWidget);
      expect(find.text('예전 녹음·녹화 불러오기'), findsOneWidget);

      await tester.ensureVisible(banner);
      await tester.tap(banner);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.bridge.requestCalls, 1);
      expect(banner, findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('legacy banner hidden when permission is granted', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final h = await _harness(_FakeBridge(recordings: [_own, _legacy], permission: true));
      addTearDown(h.state.dispose);
      await _openLibrary(tester, h.state);
      expect(find.byKey(const ValueKey('library-legacy-permission-banner')), findsNothing);
      expect(find.text('예전 녹음·녹화 불러오기'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('legacy and imported items render; removing imported keeps original file', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final h = await _harness(_FakeBridge(recordings: [_own, _legacy, _imported]));
      addTearDown(h.state.dispose);
      await _openLibrary(tester, h.state);

      expect(find.text('예전녹화.mp4'), findsOneWidget);
      expect(find.text('가져온녹음.m4a'), findsOneWidget);
      expect(find.textContaining('불러온 파일'), findsOneWidget);

      // Imported entry: menu -> 삭제 asks to remove from the list only.
      final importedTile = find.ancestor(of: find.text('가져온녹음.m4a'), matching: find.byType(ListTile));
      final importedMenu = find.descendant(of: importedTile, matching: find.byType(PopupMenuButton<String>));
      await tester.ensureVisible(importedMenu);
      await tester.tap(importedMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제').last);
      await tester.pumpAndSettle();
      expect(find.text('목록에서 빼기'), findsOneWidget);
      expect(find.textContaining('원래 파일은 기기에 그대로 남아요.'), findsOneWidget);
      expect(find.textContaining('되돌릴 수 없어요'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();
      expect(h.bridge.deleted, [_imported['uri']]);
      expect(find.text('보관함 목록에서 뺐어요. 원래 파일은 그대로 있어요.'), findsOneWidget);

      // Legacy entry: the app never deletes a file from an earlier install.
      final legacyTile = find.ancestor(of: find.text('예전녹화.mp4'), matching: find.byType(ListTile));
      final legacyMenu = find.descendant(of: legacyTile, matching: find.byType(PopupMenuButton<String>));
      await tester.ensureVisible(legacyMenu);
      await tester.tap(legacyMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('앱에서 지우지 않아요'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();
      expect(h.bridge.deleted, [_imported['uri']]);
      expect(find.text('예전녹화.mp4'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('5.26.200 업데이트 안내', () {
    test('release notes entry present', () {
      expect(kCurrentReleaseVersion, '5.26.201');
      final notes = kWhatsNewNotes['5.26.200'];
      expect(notes, isNotNull);
      expect(notes!.join(' '), contains('보관함'));
      expect(notes.join(' '), contains('새로고침'));
      expect(notes.join(' '), contains('불러오기'));
    });

    testWidgets('shown once after updating from 5.26.199', (tester) async {
      SharedPreferences.setMockInitialValues({
        'logoson.phone_options_imported_v1': true,
        kWhatsNewSeenKey: '5.26.199',
      });
      final store = await LocalStore.open();
      final client = MockClient((_) async => http.Response('[]', 200));
      final s = AppState(
        store: store,
        api: ChurchApi(client: client),
        guideApi: ChurchGuideApi(client: client),
        playback: PlaybackController(store: store, enableVideoPlugin: false),
      );
      addTearDown(s.dispose);
      await tester.pumpWidget(LogosBoxApp(appState: s));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('whats-new-dialog')), findsOneWidget);
      expect(find.textContaining('업데이트 안내 · 5.26.201'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('whats-new-close')));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kWhatsNewSeenKey), '5.26.201');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
