import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/church_api.dart';
import 'data/church_guide_api.dart';
import 'services/app_state.dart';
import 'services/bug_report_service.dart';
import 'services/local_store.dart';
import 'services/native_bridge.dart';
import 'services/playback_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const bridge = NativeBridge();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    // 5.26.208: keep recent sanitized errors for anonymous bug reports.
    ErrorRingBuffer.instance.add(details.exceptionAsString());
    unawaited(bridge.logError(details.exceptionAsString()));
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    ErrorRingBuffer.instance.add('$error');
    unawaited(bridge.logError('$error\n$stack'));
    return false;
  };
  final store = await LocalStore.open();
  final api = ChurchApi();
  final guideApi = ChurchGuideApi();
  final playback = PlaybackController(store: store);
  final appState = AppState(
    store: store,
    api: api,
    guideApi: guideApi,
    playback: playback,
    nativeBridge: bridge,
  );
  unawaited(appState.initCapabilities());
  // 5.26.191: record app boot + version in the exportable app log.
  unawaited(bridge.getAppVersion().then((v) => bridge.logInfo('FLUTTER_BOOT version=$v')));
  runApp(LogosBoxApp(appState: appState));
}
