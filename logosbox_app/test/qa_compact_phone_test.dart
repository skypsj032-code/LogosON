import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/screens/home_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/theme/logos_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (size, scale) in [(const Size(280, 640), 2.0), (const Size(640, 320), 1.5)]) {
    testWidgets('좁은 홈에서 예배안내까지 스크롤할 수 있다 ($scale배)', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      for (final name in [
        'com.church.logosbox/native_engine',
        'logoson/live-engine',
        'logoson/deep-link',
        'logoson/updater',
      ]) {
        messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
        addTearDown(() => messenger.setMockMethodCallHandler(MethodChannel(name), null));
      }
      SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
      final store = await LocalStore.open();
      final client = MockClient((_) async => http.Response('{}', 404));
      final state = AppState(
        store: store,
        api: ChurchApi(client: client),
        guideApi: ChurchGuideApi(client: client),
        playback: PlaybackController(store: store, enableVideoPlugin: false),
      );
      addTearDown(state.dispose);
      addTearDown(client.close);
      await tester.pumpWidget(AppStateScope(
        state: state,
        child: MaterialApp(
          theme: LogosTheme.build(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const Scaffold(body: HomeScreen()),
        ),
      ));
      await tester.pumpAndSettle();
      final guide = find.text('예배안내');
      await tester.scrollUntilVisible(guide, 220, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(guide.hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
