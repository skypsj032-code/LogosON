import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import '../services/playback_controller.dart';
import '../services/universal_preferences.dart';
import '../widgets/logos_motion.dart';
import '../app.dart' show logosonRouteObserver;
import 'player_screen.dart';

/// 5.26.193: route name used to detect / bring back the player after PiP.
const String playerRouteName = 'logoson/player';

Future<void> openPlaybackScreen(
  BuildContext context,
  VideoItem video, {
  bool isLive = false,
  LiveAudioSource? liveAudioSource,
  bool audioOnly = false,
  int? startAtMs,
  bool ignoreResume = false,
  List<VideoItem>? playlist,
}) async {
  final state = AppStateScope.of(context);
  final saved = (isLive || ignoreResume) ? null : state.resumeFor(video);
  final usableSaved = saved != null &&
          PlaybackController.shouldApplyResume(saved.positionMs, saved.durationMs)
      ? saved.positionMs
      : null;
  var effectiveStart = ignoreResume ? (startAtMs ?? 0) : (startAtMs ?? usableSaved);
  if (!isLive && !ignoreResume && effectiveStart == null && state.capabilities.sdkInt >= 24) {
    try {
      effectiveStart = await const MethodChannel('com.church.logosbox/native_engine')
          .invokeMethod<int>('phoneResume', {
            'seq': video.seq, 'alternate': video.detailUrl, 'url': video.url, 'date': video.date,
          });
    } on PlatformException { effectiveStart = null; }
      on MissingPluginException { effectiveStart = null; }
    if (!context.mounted) return;
  }
  // 5.26.218: the tapped card thumbnail travels to the player video area.
  if (!audioOnly && !isLive) {
    SharedThumbTransition.run(context, thumbnail: video.thumbnail);
  }
  // Open route immediately so feedback feels instant while stream loads.
  final navigator = Navigator.of(context, rootNavigator: true);
  // Full playback always has sound, even if a muted live preview is running.
  if (state.playback.isMuted) unawaited(state.playback.setMuted(false));
  final effectiveAudioOnly = audioOnly || (!isLive && UniversalPreferences.dataSaver.value);
  final openFuture = state.playback.open(
    video,
    isLive: isLive,
    liveAudioSource: liveAudioSource,
    audioOnly: effectiveAudioOnly,
    startAtMs: effectiveStart,
    playlist: playlist,
  );
  // 5.26.206: a second tap while the player is already open must not stack
  // another PlayerScreen; switch the running session instead.
  if (logosonRouteObserver.hasActivePlayer(navigator)) {
    if (!logosonRouteObserver.playerOnTop) {
      navigator.popUntil((route) =>
          route.settings.name == playerRouteName || route.isFirst);
    }
    await openFuture;
    return;
  }
  await navigator.push<void>(
    LogosSheetRoute<void>(
      settings: const RouteSettings(name: playerRouteName),
      builder: (_) => const PlayerScreen(),
    ),
  );
  await openFuture;
}

Future<void> openCurrentPlayerScreen(BuildContext context) async {
  final playback = AppStateScope.of(context).playback;
  if (playback.isMuted) unawaited(playback.setMuted(false));
  final navigator = Navigator.of(context, rootNavigator: true);
  if (logosonRouteObserver.hasActivePlayer(navigator)) {
    if (!logosonRouteObserver.playerOnTop) {
      navigator.popUntil((route) =>
          route.settings.name == playerRouteName || route.isFirst);
    }
    return;
  }
  await navigator.push<void>(
    LogosSheetRoute<void>(
      settings: const RouteSettings(name: playerRouteName),
      builder: (_) => const PlayerScreen(),
    ),
  );
}
