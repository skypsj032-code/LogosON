import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/church_api.dart';
import 'data/church_guide_api.dart';
import 'services/app_state.dart';
import 'services/local_store.dart';
import 'services/playback_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await LocalStore.open();
  final api = ChurchApi();
  final guideApi = ChurchGuideApi();
  final playback = PlaybackController(store: store);
  final appState = AppState(
    store: store,
    api: api,
    guideApi: guideApi,
    playback: playback,
  );
  unawaited(appState.initCapabilities());
  runApp(LogosBoxApp(appState: appState));
}
