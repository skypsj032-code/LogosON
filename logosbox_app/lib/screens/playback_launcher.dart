import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import 'player_screen.dart';

Future<void> openPlaybackScreen(
  BuildContext context,
  VideoItem video, {
  bool isLive = false,
  LiveAudioSource? liveAudioSource,
  bool audioOnly = false,
  int? startAtMs,
}) async {
  final state = AppStateScope.of(context);
  final saved = isLive ? null : state.resumeFor(video);
  final effectiveStart = startAtMs ?? saved?.positionMs;
  // Open route immediately so feedback feels instant while stream loads.
  final navigator = Navigator.of(context);
  final openFuture = state.playback.open(
    video,
    isLive: isLive,
    liveAudioSource: liveAudioSource,
    audioOnly: audioOnly,
    startAtMs: effectiveStart,
  );
  await navigator.push<void>(
    MaterialPageRoute<void>(
      builder: (_) => const PlayerScreen(),
    ),
  );
  await openFuture;
}

Future<void> openCurrentPlayerScreen(BuildContext context) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => const PlayerScreen(),
    ),
  );
}
