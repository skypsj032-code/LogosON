import 'dart:async';
import 'package:flutter/services.dart';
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
  List<VideoItem>? playlist,
}) async {
  final state = AppStateScope.of(context);
  final saved = isLive ? null : state.resumeFor(video);
  var effectiveStart = startAtMs ?? saved?.positionMs;
  if (!isLive && effectiveStart == null && state.capabilities.sdkInt >= 24) {
    try {
      effectiveStart = await const MethodChannel('com.church.logosbox/native_engine')
          .invokeMethod<int>('phoneResume', {
            'seq': video.seq, 'alternate': video.detailUrl, 'url': video.url, 'date': video.date,
          });
    } on PlatformException { effectiveStart = null; }
      on MissingPluginException { effectiveStart = null; }
    if (!context.mounted) return;
  }
  // Open route immediately so feedback feels instant while stream loads.
  final navigator = Navigator.of(context);
  // Full playback always has sound, even if a muted live preview is running.
  if (state.playback.isMuted) unawaited(state.playback.setMuted(false));
  final openFuture = state.playback.open(
    video,
    isLive: isLive,
    liveAudioSource: liveAudioSource,
    audioOnly: audioOnly,
    startAtMs: effectiveStart,
    playlist: playlist,
  );
  await navigator.push<void>(
    MaterialPageRoute<void>(
      builder: (_) => const PlayerScreen(),
    ),
  );
  await openFuture;
}

Future<void> openCurrentPlayerScreen(BuildContext context) async {
  final playback = AppStateScope.of(context).playback;
  if (playback.isMuted) unawaited(playback.setMuted(false));
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => const PlayerScreen(),
    ),
  );
}
