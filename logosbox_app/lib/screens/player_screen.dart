import '../widgets/feature_settings_222.dart';
import '../widgets/logos_motion.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'phone_features.dart';
import 'playlists_screen.dart';
import 'timestamp_notes_screen.dart';
import 'media_tools.dart';
import 'scheduled_audio.dart';
import 'sermon_browser_screen.dart';
import 'sermon_review_screen.dart';
import 'stt_transcript_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/live_engine.dart';
import '../services/live_relay.dart';

import '../data/models.dart';
import '../data/sermon_filters.dart';
import '../data/sermon_classifier.dart';
import '../services/app_state.dart';
import '../services/playback_controller.dart';
import '../services/audio_preferences_209.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/video_preview_overlay.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/timestamp_sync_211.dart';
import '../services/auto_cast_bridge_211.dart';
import '../widgets/live_capture_control.dart';
import '../widgets/server_capture_card.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver {
  bool _showOverlay = true;
  bool _fullscreen = false;
  AppState? _observedState;
  PlaybackController? _observedPlayback;
  String? _lastSystemUiMode = 'all';
  // 5.26.202: swipe down (video or top header) closes the player to the mini player.
  double _dismissDy = 0;
  double _dismissDrag = 0;
  double _headerDrag = 0;

  void _closePlayer() {
    if (!mounted) return;
    unawaited(AppStateScope.of(context).refreshResumeMap());
    Navigator.of(context).maybePop();
  }

  /// 5.26.218: past 240dp the pull meets resistance (rubber band).
  double _resistDismiss218(double raw) {
    if (raw <= 0) return 0;
    if (raw <= 240) return raw;
    return 240 + (raw - 240) * 0.35;
  }

  void _onHeaderDragUpdate(DragUpdateDetails d) {
    if (_fullscreen || _locked) return;
    _headerDrag += d.delta.dy;
    final dy = _resistDismiss218(_headerDrag);
    if (dy != _dismissDy) setState(() => _dismissDy = dy);
  }

  void _onHeaderDragEnd(DragEndDetails d) {
    if (_fullscreen || _locked) return;
    final v = d.primaryVelocity ?? 0;
    final close = _headerDrag >= 56 || (v >= 700 && _headerDrag > 12);
    _headerDrag = 0;
    if (close) {
      _closePlayer();
    } else if (_dismissDy != 0) {
      setState(() => _dismissDy = 0);
    }
  }
  BoxFit _fullscreenFit = BoxFit.contain;
  double? _scrubMs;
  static const _channel = MethodChannel('com.church.logosbox/native_engine');
  bool _locked = false, _gestures = true, _left = false, _changedLight = false;
  int _jump = 0;
  int _jumpTotal = 0;
  DateTime? _lastJump;
  int _session = -1;
  double _zoom = 1, _pinchScale = 1;
  final _touches = <int,Offset>{};
  double? _pinchDistance;
  bool _pinching = false;
  // 5.26.186: double-tap ±10s side overlay and long-press 2.0x badge.
  int _seekFlashSide = 0;
  int _seekFlashSeq = 0;
  Timer? _seekFlashTimer;
  bool _boosting = false;
  double _tapDownX = 0;
  VoidCallback? _releaseSpeed;
  List<VideoItem> _fallbackVideos = const [];
  bool _loadingFallback = false;
  bool _fallbackAttempted = false;
  bool _relatedExpanded = false;

  void _endBoost() {
    _releaseSpeed?.call();
    _releaseSpeed = null;
  }

  void _lift(PointerEvent e) {
    _touches.remove(e.pointer);
    if (_touches.length < 2) _pinchDistance = null;
    if (_touches.isEmpty) _endBoost();
  }

  double _vertical = 0;
  bool _centerDrag = false;
  double _seekStart = 0, _seekDelta = 0;
  int _volumeRequest = 0;

  Future<void> _mediaVolume(double fraction, {bool start = false}) async {
    final request = ++_volumeRequest;
    try {
      final percent = await _channel.invokeMethod<int>('mediaVolume', {
        'start': start, 'fraction': fraction,
      });
      if (mounted && request == _volumeRequest && percent != null && !start) {
        _notice('미디어 음량 $percent%');
      }
    } on PlatformException {
      if (mounted && request == _volumeRequest) _notice('미디어 음량을 변경할 수 없어요.');
    } on MissingPluginException {
      return;
    }
  }
  String? _hint;
  Timer? _hide;
  Timer? _controls;
  Timer? _autoRecordTimer;
  int _autoRecordGen = -1;
  bool _controlsPlaying = false;

  Future<void> _orient(String mode) async {
    try {
      await _channel.invokeMethod<void>('playerOrientation', {'mode': mode});
    } on MissingPluginException {
      // Platforms without a rotation bridge use their current viewport.
    } on PlatformException {
      // Resizable and multi-window hosts may refuse orientation changes.
    }
  }

  void _syncFullscreenSystemUi({bool force = false}) {
    final inPip = _observedState?.inPip ?? false;
    final hasSession = _observedPlayback?.hasSession ?? false;
    final isPlaying = _observedPlayback?.isPlaying ?? false;

    final String nextMode;
    if (!_fullscreen || inPip || !hasSession) {
      nextMode = 'all';
    } else if (!_locked && (_showOverlay || !isPlaying)) {
      nextMode = 'top';
    } else {
      nextMode = 'immersive';
    }
    if (!force && _lastSystemUiMode == nextMode) return;
    _lastSystemUiMode = nextMode;
    switch (nextMode) {
      case 'all':
        unawaited(SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual,
          overlays: SystemUiOverlay.values,
        ));
      case 'top':
        unawaited(SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual,
          overlays: const [SystemUiOverlay.top],
        ));
      case 'immersive':
        unawaited(SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
        ));
    }
  }

  void _onPlaybackChanged() {
    if (!mounted) return;
    final playback = _observedPlayback;
    if (playback == null) return;
    var needsRebuild = false;
    if (_controlsPlaying != playback.isPlaying) {
      _controlsPlaying = playback.isPlaying;
      if (!_locked && !_controlsPlaying && !_showOverlay) {
        _showOverlay = true;
        needsRebuild = true;
      }
      _resetTimer();
    }
    if (!playback.hasSession && _fullscreen) {
      _fullscreen = false;
      _locked = false;
      needsRebuild = true;
      unawaited(_orient('inline'));
    }
    if (needsRebuild) setState(() {});
    _syncFullscreenSystemUi();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _fullscreen) {
      _syncFullscreenSystemUi(force: true);
    }
  }

  void _resetTimer() {
    _controls?.cancel();
    if (_locked || !_showOverlay || !_controlsPlaying || _scrubMs != null) return;
    _controls = Timer(const Duration(seconds: 3), () {
      if (mounted && _controlsPlaying && _scrubMs == null) {
        setState(() => _showOverlay = false);
        _syncFullscreenSystemUi();
      }
    });
  }

  void _toggleFullscreenFit() {
    final next = _fullscreenFit == BoxFit.contain ? BoxFit.cover : BoxFit.contain;
    setState(() {
      _fullscreenFit = next;
      _zoom = 1;
    });
    _notice(next == BoxFit.cover ? '화면 채우기 · 가장자리 잘림' : '화면에 맞추기');
  }

  void _setFull(bool full) {
    _endBoost();
    _touches.clear();
    _zoom = 1;
    if (!full && _changedLight) unawaited(_light(null));
    setState(() {
      _fullscreen = full;
      _locked = false;
      _showOverlay = true;
      _scrubMs = null;
    });
    _resetTimer();
    _syncFullscreenSystemUi();
    unawaited(_orient(full ? 'full' : 'inline'));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    final playback = state.playback;
    _observedState = state;
    if (_observedPlayback != playback) {
      _observedPlayback?.removeListener(_onPlaybackChanged);
      _observedPlayback = playback;
      _observedPlayback?.addListener(_onPlaybackChanged);
    }
    // Opening the full player from a muted home preview restores sound.
    if (playback.isMuted) unawaited(playback.setMuted(false));
    if (_session != playback.playbackGeneration) {
      _session = playback.playbackGeneration;
      _zoom = 1;
      _lastJump = null;
      _releaseSpeed = null;
      _boosting = false;
      _relatedExpanded = false;
    }
    _ensureFallbackVideos(state);
    if (_controlsPlaying != playback.isPlaying) {
      _controlsPlaying = playback.isPlaying;
      if (!_locked) _showOverlay = true;
      _resetTimer();
    }
    if (playback.errorMessage != null && !_locked) _showOverlay = true;
    if (!playback.hasSession && _fullscreen) {
      _fullscreen = false;
      _locked = false;
      unawaited(_orient('inline'));
    }
    _syncFullscreenSystemUi();
    _maybeScheduleAutoRecord(state);
  }

  void _ensureFallbackVideos(AppState state) {
    if (_fallbackAttempted || _loadingFallback) return;
    _fallbackAttempted = true;
    _loadingFallback = true;
    unawaited(
      state.api.fetchHomeFeed().then((feed) {
        if (!mounted) return;
        final items = <VideoItem>[
          for (final section in feed.sections) ...section.videos,
        ];
        state.playback.setFallbackPlaylist(items);
        setState(() {
          _fallbackVideos = items;
          _loadingFallback = false;
        });
      }).catchError((_) {
        if (!mounted) return;
        setState(() => _loadingFallback = false);
      }),
    );
  }

  /// Keeps the controller's fallback playlist aligned with the related list so
  /// `nextVideo` is populated even without an explicit playlist, including
  /// after autoplay advances to the next video.
  void _syncFallbackPlaylist(
    PlaybackController playback,
    VideoItem current,
    List<VideoItem> related,
  ) {
    if (playback.isLive || related.isEmpty) return;
    final items = <VideoItem>[current, ...related];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = AppStateScope.of(context).playback;
      if (p.isLive || p.currentVideo?.url != current.url) return;
      p.setFallbackPlaylist(items);
    });
  }

  List<VideoItem> _buildRelatedVideos(VideoItem current, List<VideoItem> playlist) {
    final seenKeys = <String>{current.resumeKey};
    final seenUrls = <String>{if (current.url.isNotEmpty) current.url};
    final result = <VideoItem>[];

    // Separate Chinese and sign-language audiences so a sign-language sermon
    // never mixes Chinese sermons into `관련 영상` (and autoplay).
    final currentChinese = SermonFilters.isChineseSermon(current);
    final currentSign = SermonFilters.isSignLanguageSermon(current);
    void addIfNew(VideoItem item) {
      if (item.url.isEmpty) return;
      if (!SermonClassifier.canFollow(current, item)) return;
      if (!currentChinese && SermonFilters.isChineseSermon(item)) return;
      if (!currentSign && SermonFilters.isSignLanguageSermon(item)) return;
      if (seenKeys.contains(item.resumeKey) || seenUrls.contains(item.url)) return;
      seenKeys.add(item.resumeKey);
      seenUrls.add(item.url);
      result.add(item);
    }

    for (final item in playlist) {
      addIfNew(item);
    }
    if (current.category.isNotEmpty || current.date.isNotEmpty) {
      for (final item in _fallbackVideos) {
        final sameCat = current.category.isNotEmpty && item.category == current.category;
        final sameDate = current.date.isNotEmpty && item.date == current.date;
        if (sameCat || sameDate) addIfNew(item);
      }
    }
    for (final item in _fallbackVideos) {
      addIfNew(item);
    }
    return result.take(18).toList(growable: false);
  }

  Color _ambientPanelColor(BuildContext context, VideoItem video, LogosColors c, bool enabled) {
    if (!enabled) return c.canvas;
    const palette = <Color>[
      Color(0xFF9E2A3B),
      Color(0xFF8C5A2B),
      Color(0xFF3E6B5C),
      Color(0xFF3B5278),
      Color(0xFF6B4C7A),
      Color(0xFF7A5638),
    ];
    final key = '${video.category}|${video.thumbnail}|${video.title}';
    final Color tint;
    if (video.category.contains('찬양') || video.title.contains('찬양')) {
      tint = palette[3];
    } else if (video.category.contains('예배') || video.title.contains('주일')) {
      tint = palette[0];
    } else if (video.category.contains('기도') || video.title.contains('기도')) {
      tint = palette[4];
    } else {
      var hash = 0;
      for (final code in key.codeUnits) {
        hash = (hash * 31 + code) & 0x7fffffff;
      }
      tint = palette[hash % palette.length];
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Color.lerp(c.canvas, tint, isDark ? 0.24 : 0.14) ?? c.canvas;
  }

  Widget _buildRelatedSection(
    BuildContext context,
    AppState state,
    LogosColors c,
    VideoItem current,
  ) {
    final playback = state.playback;
    final related = _buildRelatedVideos(current, playback.playlist);
    _syncFallbackPlaylist(playback, current, related);
    if (related.isEmpty && !_loadingFallback) return const SizedBox.shrink();

    final visibleCount = _relatedExpanded ? related.length : related.length.clamp(0, 6);
    final visible = related.take(visibleCount).toList(growable: false);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Padding(
          padding: const EdgeInsets.only(top: 14),
          child: SanctuaryCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.start,
                  spacing: 8,
                  overflowSpacing: 4,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '관련 영상',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                        if (related.isNotEmpty)
                          Text(
                            '${related.length}편',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: c.tertiary,
                            ),
                          ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '자동 재생',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: c.secondary,
                          ),
                        ),
                        Semantics(
                          label: '관련 영상 자동 재생',
                          child: Switch.adaptive(
                            key: const ValueKey('related-autoplay-switch'),
                            value: playback.autoPlayNext,
                            onChanged: (v) => unawaited(playback.setAutoPlayNext(v)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (playback.playlist.length > 1)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Tooltip(
                          message: playback.playlistShuffled ? '셔플 끄기' : '셔플 재생',
                          child: InkWell(
                            key: const ValueKey('player-shuffle-toggle'),
                            borderRadius: BorderRadius.circular(16),
                            onTap: () =>
                                playback.setPlaylistShuffled(!playback.playlistShuffled),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                              child: Icon(
                                Icons.shuffle_rounded,
                                size: 20,
                                color: playback.playlistShuffled ? c.accent : c.tertiary,
                              ),
                            ),
                          ),
                        ),
                        Text(
                          playback.playlistShuffled ? '셔플 켜짐' : '셔플 재생',
                          style: TextStyle(fontSize: 12.5, color: c.secondary),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                if (related.isEmpty && _loadingFallback)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      children: [
                        const LinearProgressIndicator(),
                        const SizedBox(height: 8),
                        Text(
                          '관련 영상을 불러오는 중…',
                          style: TextStyle(fontSize: 12.5, color: c.secondary),
                        ),
                      ],
                    ),
                  )
                else ...[
                  for (var i = 0; i < visible.length; i++) ...[
                    if (i > 0) Divider(height: 16, color: c.separator),
                    _buildRelatedRow(context, state, c, visible[i], related),
                  ],
                  const SizedBox(height: 12),
                  if (related.length > 6 && !_relatedExpanded)
                    OutlinedButton(
                      onPressed: () => setState(() => _relatedExpanded = true),
                      child: const Text('관련 영상 더 보기'),
                    )
                  else
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SermonBrowserScreen(),
                        ),
                      ),
                      child: const Text('설교 다시보기 열기'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRelatedRow(
    BuildContext context,
    AppState state,
    LogosColors c,
    VideoItem item,
    List<VideoItem> relatedList,
  ) {
    final playback = state.playback;
    final resume = state.resumeFor(item);
    final hasResume = resume != null &&
        PlaybackController.shouldApplyResume(resume.positionMs, resume.durationMs);
    final isChinese = SermonFilters.isChineseSermon(item);
    final isSign = SermonFilters.isSignLanguageSermon(item);

    return LongPressVideoPreview(
                                          inlineBelow: true,
      source: PreviewSource.video(
        title: item.title,
        url: item.url,
        thumbnail: item.thumbnail,
      ),
      child: InkWell(
      onTap: () {
        setState(() => _relatedExpanded = false);
        unawaited(
          playback.open(
            item,
            audioOnly: playback.audioOnly,
            startAtMs: hasResume ? resume.positionMs : null,
            playlist: relatedList,
          ),
        );
      },
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 96,
                height: 54,
                child: item.thumbnail.isNotEmpty
                    ? Image.network(
                        item.thumbnail,
                        cacheWidth: 240,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: c.surfaceMuted,
                          child: Icon(Icons.play_circle_outline_rounded, color: c.tertiary),
                        ),
                      )
                    : ColoredBox(
                        color: c.surfaceMuted,
                        child: Icon(Icons.play_circle_outline_rounded, color: c.tertiary),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (isChinese || isSign)
                        Container(
                          key: ValueKey(isChinese ? 'related-chinese-tag' : 'related-sign-tag'),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: c.surfaceMuted,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isChinese ? '중국어' : '수어',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: c.ink,
                            ),
                          ),
                        ),
                      if (hasResume)
                        Text(
                          '이어보기 ${formatDurationMs(resume.positionMs)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: c.accent,
                          ),
                        ),
                      if (item.date.isNotEmpty || item.category.isNotEmpty)
                        Text(
                          [
                            if (item.date.isNotEmpty) item.date,
                            if (item.category.isNotEmpty) item.category,
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.secondary),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  void _maybeScheduleAutoRecord(AppState state) {
    final playback = state.playback;
    final gen = playback.playbackGeneration;
    if (_autoRecordGen == gen) return;
    final kind = state.playbackSettings.liveAutoRecord;
    if (state.capabilities.sdkInt < 29 ||
        !playback.isLive ||
        playback.liveAudioSource != LiveAudioSource.church ||
        !playback.isPlaying ||
        (kind != 'audio' && kind != 'video') ||
        LiveRelay.isHiddenVideo(playback.currentVideo)) {
      return;
    }
    _autoRecordGen = gen;
    _autoRecordTimer?.cancel();
    _autoRecordTimer = Timer(const Duration(milliseconds: 1700), () async {
      if (!mounted ||
          playback.playbackGeneration != gen ||
          !playback.isLive ||
          playback.liveAudioSource != LiveAudioSource.church) {
        return;
      }
      try {
        final reply = await _channel.invokeMethod<String>('liveCaptureCommand', {
          'source': LiveAudioSource.church.name,
          'command': 'start',
          'kind': kind,
          'minutes': 60,
        });
        if (!mounted || playback.playbackGeneration != gen) return;
        if (reply == 'starting' || reply == 'audio' || reply == 'video') {
          _notice(kind == 'video' ? '라이브 자동 녹화 시작' : '라이브 자동 녹음 시작');
        }
      } on PlatformException {
        // Auto-record is best effort.
      } on MissingPluginException {
        // Android only.
      }
    });
  }

  Widget _buildBottomControlBar({
    required LogosColors c,
    required PlaybackController playback,
    required int displayPosMs,
    required int durMs,
    required bool seekable,
    required bool overlay,
  }) {
    final posText = Text(
      playback.isLive ? 'LIVE' : formatDurationMs(displayPosMs),
      maxLines: 1,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
    );
    final durText = Text(
      durMs > 0 ? formatDurationMs(durMs) : '–:––',
      maxLines: 1,
      style: TextStyle(
        fontSize: 12,
        color: Colors.white.withValues(alpha: 0.85),
      ),
    );
    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      ),
      child: Slider(
        value: durMs > 0 ? displayPosMs.toDouble() : 0.0,
        max: durMs > 0 ? durMs.toDouble() : 1,
        activeColor: c.liveDot,
        inactiveColor: Colors.white.withValues(alpha: 0.25),
        onChanged: seekable ? (val) => setState(() => _scrubMs = val) : null,
        onChangeEnd: seekable
            ? (val) async {
                setState(() => _scrubMs = null);
                _resetTimer();
                await playback.seekTo(
                  Duration(milliseconds: val.round()),
                );
              }
            : null,
      ),
    );
    final fullscreenButton = IconButton(
      onPressed: () => _setFull(!_fullscreen),
      tooltip: _fullscreen ? '기본 화면' : '전체화면',
      constraints: const BoxConstraints(
        minWidth: 48,
        minHeight: 48,
      ),
      padding: EdgeInsets.zero,
      icon: Icon(
        _fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
        color: Colors.white,
        size: 22,
      ),
    );
    return Container(
      key: const ValueKey('player-bottom-controls'),
      constraints: const BoxConstraints(minHeight: 44),
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: overlay ? 4 : 2),
      decoration: overlay
          ? BoxDecoration(
              color: c.overlay.withValues(alpha: 0.64),
              borderRadius: BorderRadius.circular(LogosGeometry.buttonRadius),
            )
          : const BoxDecoration(color: Colors.black),
      child: LayoutBuilder(
        builder: (ctx, constraints) {
          final scale = MediaQuery.textScalerOf(ctx).scale(14) / 14;
          final stacked = !playback.isLive && (constraints.maxWidth < 380 && scale >= 1.35);
          if (stacked) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: 36, child: slider),
                Row(
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: posText,
                      ),
                    ),
                    const Spacer(),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: durText,
                      ),
                    ),
                    const SizedBox(width: 4),
                    fullscreenButton,
                  ],
                ),
              ],
            );
          }
          return Row(
            children: [
              posText,
              if (!playback.isLive) ...[
                Expanded(child: slider),
                durText,
              ] else
                const Spacer(),
              fullscreenButton,
            ],
          );
        },
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_orient('inline'));
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _gestures = p.getBool('videoGestures') ?? true);
    });
  }

  void _notice(String value) {
    if (!mounted) return;
    setState(() => _hint = value);
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _hint = null);
    });
  }

  Future<void> _light(double? step) async {
    try {
      _changedLight = step != null;
      final value = await _channel.invokeMethod<int>('videoBrightness', {'step': step});
      if (value != null && mounted) _notice('밝기 $value%');
    } on PlatformException { _notice('밝기를 조절하지 못했어요.'); }
      on MissingPluginException { return; }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _observedPlayback?.removeListener(_onPlaybackChanged);
    _observedPlayback = null;
    _observedState = null;
    _controls?.cancel();
    _hide?.cancel();
    _autoRecordTimer?.cancel();
    _seekFlashTimer?.cancel();
    _endBoost();
    // 5.26.206: restore the window brightness changed by the swipe gesture.
    if (_changedLight) {
      _changedLight = false;
      unawaited(_light(null));
    }
    unawaited(SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    ));
    unawaited(_orient('leave'));
    super.dispose();
  }

  static const _speeds = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  Future<void> _openExternally(
    String rawUrl, {
    String fallbackUrl = '',
    String title = '',
  }) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    final playback = AppStateScope.of(context).playback;
    final ctrl = playback.controller;
    final wasPlaying = ctrl?.value.isPlaying == true;
    if (wasPlaying) await ctrl?.pause();
    if (!mounted || playback.controller != ctrl) return;
    if (uri.scheme == 'content') {
      await openSavedExternally(context, uri, title: title.isEmpty ? null : title);
      return;
    }
    Future<bool> tryOpen(Uri target) async {
      try {
        if (await launchUrl(target, mode: LaunchMode.externalApplication)) return true;
      } on PlatformException {
        // Fall through to platformDefault.
      }
      try {
        return await launchUrl(target, mode: LaunchMode.platformDefault);
      } on PlatformException {
        return false;
      }
    }
    if (await tryOpen(uri)) return;
    final alt = fallbackUrl.isNotEmpty && fallbackUrl != rawUrl ? Uri.tryParse(fallbackUrl) : null;
    if (alt != null && await tryOpen(alt)) return;
    if (!mounted || playback.controller != ctrl) return;
    if (wasPlaying) await ctrl?.play();
    _notice('외부 앱을 열 수 없어요.');
  }

  Widget _activeToolChip({
    required Key key,
    required IconData icon,
    required String label,
    required String deleteTooltip,
    required VoidCallback onDelete,
  }) {
    final c = context.logos;
    return Container(
      key: key,
      decoration: BoxDecoration(
        color: c.softRed,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.softAccentBorder),
      ),
      padding: const EdgeInsets.only(left: 10, right: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: c.accent),
          const SizedBox(width: 6),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: deleteTooltip,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            padding: EdgeInsets.zero,
            icon: Icon(Icons.close_rounded, size: 18, color: c.accent),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }

  Widget _actionPill({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool primary = false,
    bool active = false,
    bool compact = false,
    String? semanticsLabel,
  }) {
    final c = context.logos;
    final pillPadding = EdgeInsets.symmetric(horizontal: compact ? 10 : 14);
    final button = primary
        ? FilledButton.icon(
            key: key,
            onPressed: onPressed,
            icon: Icon(icon, size: 18),
            label: Text(label),
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: pillPadding,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LogosButton.radius),
              ),
              textStyle: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          )
        : FilledButton.tonalIcon(
            key: key,
            onPressed: onPressed,
            icon: Icon(icon, size: 18),
            label: Text(label),
            style: FilledButton.styleFrom(
              backgroundColor: active ? c.softRed : c.buttonFill,
              foregroundColor: active ? c.accent : c.ink,
              side: c.buttonSide(selected: active),
              minimumSize: const Size(48, 48),
              padding: pillPadding,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LogosButton.radius),
              ),
              elevation: 0,
              textStyle: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
    if (semanticsLabel == null) return button;
    return Semantics(button: true, label: semanticsLabel, child: button);
  }

  /// 5.26.182: one 1-row horizontal pill action bar under the title.
  Widget _buildActionBar(
    AppState state,
    PlaybackController playback,
    VideoItem video,
    bool ready,
  ) {
    final compact = playback.isLive;
    final pills = <Widget>[
      _actionPill(
        key: const ValueKey('player-mode-button'),
        primary: true,
        compact: compact,
        icon: playback.audioOnly ? Icons.videocam_rounded : Icons.headphones_rounded,
        label: playback.audioOnly ? '영상 보기' : '듣기 모드',
        onPressed: playback.toggleAudioOnly,
      ),
      if (!playback.isLive)
        _actionPill(
          key: const ValueKey('player-save-button'),
          icon: Icons.download_rounded,
          label: '저장',
          onPressed: () => _showSaveSheet(state, video),
        ),
      if (!playback.isLive)
        Builder(builder: (_) {
          final count = state.bookmarksFor(video).length;
          return _actionPill(
            key: const ValueKey('player-bookmark-button'),
            icon: count > 0 ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
            label: count > 0 ? '북마크 · $count' : '북마크',
            active: count > 0,
            onPressed: () => _showBookmarkSheet(state, video),
          );
        }),
      if (!playback.isLive)
        _actionPill(
          key: const ValueKey('player-speed-button'),
          icon: Icons.speed_rounded,
          label: '배속 · ${_speedLabel(playback.speed)}',
          active: (playback.speed - 1.0).abs() >= 0.05,
          semanticsLabel: '재생 속도, ${_speedLabel(playback.speed)}',
          onPressed: _showSpeedSheet,
        ),
      // 5.26.209: live 화질 is on the top app bar only.
      if (ready && !playback.audioOnly && !playback.isLive)
        _actionPill(
          key: const ValueKey('quality-panel-button'),
          compact: compact,
          icon: Icons.high_quality_rounded,
          label: _qualityLabel(playback.qualityHeight),
          semanticsLabel: '화질 설정, ${_qualityLabel(playback.qualityHeight)}',
          onPressed: _showQualitySheet,
        ),
      _actionPill(
        key: const ValueKey('player-more-button'),
        compact: compact,
        icon: Icons.more_horiz_rounded,
        label: '재생 도구',
        semanticsLabel: '재생 도구',
        onPressed: () => _tools(state),
      ),
    ];
    if (playback.isLive) {
      // 5.26.191: live has only 듣기 모드 · 재생 도구; lay them out in a
      // Wrap so 재생 도구 is never clipped or scrolled off at 360dp.
      // 5.26.209: 화질 moved to the top app bar.
      return SizedBox(
        key: const ValueKey('player-action-bar'),
        width: double.infinity,
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [for (final pill in pills) if (pill.key != const ValueKey('quality-panel-button')) pill],
        ),
      );
    }
    // 5.26.209: fixed 5-column bar (icon above, short label below). No horizontal scroll.
    final repeat = playback.repeatMode;
    return SizedBox(
      key: const ValueKey('player-action-bar'),
      width: double.infinity,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _gridAction(
            key: const ValueKey('player-mode-button'),
            icon: playback.audioOnly ? Icons.videocam_rounded : Icons.headphones_rounded,
            label: playback.audioOnly ? '영상' : '듣기',
            semanticsLabel: playback.audioOnly ? '영상 보기' : '듣기 모드',
            onPressed: playback.toggleAudioOnly,
          ),
          _gridAction(
            key: const ValueKey('player-repeat-button'),
            icon: repeat == QueueRepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
            label: '반복',
            semanticsLabel: '반복, ${repeat.label}',
            active: repeat != QueueRepeatMode.off,
            badge: repeat == QueueRepeatMode.one ? '1' : repeat == QueueRepeatMode.all ? '전체' : null,
            onPressed: () async {
              await playback.cycleRepeatMode();
              if (mounted) _notice(playback.repeatMode.label);
            },
          ),
          _gridAction(
            key: const ValueKey('player-queue-button'),
            icon: Icons.playlist_add_rounded,
            label: '담기',
            semanticsLabel: '재생목록에 담기',
            onPressed: () => unawaited(showAddToPlaylistSheet(context, video)),
          ),
          _gridAction(
            key: const ValueKey('player-save-button'),
            icon: Icons.download_rounded,
            label: '저장',
            onPressed: () => _showSaveSheet(state, video),
          ),
          _gridAction(
            key: const ValueKey('player-more-button'),
            icon: Icons.more_horiz_rounded,
            label: '더보기',
            semanticsLabel: '더보기, 재생 도구',
            onPressed: () => _tools(state),
          ),
        ],
      ),
    );
  }

  /// 5.26.209: one of the five equal columns under the video.
  Widget _gridAction({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    String? semanticsLabel,
    bool active = false,
    String? badge,
  }) {
    final c = context.logos;
    final color = active ? c.accent : c.ink;
    return Expanded(
      child: Semantics(
        button: true,
        label: semanticsLabel ?? label,
        excludeSemantics: true,
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44,
                    height: 32,
                    decoration: BoxDecoration(
                      color: active ? c.accent.withValues(alpha: 0.14) : c.surfaceMuted,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        Icon(icon, size: 22, color: color),
                        if (badge != null)
                          Positioned(
                            right: -4,
                            top: -6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: c.accent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                badge,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Unified save sheet: 영상 받기 · 음성 받기 · 오프라인 백그라운드 저장.
  Future<void> _showSaveSheet(AppState state, VideoItem video) async {
    final c = context.logos;
    _controls?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('player-save-sheet'),
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Text(
                  '저장',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                ),
              ),
              ListTile(
                key: const ValueKey('save-video'),
                minTileHeight: 48,
                leading: const Icon(Icons.download_rounded),
                title: const Text('영상 받기'),
                onTap: () {
                  Navigator.pop(sheet);
                  queueDirectDownload(context, video, audio: false);
                },
              ),
              ListTile(
                key: const ValueKey('save-audio'),
                minTileHeight: 48,
                leading: const Icon(Icons.audiotrack_rounded),
                title: const Text('음성 받기'),
                onTap: () {
                  Navigator.pop(sheet);
                  queueDirectDownload(context, video, audio: true);
                },
              ),
              if (state.capabilities.sdkInt >= 24)
                ListTile(
                  key: const ValueKey('save-background'),
                  minTileHeight: 48,
                  leading: const Icon(Icons.cloud_download_outlined),
                  title: const Text('백그라운드 저장'),
                  subtitle: const Text('화면을 닫아도 계속 받아요'),
                  onTap: () {
                    Navigator.pop(sheet);
                    queueMedia(context, video);
                  },
                ),
              if (state.capabilities.sdkInt >= 29)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: OfflineButton(
                    key: ValueKey(video.url),
                    url: video.url,
                    title: video.title,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted) _resetTimer();
  }


  String _speedLabel(double speed) {
    final whole = (speed - speed.roundToDouble()).abs() < 0.001;
    final oneDecimal = ((speed * 10).roundToDouble() - speed * 10).abs() < 0.001;
    return '${speed.toStringAsFixed(whole || oneDecimal ? 1 : 2)}x';
  }

  /// 5.26.215: "지금 재생 대기열" sheet with drag reorder, jump, remove & shuffle.
  Future<void> _showPlaybackQueueSheet(AppState state) async {
    final playback = state.playback;
    _controls?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: AnimatedBuilder(
          animation: playback,
          builder: (ctx, _) {
            final c = ctx.logos;
            final queue = playback.activeQueue;
            final activeIdx = playback.activeQueueIndex;
            return ConstrainedBox(
              key: const ValueKey('player-queue-sheet'),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.72),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const LogosSheetDragHandle(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
                    child: OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      overflowAlignment: OverflowBarAlignment.start,
                      spacing: 8,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            '지금 재생 대기열 (${queue.length}곡)',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (queue.length > 1)
                              SanctuaryFilterChip(
                                key: const ValueKey('queue-shuffle-toggle'),
                                label: '셔플',
                                selected: playback.playlistShuffled,
                                onTap: () => playback.setPlaylistShuffled(!playback.playlistShuffled),
                              ),
                            IconButton(
                              key: const ValueKey('queue-sheet-close'),
                              tooltip: '닫기',
                              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                              onPressed: () => Navigator.pop(sheet),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (queue.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '대기열이 비어 있어요.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.secondary),
                      ),
                    )
                  else
                    Flexible(
                      child: ReorderableListView.builder(
                        shrinkWrap: true,
                        buildDefaultDragHandles: false,
                        itemCount: queue.length,
                        onReorderItem: (oldIndex, newIndex) =>
                            playback.reorderQueue(oldIndex, newIndex),
                        itemBuilder: (_, idx) {
                          final item = queue[idx];
                          final playing = idx == activeIdx;
                          return Material(
                            key: ValueKey('queue-row-${item.url}-$idx'),
                            color: playing ? c.softRed.withValues(alpha: 0.45) : Colors.transparent,
                            child: ListTile(
                              minTileHeight: 52,
                              contentPadding: const EdgeInsets.only(left: 8, right: 6),
                              leading: ReorderableDragStartListener(
                                index: idx,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                  child: Icon(Icons.drag_handle_rounded, color: c.tertiary),
                                ),
                              ),
                              title: Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: playing ? FontWeight.w800 : FontWeight.w600,
                                  color: playing ? c.accent : c.ink,
                                ),
                              ),
                              subtitle: playing
                                  ? Text('재생 중', style: TextStyle(fontSize: 12, color: c.accent))
                                  : (item.date.isNotEmpty
                                      ? Text(item.date, style: TextStyle(fontSize: 12, color: c.secondary))
                                      : null),
                              trailing: playing
                                  ? Icon(Icons.equalizer_rounded, color: c.accent, size: 20)
                                  : IconButton(
                                      key: ValueKey('queue-remove-$idx'),
                                      tooltip: '대기열에서 빼기',
                                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                      icon: Icon(Icons.close_rounded, size: 19, color: c.secondary),
                                      onPressed: () => playback.removeFromQueue(idx),
                                    ),
                              onTap: playing
                                  ? null
                                  : () {
                                      Navigator.pop(sheet);
                                      unawaited(playback.jumpToQueueIndex(idx));
                                    },
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (mounted) _resetTimer();
  }

  /// 5.26.183: quick playback speed sheet (synced with 더보기 배속).
  Future<void> _showSpeedSheet() async {
    final playback = AppStateScope.of(context).playback;
    final c = context.logos;
    _controls?.cancel();
    final current = playback.speed;
    final choice = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('player-speed-sheet'),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                child: Text(
                  '재생 속도',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final sp in _speeds)
                    Builder(builder: (_) {
                      final selected = (sp - current).abs() < 0.05;
                      return SanctuaryFilterChip(
                        key: ValueKey('speed-option-$sp'),
                        label: sp == 1.0 ? '1.0x(기본)' : _speedLabel(sp),
                        selected: selected,
                        onTap: () => Navigator.pop(sheet, sp),
                      );
                    }),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (choice != null && mounted) {
      unawaited(HapticFeedback.selectionClick());
      await playback.setSpeed(choice);
      if (mounted) _notice('재생 속도 ${_speedLabel(choice)}');
    }
    if (mounted) _resetTimer();
  }

  /// 5.26.183: sermon bookmark & memo sheet for the current video.
  Future<void> _showBookmarkSheet(AppState state, VideoItem video) async {
    final playback = state.playback;
    final c = context.logos;
    _controls?.cancel();
    final memoCtrl = TextEditingController();
    int? jumpToMs = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        builder: (sheet) => StatefulBuilder(
          builder: (sheetContext, refresh) {
            final items = state.bookmarksFor(video);
            Future<void> saveNow() async {
              final memo = memoCtrl.text;
              unawaited(HapticFeedback.selectionClick());
              await state.addBookmark(
                video,
                positionMs: playback.position.inMilliseconds,
                memo: memo,
                audioOnly: playback.audioOnly,
              );
              memoCtrl.clear();
              if (sheetContext.mounted) refresh(() {});
            }

            Future<void> editMemo(SermonBookmark item) async {
              final ctrl = TextEditingController(text: item.memo);
              final next = await showDialog<String>(
                context: sheetContext,
                builder: (d) => AlertDialog(
                  title: Text('메모 수정 · ${formatDurationMs(item.positionMs)}'),
                  content: TextField(textInputAction: TextInputAction.done, 
                    key: const ValueKey('bookmark-edit-field'),
                    controller: ctrl,
                    maxLength: 60,
                    autofocus: true,
                    decoration: const InputDecoration(hintText: '은혜받은 구절이나 메모 (선택)'),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
                    FilledButton(onPressed: () => Navigator.pop(d, ctrl.text), child: const Text('저장')),
                  ],
                ),
              );
              if (next == null) return;
              await state.updateBookmarkMemo(item.id, next);
              if (sheetContext.mounted) refresh(() {});
            }

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
                child: SingleChildScrollView(
                  key: const ValueKey('player-bookmark-sheet'),
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 4, 4, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '설교 북마크·메모',
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('bookmark-sheet-close'),
                              tooltip: '닫기',
                              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                              onPressed: () => Navigator.pop(sheet),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                      ),
                      TextField(
                        key: const ValueKey('bookmark-memo-field'),
                        controller: memoCtrl,
                        maxLength: 60,
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(
                          hintText: '은혜받은 구절이나 메모 (선택)',
                          counterText: '',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      AnimatedBuilder(
                        animation: playback,
                        builder: (_, _) => FilledButton.icon(
                        key: const ValueKey('bookmark-save-now'),
                        onPressed: saveNow,
                        icon: const Icon(Icons.add_rounded),
                        label: Text(
                          '현재 시점 저장 (${formatDurationMs(playback.position.inMilliseconds)})',
                        ),
                        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                          child: Text(
                            '듣다가 기억하고 싶은 시점을 눌러 남겨 보세요.',
                            style: TextStyle(fontSize: 13.5, color: c.secondary),
                          ),
                        )
                      else
                        for (final item in items)
                          Builder(builder: (itemCtx) {
                            final compactRow = MediaQuery.sizeOf(itemCtx).width < 360 &&
                                MediaQuery.textScalerOf(itemCtx).scale(14) / 14 >= 1.4;
                            final timePill = Container(
                              constraints: const BoxConstraints(minWidth: 56, minHeight: 32),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: c.surfaceMuted,
                                borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
                              ),
                              child: Center(
                                widthFactor: 1,
                                heightFactor: 1,
                                child: Text(
                                  formatDurationMs(item.positionMs),
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.ink),
                                ),
                              ),
                            );
                            final actions = <Widget>[
                              BookmarkCopyButton(
                                bookmark: item,
                                messengerContext: sheetContext,
                              ),
                              IconButton(
                                key: ValueKey('bookmark-edit-${item.id}'),
                                tooltip: '수정',
                                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => editMemo(item),
                              ),
                              IconButton(
                                key: ValueKey('bookmark-delete-${item.id}'),
                                tooltip: '삭제',
                                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  final ok = await confirmDelete(
                                    sheetContext,
                                    title: '이 북마크를 삭제할까요?',
                                    message: item.memo.isEmpty ? null : '메모도 함께 지워져요.',
                                    confirmKey: const ValueKey('bookmark-delete-confirm'),
                                  );
                                  if (!ok) return;
                                  await state.removeBookmark(item.id);
                                  if (sheetContext.mounted) refresh(() {});
                                },
                              ),
                            ];
                            if (compactRow) {
                              return InkWell(
                                key: ValueKey('bookmark-row-${item.id}'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => Navigator.pop(sheet, item.positionMs),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      timePill,
                                      const SizedBox(height: 6),
                                      Text(
                                        item.memo.isEmpty ? '구간 북마크' : item.memo,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 15, color: c.ink),
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 4,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: actions,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }
                            return ListTile(
                              key: ValueKey('bookmark-row-${item.id}'),
                              minTileHeight: 48,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                              leading: timePill,
                              title: Text(
                                item.memo.isEmpty ? '구간 북마크' : item.memo,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: actions,
                              ),
                              onTap: () => Navigator.pop(sheet, item.positionMs),
                            );
                          }),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
    // Controllers are intentionally not disposed: the sheet/dialog exit animation
    // may still rebuild the TextField for a few frames after the future completes.
    if (jumpToMs != null && mounted && playback.currentVideo?.url == video.url) {
      await playback.seekTo(Duration(milliseconds: jumpToMs));
      if (mounted) _notice('${formatDurationMs(jumpToMs)} 지점으로 이동했어요.');
    }
    if (mounted) _resetTimer();
  }

  String _qualityLabel(int height) => height == 0 ? '화질 · 자동' : '화질 · ${height}p';

  Future<void> _applyQuality(int height) async {
    final playback = AppStateScope.of(context).playback;
    final ctrl = playback.controller;
    if (ctrl == null) return;
    try {
      if (ctrl is AndroidLiveController) {
        await ctrl.limitHeight(height);
      } else {
        if (!ctrl.isVideoTrackSupportAvailable()) {
          _notice('이 영상은 화질을 변경할 수 없어요.');
          return;
        }
        if (height == 0) {
          await ctrl.selectVideoTrack(null);
        } else {
          final tracks = (await ctrl.getVideoTracks())
              .where((t) => t.height != null && t.height! > 0)
              .toList()
            ..sort((a, b) => a.height!.compareTo(b.height!));
          if (tracks.length < 2) {
            _notice('이 영상은 화질이 하나뿐이라 변경할 수 없어요.');
            return;
          }
          final under = tracks.where((t) => t.height! <= height).toList();
          // Nothing at or below the chosen cap: use the lowest available track.
          final chosen = under.isEmpty ? tracks.first : under.last;
          await ctrl.selectVideoTrack(chosen);
        }
      }
      if (!mounted || playback.controller != ctrl) return;
      playback.setQualityHeight(height);
      _notice(height == 0 ? '자동 화질' : '최대 ${height}p');
    } catch (_) {
      _notice('이 영상은 화질을 변경할 수 없어요.');
    }
  }

  Future<void> _showQualitySheet() async {
    final playback = AppStateScope.of(context).playback;
    final c = context.logos;
    _controls?.cancel();
    final selected = playback.qualityHeight;
    final choice = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  '화질 설정',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                ),
              ),
              for (final height in const [0, 1080, 720, 480, 360])
                ListTile(
                  key: ValueKey('quality-option-$height'),
                  minTileHeight: 48,
                  selected: height == selected,
                  selectedColor: c.accent,
                  title: Text(
                    height == 0 ? '자동(권장)' : '${height}p',
                    style: TextStyle(
                      fontWeight: height == selected ? FontWeight.w800 : FontWeight.w600,
                      color: height == selected ? c.accent : null,
                    ),
                  ),
                  trailing: height == selected
                      ? Icon(Icons.check_rounded, color: c.accent)
                      : null,
                  onTap: () => Navigator.pop(sheet, height),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice != null && mounted) await _applyQuality(choice);
    if (mounted) _resetTimer();
  }

  Widget _qualityOverlayButton(PlaybackController playback) {
    final label = _qualityLabel(playback.qualityHeight);
    final radius = BorderRadius.circular(LogosGeometry.pillRadius);
    return Semantics(
      button: true,
      label: '화질 설정, $label',
      child: Tooltip(
        message: '화질 설정',
        child: Material(
          key: const ValueKey('quality-overlay-button'),
          color: Colors.black.withValues(alpha: 0.65),
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: _showQualitySheet,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.high_quality_rounded, size: 20, color: Colors.white),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 5.26.209: audio enhancement sheet. Numeric values are typed directly.
  Future<void> _showAudioSettingsSheet() async {
    final prefs = AudioPreferences209.instance;
    await prefs.load();
    if (!mounted) return;
    _controls?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('audio-settings-sheet'),
          padding: EdgeInsets.fromLTRB(8, 12, 8, 16 + MediaQuery.viewInsetsOf(sheet).bottom),
          child: AnimatedBuilder(
            animation: prefs,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: Text('소리 설정', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ),
                SwitchListTile(
                  key: const ValueKey('audio-stabilize-toggle'),
                  title: const Text('소리 안정화 (볼륨 일정하게)'),
                  subtitle: const Text('라이브·저장 설교·오디오에 적용돼요'),
                  value: prefs.stabilize,
                  onChanged: (v) async {
                    final ok = await prefs.setStabilize(v);
                    if (!ok && mounted) _notice('이 기기에서는 소리 안정화 효과를 지원하지 않을 수 있어요.');
                  },
                ),
                SwitchListTile(
                  key: const ValueKey('audio-vocal-toggle'),
                  title: const Text('목소리 또렷하게 (보컬 강조)'),
                  value: prefs.vocalBoost,
                  onChanged: (v) async {
                    final ok = await prefs.setVocalBoost(v);
                    if (!ok && mounted) _notice('이 기기에서는 보컬 강조 효과를 지원하지 않을 수 있어요.');
                  },
                ),
                SwitchListTile(
                  key: const ValueKey('audio-category-speed-toggle'),
                  title: const Text('분류별 배속 기억'),
                  value: prefs.categorySpeedMemory,
                  onChanged: (v) => unawaited(prefs.setCategorySpeedMemory(v)),
                ),
                _DirectNumberField(
                  key: const ValueKey('audio-crossfade-input'),
                  label: '다음 곡 부드럽게 이어듣기 (크로스페이드) · 초',
                  helper: '0~30초, 0이면 꺼져요',
                  initial: prefs.crossfadeSeconds,
                  min: 0,
                  max: 30,
                  onSubmit: (v) {
                    unawaited(prefs.setCrossfadeSeconds(v).then((_) {
                      if (!mounted) return;
                      _notice(v == 0 ? '크로스페이드를 껐어요.' : '크로스페이드 $v초 적용');
                    }));
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted) _resetTimer();
  }

  /// 5.26.211: opens system cast / Smart View settings; falls back to sharing.
  Future<void> _openTvCast211(AppState state, VideoItem video) async {
    final result = await CastBridge211.openCastSettings();
    if (!mounted) return;
    if (result == 'cast' || result == 'wifiDisplay' || result == 'settings') {
      _notice(CastBridge211.resultMessage(result));
      return;
    }
    final link = LiveRelay.shareLink(video.detailUrl.isNotEmpty ? video.detailUrl : video.url);
    final shared = await CastBridge211.shareVideo(title: video.title, link: link);
    if (!mounted) return;
    if (!shared) {
      await state.nativeBridge.shareText(subject: video.title, text: LiveRelay.shareText(video.title, video.detailUrl.isNotEmpty ? video.detailUrl : video.url));
    }
  }

  Future<void> _tools(AppState state) async {
    final p = state.playback;
    final ctrl = p.controller;
    final source = p.liveAudioSource;
    _controls?.cancel();
    await showModalBottomSheet<void>(context: context, isScrollControlled:true, builder: (sheet) =>
      SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.all(18),child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('재생 도구', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: context.logos.ink)),
          ),
          if (p.isLive && source != null && state.capabilities.sdkInt >= 29)
            LiveCaptureControl(source:source,usePlaybackRelay:true),
          // Group 1: 기록
          if (!p.isLive && p.currentVideo != null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 2),
              child: Text('기록', key: const ValueKey('tools-group-record'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.logos.secondary)),
            ),
            Builder(builder: (_) {
              final count = state.bookmarksFor(p.currentVideo!).length;
              return ListTile(
                key: const ValueKey('player-bookmark-button'),
                minTileHeight: 48,
                leading: Icon(count > 0 ? Icons.bookmark_rounded : Icons.bookmark_add_outlined),
                title: Text(count > 0 ? '북마크 · $count' : '북마크'),
                onTap: () {
                  Navigator.pop(sheet);
                  unawaited(_showBookmarkSheet(state, p.currentVideo!));
                },
              );
            }),
            ListTile(
              key: const ValueKey('tools-timestamp-note'),
              minTileHeight: 48,
              leading: const Icon(Icons.add_location_alt_outlined),
              title: const Text('타임스탬프 메모'),
              subtitle: const Text('지금 재생 시점에 메모를 남겨요'),
              onTap: () {
                Navigator.pop(sheet);
                final v = p.currentVideo!;
                unawaited(showTimestampNoteSheet(
                  context,
                  video: v,
                  positionMs: () => p.position.inMilliseconds,
                  audioOnly: p.audioOnly,
                ));
              },
            ),
            ListTile(
              key: const ValueKey('tools-ai-note'),
              minTileHeight: 48,
              leading: const Icon(Icons.auto_awesome_rounded),
              title: const Text('AI 노트'),
              subtitle: const Text('음성 받아쓰기 → 핵심 요약·성경 구절·나눔 질문'),
              onTap: () {
                Navigator.pop(sheet);
                final v = p.currentVideo!;
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => SermonReviewScreen(recordingUri: v.url, recordingTitle: v.title, dateText: v.date),
                ));
              },
            ),
            ListTile(
              key: const ValueKey('tools-transcript'),
              minTileHeight: 48,
              leading: const Icon(Icons.article_outlined),
              title: const Text('원고'),
              onTap: () {
                Navigator.pop(sheet);
                final v = p.currentVideo!;
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => SttTranscriptScreen(
                    recordingUri: v.url,
                    recordingTitle: v.title,
                    recordedAtSeconds: 0,
                  ),
                ));
              },
            ),
            Divider(height: 12, color: context.logos.separator),
          ],
          // Group 2: 보내기
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 2),
            child: Text('보내기', key: const ValueKey('tools-group-send'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.logos.secondary)),
          ),
          if (p.currentVideo != null)
            ListTile(
              key: const ValueKey('tools-share'),
              minTileHeight: 48,
              leading: const Icon(Icons.share_rounded),
              title: const Text('공유'),
              onTap: () {
                Navigator.pop(sheet);
                final v = p.currentVideo!;
                final link = v.detailUrl.isNotEmpty ? v.detailUrl : v.url;
                unawaited(state.nativeBridge.shareText(subject: v.title, text: LiveRelay.shareText(v.title, link)));
              },
            ),
          if (!p.audioOnly && p.currentVideo != null)
            ListTile(
              key: const ValueKey('tools-tv-cast-211'),
              minTileHeight: 48,
              leading: const Icon(Icons.cast_rounded),
              title: const Text('TV로 보기(화면 전송)'),
              subtitle: const Text('스마트 뷰(화면 미러링) 열기 · 영상 링크 공유'),
              onTap: () {
                Navigator.pop(sheet);
                unawaited(_openTvCast211(state, p.currentVideo!));
              },
            ),
          ListTile(
            key: const ValueKey('tools-open-external'),
            minTileHeight: 48,
            leading: const Icon(Icons.open_in_new_rounded),
            title: const Text('외부 열기'),
            onTap: () {
              Navigator.pop(sheet);
              final v = p.currentVideo;
              if (v != null) {
                unawaited(_openExternally(
                  v.url,
                  fallbackUrl: v.detailUrl,
                  title: v.title,
                ));
              }
            },
          ),
          Divider(height: 12, color: context.logos.separator),
          // Group 3: 재생 설정
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 2),
            child: Text('재생 설정', key: const ValueKey('tools-group-playback'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.logos.secondary)),
          ),
          if (!p.isLive && p.currentVideo != null)
            ListTile(
              key: const ValueKey('tools-playback-queue'),
              minTileHeight: 48,
              leading: const Icon(Icons.queue_music_rounded),
              title: const Text('지금 재생 대기열'),
              subtitle: Text('${p.activeQueue.length}곡 · 순서 바꾸기·삭제'),
              onTap: () {
                Navigator.pop(sheet);
                unawaited(_showPlaybackQueueSheet(state));
              },
            ),
                    if (state.capabilities.sdkInt >= 24) ...[
            ListTile(
              key: const ValueKey('tools-playback-settings'),
              minTileHeight: 48,
              leading: const Icon(Icons.tune_rounded),
              title: const Text('플레이어 기본 화면 방향'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                Navigator.pop(sheet);
                if (mounted) unawaited(showFeatureSettingsSheet(context, FeatureSettingsGroup.player));
              },
            ),
          ],
ListTile(
            key: const ValueKey('tools-audio-settings'),
            minTileHeight: 48,
            leading: const Icon(Icons.graphic_eq_rounded),
            title: const Text('소리 설정'),
            subtitle: const Text('소리 안정화 · 크로스페이드 · 보컬 강조'),
            onTap: () {
              Navigator.pop(sheet);
              unawaited(_showAudioSettingsSheet());
            },
          ),
          if (!p.isLive && p.duration > Duration.zero) ...[
            ListTile(
              key: const ValueKey('tools-ab-repeat'),
              minTileHeight: 48,
              leading: const Icon(Icons.repeat),
              title: Text(p.repeatStart == null
                  ? '구간 반복 A/B · 시작점 지정'
                  : p.repeatEnd == null
                      ? '구간 반복 A/B · 끝점 지정 (${formatDurationMs(p.repeatStart!.inMilliseconds)}~)'
                      : '구간 반복 해제 (${formatDurationMs(p.repeatStart!.inMilliseconds)}~${formatDurationMs(p.repeatEnd!.inMilliseconds)})'),
              onTap: () {
                Navigator.pop(sheet);
                _notice(p.markRepeat());
              },
            ),
            if (p.repeatStart != null && p.repeatEnd == null)
              ListTile(
                key: const ValueKey('tools-ab-repeat-reset'),
                minTileHeight: 48,
                leading: const Icon(Icons.close_rounded),
                title: const Text('구간 반복 시작점 취소'),
                onTap: () {
                  Navigator.pop(sheet);
                  p.clearRepeat();
                  _notice('구간 반복 해제');
                },
              ),
          ],
          if (_fullscreen && !p.audioOnly)
            ListTile(
              key: const ValueKey('tools-fullscreen-fit'),
              minTileHeight: 48,
              leading: Icon(
                _fullscreenFit == BoxFit.cover
                    ? Icons.fit_screen_rounded
                    : Icons.crop_free_rounded,
              ),
              title: Text(
                _fullscreenFit == BoxFit.cover ? '화면에 맞추기' : '화면 채우기 · 가장자리 잘림',
              ),
              onTap: () {
                Navigator.pop(sheet);
                _toggleFullscreenFit();
              },
            ),
          if (_zoom > 1)
            ListTile(title: const Text('원래 크기로'), onTap:(){Navigator.pop(sheet);setState(()=>_zoom=1);}),
          if (!p.isLive && (_fullscreen || p.audioOnly)) ...[
            const SizedBox(height: 4),
            const Text('배속'),
            Wrap(children: [for (final sp in _speeds)
              TextButton(
                key: ValueKey('tools-speed-$sp'),
                onPressed: () { Navigator.pop(sheet); unawaited(HapticFeedback.selectionClick()); unawaited(p.setSpeed(sp)); },
                child: Text('${sp}x', style: TextStyle(fontWeight: (p.speed - sp).abs() < 0.05 ? FontWeight.w800 : FontWeight.w600)),
              )]),
          ],
          if (!p.audioOnly && ctrl != null && _fullscreen) ...[
            const SizedBox(height: 4),
            const Text('화질 상한 · 방송에서 제공하는 화질에 따라 달라져요'),
            Wrap(children:[for(final height in [0,360,480,720,1080])
              TextButton(child:Text(height==0?'자동':'${height}p'),onPressed:() async {
                Navigator.pop(sheet);
                await _applyQuality(height);
              })]),
          ],
          const SizedBox(height: 4),
          const Text('취침 타이머 · 마지막 5초 동안 소리가 작아져요'),
          _SleepDirectInput(
            active: p.sleepAt != null,
            onSet: (n) {
              Navigator.pop(sheet);
              p.sleepAfter(n);
              _notice('$n분 뒤 재생 종료');
            },
            onClear: () {
              Navigator.pop(sheet);
              p.sleepAfter(0);
              _notice('타이머 해제');
            },
          ),
          if (!p.isLive)
            ListTile(
              key: const ValueKey('sleep-end-of-sermon'),
              minTileHeight: 48,
              leading: const Icon(Icons.nights_stay_outlined),
              title: const Text('이번 설교 끝나면 종료'),
              trailing: p.sleepAtEnd ? const Icon(Icons.check_rounded) : null,
              selected: p.sleepAtEnd,
              onTap: () {
                Navigator.pop(sheet);
                p.sleepAfterCurrentEnds();
                _notice('이번 설교가 끝나면 재생을 종료해요.');
              },
            ),
        ]))));
    if(mounted) _resetTimer();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final playback = state.playback;
    return AnimatedBuilder(
      animation: playback,
      builder: (context, _) {
    final video = playback.currentVideo;
    final c = context.logos;

    if (video == null) {
      return Scaffold(
        backgroundColor: c.canvas,
        body: Column(
          children: [
            SanctuaryHeader(
              title: '재생',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            const Expanded(
              child: Center(
                child: Text('재생 중인 영상이 없어요.'),
              ),
            ),
          ],
        ),
      );
    }

    final captureSource = playback.liveAudioSource;
    final ctrl = playback.controller;
    final failed = playback.errorMessage != null && !playback.loading;
    final ready = ctrl != null && ctrl.value.isInitialized && !failed;
    final gestureMode = _fullscreen && _gestures && !_locked && !playback.audioOnly;
    final allowDrag = !_locked && !playback.audioOnly &&
        (!_fullscreen || _gestures);
    final canSeek = gestureMode && ready && !playback.isLive &&
        playback.duration.inMilliseconds > 0;
    final knownDuration = !playback.isLive && playback.duration == Duration.zero
        ? (state.resumeFor(video)?.durationMs ?? 0) : 0;
    final durMs = playback.duration.inMilliseconds > 0
        ? playback.duration.inMilliseconds : knownDuration;
    final seekable = ready && playback.duration.inMilliseconds > 0;
    final tapGestures = ready && seekable && !playback.isLive && !playback.audioOnly &&
        !_locked && (!_fullscreen || _gestures);
    final rawPosMs = playback.position.inMilliseconds;
    final displayPosMs =
        (_scrubMs?.round() ?? rawPosMs).clamp(0, durMs > 0 ? durMs : 1 << 30).toInt();

    final stage = LayoutBuilder(builder: (context, box) => Listener(
      onPointerDown: (e) {
        if (_touches.isEmpty) _pinching = false;
        _touches[e.pointer] = e.localPosition;
        if (_touches.length == 2 && gestureMode) {
          _endBoost();
          _pinching = true;
          _pinchDistance = (_touches.values.first - _touches.values.last).distance;
          _pinchScale = _zoom;
          setState(() => _scrubMs = null);
        }
      },
      onPointerUp: _lift, onPointerCancel: _lift,
      onPointerMove: (e) {
        if (!_touches.containsKey(e.pointer)) return;
        _touches[e.pointer] = e.localPosition;
        if (_pinching && gestureMode && (_pinchDistance ?? 0) > 1) {
          _zoom = (_pinchScale * (_touches.values.first - _touches.values.last).distance / _pinchDistance!).clamp(1.0,3.0);
          _notice('확대 ${(_zoom*100).round()}%');
        }
      },
      child: GestureDetector(
      // 5.26.186: modern gestures work inline and in fullscreen (non-live only).
      onLongPressStart: tapGestures ? (_) {
        if (_pinching) return;
        final original = playback.speed;
        _releaseSpeed = () {
          if (playback.controller == ctrl) unawaited(ctrl.setPlaybackSpeed(original));
          if (mounted && _boosting) setState(() => _boosting = false);
        };
        unawaited(ctrl.setPlaybackSpeed(2));
        unawaited(HapticFeedback.lightImpact());
        setState(() => _boosting = true);
      } : null,
      onLongPressEnd: tapGestures ? (_) => _endBoost() : null,
      onLongPressCancel: tapGestures ? _endBoost : null,
      onDoubleTapDown: tapGestures
        ? (d) {
            // Left/right thirds seek; the centre third keeps the controls toggle.
            final x = d.localPosition.dx / box.maxWidth;
            _jump = x < 1 / 3 ? -10 : x > 2 / 3 ? 10 : 0;
          } : null,
      onDoubleTap: tapGestures ? () {
        if (_pinching || _jump == 0) return;
        final now = DateTime.now();
        final again = _lastJump != null && now.difference(_lastJump!).inMilliseconds < 1100 && _jumpTotal.sign == _jump.sign;
        _jumpTotal = again ? _jumpTotal + _jump : _jump;
        _lastJump = now;
        unawaited(HapticFeedback.selectionClick());
        playback.skipBy(Duration(seconds: _jump));
        _seekFlashTimer?.cancel();
        setState(() {
          _seekFlashSide = _jump.sign;
          _seekFlashSeq++;
        });
        _seekFlashTimer = Timer(const Duration(milliseconds: 650), () {
          if (mounted) setState(() => _seekFlashSide = 0);
        });
      } : null,
      key: const ValueKey('playback-stage'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: canSeek ? (_) {
        _controls?.cancel();
        _seekStart = rawPosMs.toDouble();
        _seekDelta = 0;
      } : null,
      onHorizontalDragUpdate: canSeek ? (d) {
        if (_pinching) return;
        _seekDelta += d.delta.dx / box.maxWidth * durMs.clamp(1, 120000);
        _scrubMs = (_seekStart + _seekDelta).clamp(0.0, durMs.toDouble());
        _notice(formatDurationMs(_scrubMs!.round()));
      } : null,
      onHorizontalDragCancel: canSeek ? () {
        setState(() => _scrubMs = null);
        _resetTimer();
      } : null,
      onHorizontalDragEnd: canSeek ? (_) {
        if (_pinching) return;
        final target = _scrubMs;
        setState(() => _scrubMs = null);
        _resetTimer();
        if (target != null && playback.controller == ctrl) {
          unawaited(playback.seekTo(Duration(milliseconds: target.round())));
        }
      } : null,
      onVerticalDragStart: allowDrag ? (d) {
        _vertical = 0;
        _dismissDrag = 0;
        final x = d.localPosition.dx / box.maxWidth;
        _centerDrag = !_fullscreen || (x >= .38 && x <= .62);
        _left = x < .5;
        if (!_centerDrag && !_left && ready) {
          unawaited(_mediaVolume(0, start: true));
        }
      } : null,
      onVerticalDragUpdate: allowDrag ? (d) {
        if (_pinching) return;
        _vertical += d.delta.dy;
        if (!_fullscreen && _centerDrag) {
          _dismissDrag = _vertical;
          final dy = _resistDismiss218(_vertical);
          if (dy != _dismissDy) setState(() => _dismissDy = dy);
        }
        if (_centerDrag || !ready) return;
        if (_left) {
          unawaited(_light(-d.delta.dy / box.maxHeight));
        } else {
          unawaited(_mediaVolume(-_vertical / box.maxHeight));
        }
      } : null,
      onVerticalDragEnd: allowDrag ? (d) {
        if (_pinching) return;
        if (!_centerDrag) return;
        final delta = _vertical + (d.primaryVelocity ?? 0).clamp(-800,800) * .05;
        if (!_fullscreen && delta <= -36) {
          _setFull(true);
        } else if (_fullscreen && delta >= 36) {
          _setFull(false);
        } else if (!_fullscreen && !_locked &&
            (_dismissDrag >= 56 ||
                ((d.primaryVelocity ?? 0) >= 700 && _dismissDrag > 12))) {
          // 5.26.202: swipe down on the video closes the player.
          _closePlayer();
          return;
        }
        if (_dismissDy != 0) setState(() => _dismissDy = 0);
      } : null,
      onTapDown: (d) => _tapDownX = d.localPosition.dx,
      onTap: _locked ? null : () {
        // A double tap on a side third already handled the seek; don't toggle controls.
        final last = _lastJump;
        if (tapGestures && last != null &&
            DateTime.now().difference(last).inMilliseconds < 400 &&
            (_tapDownX < box.maxWidth / 3 || _tapDownX > box.maxWidth * 2 / 3)) {
          return;
        }
        setState(() => _showOverlay = !_showOverlay);
        _resetTimer();
        _syncFullscreenSystemUi();
      },
      child: Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (playback.audioOnly)
              _ListenStage(
                receivingAudioOnly: playback.receivingAudioOnly,
                title: video.title,
                thumbnail: video.thumbnail,
                startColor: c.posterFallbackStart,
                endColor: c.posterFallbackEnd,
                isLive: playback.isLive,
              )
            else if (ready)
              _fullscreen && _fullscreenFit == BoxFit.cover
                  ? Positioned.fill(
                      child: ClipRect(
                        child: FittedBox(
                          key: const ValueKey('player-video-fitted-cover'),
                          fit: BoxFit.cover,
                          child: SizedBox(
                            width: ctrl.value.size.width > 0 ? ctrl.value.size.width : 16,
                            height: ctrl.value.size.height > 0 ? ctrl.value.size.height : 9,
                            child: Transform.scale(scale: _zoom, child: playbackSurface(ctrl)),
                          ),
                        ),
                      ),
                    )
                  : Center(
                      child: AspectRatio(
                        aspectRatio: ctrl.value.aspectRatio > 0
                            ? ctrl.value.aspectRatio
                            : 16 / 9,
                        child: Transform.scale(scale: _zoom, child: playbackSurface(ctrl)),
                      ),
                    )
            else
              _VideoFallbackStage(
                thumbnail: video.thumbnail,
                startColor: c.posterFallbackStart,
                endColor: c.posterFallbackEnd,
                loading: playback.loading,
              ),
            if (_showOverlay && !playback.audioOnly)
              Container(
                color: c.overlay.withValues(alpha: 0.14),
              ),
            if (_showOverlay)
              Center(
                child: Container(
                  key: const ValueKey('player-center-controls'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.overlay.withValues(alpha: 0.61),
                    borderRadius: BorderRadius.circular(
                      LogosGeometry.cardRadius,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!playback.isLive && seekable)
                        IconButton(
                          onPressed: () =>
                              playback.skipBy(
                            const Duration(seconds: -10),
                          ),
                          tooltip: '10초 뒤로',
                          icon: const Icon(
                            Icons.replay_10_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        ),
                      IconButton(
                        onPressed: failed ? playback.retry : ready ? playback.togglePlayPause : null,
                        tooltip: failed ? '다시 시도' : playback.isPlaying
                            ? '일시정지'
                            : '재생',
                        icon: MorphPlayPauseIcon(
                          failed: failed,
                          retryIcon: Icons.refresh,
                          playing: playback.isPlaying,
                          color: Colors.white,
                          size: 36,
                        ),
                      ),
                      if (!playback.isLive && seekable)
                        IconButton(
                          onPressed: () =>
                              playback.skipBy(
                            const Duration(seconds: 10),
                          ),
                          tooltip: '10초 앞으로',
                          icon: const Icon(
                            Icons.forward_10_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (_fullscreen && (_showOverlay || _locked))
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Builder(builder: (context) {
                    final vp = MediaQuery.viewPaddingOf(context);
                    final showTopBar = !_locked && (_showOverlay || !playback.isPlaying);
                    final topBarReserve = vp.top > (showTopBar ? 28.0 : 0.0)
                        ? vp.top
                        : (showTopBar ? 28.0 : 0.0);
                    return Container(
                      key: const ValueKey('player-fullscreen-top-scrim'),
                      height: topBarReserve + 62,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.56),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ),
            if (_fullscreen && _showOverlay)
              Positioned(
                left: 8 + MediaQuery.viewPaddingOf(context).left,
                right: 8 + MediaQuery.viewPaddingOf(context).right,
                bottom: 8 + MediaQuery.viewPaddingOf(context).bottom,
                child: _buildBottomControlBar(
                  c: c,
                  playback: playback,
                  displayPosMs: displayPosMs,
                  durMs: durMs,
                  seekable: seekable,
                  overlay: true,
                ),
              ),
            // 5.26.215 (P1-1): portrait shows 화질 in the player header (1 place);
            // keep the video overlay pill only in fullscreen where the header is hidden.
            if (_showOverlay &&
                !_locked &&
                !playback.audioOnly &&
                ready &&
                _fullscreen)
              Positioned(
                top: (MediaQuery.viewPaddingOf(context).top > 28.0
                        ? MediaQuery.viewPaddingOf(context).top
                        : 28.0) +
                    6,
                right: 120 + MediaQuery.viewPaddingOf(context).right,
                child: _qualityOverlayButton(playback),
              ),
            if (_fullscreen && _showOverlay && !_locked)
              Positioned(
                top: (MediaQuery.viewPaddingOf(context).top > 28.0
                        ? MediaQuery.viewPaddingOf(context).top
                        : 28.0) +
                    6,
                left: 58 + MediaQuery.viewPaddingOf(context).left,
                child: IconButton(
                  tooltip: '재생 도구',
                  icon: const Icon(Icons.tune, color: Colors.white),
                  onPressed: () => _tools(state),
                ),
              ),
            if (_fullscreen && _showOverlay && !_locked && !playback.audioOnly && ready)
              Positioned(
                top: (MediaQuery.viewPaddingOf(context).top > 28.0
                        ? MediaQuery.viewPaddingOf(context).top
                        : 28.0) +
                    6,
                left: 110 + MediaQuery.viewPaddingOf(context).left,
                child: IconButton(
                  key: const ValueKey('player-fullscreen-fit-toggle'),
                  tooltip: _fullscreenFit == BoxFit.cover ? '화면에 맞추기' : '화면 채우기 · 가장자리 잘림',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: Icon(
                    _fullscreenFit == BoxFit.cover
                        ? Icons.fit_screen_rounded
                        : Icons.crop_free_rounded,
                    color: Colors.white,
                  ),
                  onPressed: _toggleFullscreenFit,
                ),
              ),
            if (_fullscreen && _showOverlay)
              Positioned(
                top: (MediaQuery.viewPaddingOf(context).top > 28.0
                        ? MediaQuery.viewPaddingOf(context).top
                        : 28.0) +
                    6,
                left: 6 + MediaQuery.viewPaddingOf(context).left,
                child: IconButton(
                  onPressed: () => _setFull(false),
                  tooltip: '전체화면 닫기',
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                ),
              ),
                if (_seekFlashSide != 0)
              Positioned(
                key: const ValueKey('player-seek-flash'),
                left: _seekFlashSide < 0 ? 0 : null,
                right: _seekFlashSide > 0 ? 0 : null,
                top: 0,
                bottom: 0,
                width: box.maxWidth / 3,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('seek-flash-$_seekFlashSeq'),
                    tween: Tween<double>(begin: 1, end: 0),
                    duration: const Duration(milliseconds: 650),
                    builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.38),
                        borderRadius: _seekFlashSide < 0
                            ? const BorderRadius.horizontal(right: Radius.circular(999))
                            : const BorderRadius.horizontal(left: Radius.circular(999)),
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _seekFlashSide < 0 ? Icons.replay_10_rounded : Icons.forward_10_rounded,
                              color: Colors.white,
                              size: 34,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_seekFlashSide < 0 ? "-" : "+"}${_jumpTotal.abs()}초',
                              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_boosting)
              Positioned(
                top: 12,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      key: const ValueKey('player-boost-badge'),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.fast_forward_rounded, color: Colors.white, size: 18),
                          SizedBox(width: 6),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '2.0x 빠르게 재생 중',
                                style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '손을 떼면 원래 속도로',
                                style: TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
                if (_hint != null)
              IgnorePointer(child: Center(child: Container(
                color: Colors.black87, padding: const EdgeInsets.all(10),
                child: Text(_hint!,style: const TextStyle(color: Colors.white))))),
            if (playback.autoplaySeconds != null && playback.nextVideo != null)
              Center(
                // Scale down so the card also fits the compact portrait stage.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Container(
                  width: 280,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: c.overlay.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(LogosGeometry.cardRadius),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${playback.autoplaySeconds}초 뒤 다음 ${playback.audioOnly ? "듣기" : "영상"}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        playback.nextVideo!.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: playback.cancelAutoplay,
                              style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                              child: const Text('취소'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              onPressed: () => playback.playNext(),
                              child: const Text('지금 재생'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    )));

    final headerActions = <Widget>[
      if (!playback.isLive && state.capabilities.sdkInt >= 26)
        IconButton(
          tooltip: '예약 재생',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () => scheduleAudio(context, video.title, video.url),
          icon: const Icon(Icons.alarm, color: Colors.white, size: 20),
        ),
      if (!playback.isLive)
        TextButton(
          key: const ValueKey('player-speed-button'),
          onPressed: _showSpeedSheet,
          style: TextButton.styleFrom(
            foregroundColor: Colors.white,
            minimumSize: const Size(48, 48),
          ),
          child: Text(
            '${playback.speed.toStringAsFixed(playback.speed == 1.0 || playback.speed == 2.0 ? 1 : 2)}x',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      if (!playback.audioOnly && ready)
        TextButton(
          key: const ValueKey('quality-panel-button'),
          onPressed: _showQualitySheet,
          style: TextButton.styleFrom(
            foregroundColor: Colors.white,
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          child: Semantics(
            button: true,
            label: '화질 설정, ${_qualityLabel(playback.qualityHeight)}',
            excludeSemantics: true,
            child: Text(
              playback.qualityHeight == 0 ? '자동' : '${playback.qualityHeight}p',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      if (state.capabilities.supportsPip &&
          state.playbackSettings.pipButton &&
          !playback.audioOnly &&
          ready)
        IconButton(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () async {
            final entered = await state.nativeBridge.enterPip();
            if (entered || !context.mounted) return;
            ScaffoldMessenger.of(context)
              ..clearSnackBars()
              ..showSnackBar(
                const SnackBar(
                  content: Text('작은 화면으로 전환하지 못했어요. 앱 설정에서 작은 화면 권한을 확인해 주세요.'),
                ),
              );
          },
          tooltip: '작은 화면',
          icon: const Icon(
            Icons.picture_in_picture_alt_rounded,
            size: 20,
            color: Colors.white,
          ),
        ),
    ];

    final header = GestureDetector(
      key: const ValueKey('player-header-drag'),
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: _onHeaderDragUpdate,
      onVerticalDragEnd: _onHeaderDragEnd,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final wrapHeader = constraints.maxWidth < 380 && scale >= 1.4 && headerActions.isNotEmpty;
          final titleRow = Row(
            children: [
              // Visible back button so every user can return without guessing swipe-down.
              IconButton(
                key: const ValueKey('player-back-button'),
                tooltip: '뒤로',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: _closePlayer,
                icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
              ),
              Expanded(
                child: Text(
                  playback.isLive ? '라이브' : playback.audioOnly ? '듣기 모드' : '다시보기',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                ),
              ),
              if (!wrapHeader) ...[
                ...headerActions,
                const SizedBox(width: 4),
              ],
            ],
          );
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: wrapHeader
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      titleRow,
                      Padding(
                        padding: const EdgeInsets.only(left: 8, right: 8, bottom: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: headerActions,
                        ),
                      ),
                    ],
                  )
                : titleRow,
          );
        },
      ),
    );

    final details = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: SanctuaryCard(
          tone: SanctuaryCardTone.tonal,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              video.title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                height: 1.35,
                color: c.ink,
              ),
            ),
            if (video.date.isNotEmpty || (!playback.isLive && playback.playlist.length > 1)) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (video.date.isNotEmpty)
                    Text(
                      video.date,
                      style: TextStyle(
                        fontSize: 13,
                        color: c.secondary,
                      ),
                    ),
                  if (!playback.isLive && playback.playlist.length > 1)
                    ActionChip(
                      key: const ValueKey('player-open-queue-chip'),
                      avatar: Icon(Icons.queue_music_rounded, size: 16, color: c.accent),
                      label: Text('대기열 ${playback.activeQueueIndex + 1}/${playback.playlist.length}'),
                      onPressed: () => unawaited(_showPlaybackQueueSheet(state)),
                    ),
                ],
              ),
            ],
            if (playback.videoSwitchFailed && playback.errorMessage == null)
              const Text('영상을 불러오지 못했어요. 듣기 모드는 그대로 유지돼요.'),
            if (playback.errorMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.softRed,
                  borderRadius: BorderRadius.circular(
                    LogosGeometry.subCardRadius,
                  ),
                  border: Border.all(color: c.softAccentBorder),
                ),
                child: OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.start,
                  spacing: 8,
                  overflowSpacing: 6,
                  children: [
                    Text(
                      playback.errorMessage!,
                      style: TextStyle(
                        fontSize: 13,
                        color: c.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextButton.icon(
                      key: const ValueKey('player-error-retry'),
                      onPressed: playback.loading ? null : playback.retry,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('다시 시도'),
                      style: TextButton.styleFrom(
                        foregroundColor: c.accent,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: const Size(48, 48),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            _buildActionBar(state, playback, video, ready),
            if (playback.repeatStart != null || playback.sleepAt != null || playback.sleepAtEnd) ...[
              const SizedBox(height: 10),
              Wrap(
                key: const ValueKey('player-active-tools-chips'),
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (playback.repeatStart != null)
                    _activeToolChip(
                      key: const ValueKey('active-ab-repeat-chip'),
                      icon: Icons.repeat_rounded,
                      label: playback.repeatEnd == null
                          ? '구간 반복 A ${formatDurationMs(playback.repeatStart!.inMilliseconds)}~'
                          : '구간 반복 ${formatDurationMs(playback.repeatStart!.inMilliseconds)}~${formatDurationMs(playback.repeatEnd!.inMilliseconds)}',
                      deleteTooltip: '구간 반복 해제',
                      onDelete: () {
                        playback.clearRepeat();
                        _notice('구간 반복 해제');
                      },
                    ),
                  if (playback.sleepAt != null)
                    _activeToolChip(
                      key: const ValueKey('active-sleep-timer-chip'),
                      icon: Icons.nights_stay_outlined,
                      label: '취침 타이머 · ${playback.sleepRemainingMinutes ?? 1}분 남음',
                      deleteTooltip: '취침 타이머 해제',
                      onDelete: () {
                        playback.sleepAfter(0);
                        _notice('타이머 해제');
                      },
                    ),
                  if (playback.sleepAtEnd)
                    _activeToolChip(
                      key: const ValueKey('active-sleep-end-chip'),
                      icon: Icons.nights_stay_outlined,
                      label: '이번 설교 끝나면 종료',
                      deleteTooltip: '취침 타이머 해제',
                      onDelete: () {
                        playback.sleepAfter(0);
                        _notice('타이머 해제');
                      },
                    ),
                ],
              ),
            ],
            // 5.26.211: timestamp memos / AI note timestamp lines follow playback.
            if (!playback.isLive)
              TimestampSyncPanel211(
                video: video,
                positionMs: playback.position.inMilliseconds,
                onSeek: (ms) => playback.seekTo(Duration(milliseconds: ms)),
              ),
            const SizedBox(height: 12),
            // 5.26.209: the big 다음 영상 / 지금 재생 box duplicated 관련 영상; it is
            // now a slim bar shown only while the autoplay countdown runs.
            if (!playback.isLive &&
                playback.autoplaySeconds != null &&
                playback.nextVideo != null) ...[
              Container(
                key: const ValueKey('player-autoplay-slim-bar'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: c.surfaceMuted,
                  borderRadius: BorderRadius.circular(LogosGeometry.subCardRadius),
                  border: Border.all(color: c.separator),
                ),
                child: OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.start,
                  spacing: 8,
                  overflowSpacing: 6,
                  children: [
                    Text(
                      '${playback.autoplaySeconds}초 뒤 · ${playback.nextVideo!.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.ink),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        TextButton(
                          onPressed: playback.cancelAutoplay,
                          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                          child: const Text('취소'),
                        ),
                        FilledButton.tonal(
                          onPressed: () => playback.playNext(),
                          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                          child: const Text('지금 재생'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            // Live recording/audio capture stays directly on the player (PM checkpoint).
            if (state.capabilities.sdkInt >= 29 && captureSource != null)
              LiveCaptureControl(key: ValueKey(captureSource), source: captureSource, usePlaybackRelay: true),
            if (captureSource == LiveAudioSource.church)
              const ServerCaptureCard(key: ValueKey('player-server-capture-card')),
          ]),
        ),
      ),
    );

    final fullViewPadding = MediaQuery.viewPaddingOf(context);
    final fullTopInset = (fullViewPadding.top > (!_locked ? 28.0 : 0.0)
            ? fullViewPadding.top
            : (!_locked ? 28.0 : 0.0)) +
        6.0;

    return PopScope<void>(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          final closing = AppStateScope.of(context).playback.currentVideo;
          if (closing != null && !_fullscreen) {
            SharedThumbTransition.runReverse(context, thumbnail: closing.thumbnail);
          }
        }
        if (!didPop && _fullscreen) {
          if (_locked) {
            setState(() { _locked = false; _showOverlay = true; });
            _resetTimer();
            _syncFullscreenSystemUi();
          } else {
            _setFull(false);
          }
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            top: !_fullscreen,
            bottom: !_fullscreen,
            left: !_fullscreen,
            right: !_fullscreen,
            // 5.26.218: a cancelled pull-down springs back instead of snapping.
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: _fullscreen ? 0 : _dismissDy),
              duration: _dismissDy != 0 || LogosMotion.reduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              builder: (context, dy, child) => Transform.translate(
                offset: Offset(0, dy),
                child: child,
              ),
              child: _fullscreen
              ? AnnotatedRegion<SystemUiOverlayStyle>(
                  value: SystemUiOverlayStyle.light.copyWith(
                    statusBarColor: Colors.transparent,
                    statusBarIconBrightness: Brightness.light,
                    statusBarBrightness: Brightness.dark,
                  ),
                  child: Stack(fit: StackFit.expand, children: [
                  GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _locked
                        ? () => _notice('화면이 잠겨 있어요. 오른쪽 위 잠금 해제를 눌러 주세요.')
                        : null,
                    child: AbsorbPointer(absorbing: _locked, child: stage),
                  ),
                  if (_showOverlay && !_locked && !playback.audioOnly)
                    Positioned(right: 64 + fullViewPadding.right, top: fullTopInset, child: Material(
                      color: Colors.black54, shape: const CircleBorder(),
                      child: IconButton(
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        tooltip: _gestures ? '제스처 끄기' : '제스처 켜기',
                        icon: Icon(Icons.touch_app, color: _gestures ? Colors.white : Colors.white38),
                        onPressed: () async {
                          final enabled = !_gestures;
                          setState(() => _gestures = enabled);
                          _resetTimer();
                          _notice(enabled ? '제스처 켜짐' : '제스처 꺼짐');
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setBool('videoGestures', enabled);
                        },
                      ),
                    )),
                  if (_locked)
                    Positioned(
                      right: 8 + fullViewPadding.right,
                      top: fullTopInset,
                      child: Tooltip(
                        message: '화면 잠금 해제',
                        child: Material(
                          key: const ValueKey('player-unlock-button'),
                          color: Colors.black.withValues(alpha: 0.78),
                          shape: StadiumBorder(
                            side: BorderSide(color: Colors.white.withValues(alpha: 0.7), width: 1.2),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              setState(() { _locked = false; _showOverlay = true; });
                              _resetTimer();
                              _syncFullscreenSystemUi();
                            },
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.lock_open_rounded, color: Colors.white, size: 20),
                                    SizedBox(width: 6),
                                    Text(
                                      '잠금 해제',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (_showOverlay)
                    Positioned(right: 8 + fullViewPadding.right, top: fullTopInset, child: Material(
                      color: Colors.black54, shape: const CircleBorder(),
                      child: IconButton(
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        tooltip: '화면 잠금',
                        icon: const Icon(Icons.lock_open, color: Colors.white),
                        onPressed: () {
                          setState(() { _locked = true; _showOverlay = false; });
                          _controls?.cancel();
                          _syncFullscreenSystemUi();
                          _notice('화면이 잠겼어요. 오른쪽 위 잠금 해제를 누르면 풀려요.');
                        },
                      ),
                    )),
                ]),
                )
              : LayoutBuilder(builder: (context, box) {
                  final short = box.maxHeight < 440;
                  final bottomBar = _buildBottomControlBar(
                    c: c,
                    playback: playback,
                    displayPosMs: displayPosMs,
                    durMs: durMs,
                    seekable: seekable,
                    overlay: false,
                  );
                  final player = Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 860),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: (box.maxHeight * (short ? 0.56 : 0.44))
                                  .clamp(140.0, 420.0)
                                  .toDouble(),
                            ),
                            child: AspectRatio(aspectRatio: 16 / 9, child: stage),
                          ),
                          bottomBar,
                        ],
                      ),
                    ),
                  );
                  final panelBg = _ambientPanelColor(context, video, c, state.ambientPlayerBg);
                  final relatedSection = _buildRelatedSection(context, state, c, video);
                  final panel = ColoredBox(
                    color: panelBg,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [details, relatedSection],
                      ),
                    ),
                  );
                  if (short) return ListView(children: [header, player, panel]);
                  return Column(children: [
                    header,
                    player,
                    Expanded(child: ColoredBox(color: panelBg, child: ListView(children: [panel]))),
                  ]);
                }),
            ),
          ),
        ),
      ),
    );
      },
    );
  }
}

class _VideoFallbackStage extends StatelessWidget {
  const _VideoFallbackStage({
    required this.thumbnail,
    required this.startColor,
    required this.endColor,
    required this.loading,
  });

  final String thumbnail;
  final Color startColor;
  final Color endColor;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (thumbnail.isNotEmpty)
          Image.network(
            thumbnail,
            cacheWidth: 960,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _gradient(),
          )
        else
          _gradient(),
        if (loading)
          const Center(
            child: CircularProgressIndicator(color: Colors.white),
          ),
      ],
    );
  }

  Widget _gradient() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [startColor, endColor],
        ),
      ),
    );
  }
}

class _ListenStage extends StatelessWidget {
  final bool receivingAudioOnly;
  const _ListenStage({
    required this.receivingAudioOnly,
    required this.title,
    required this.thumbnail,
    required this.startColor,
    required this.endColor,
    required this.isLive,
  });

  final String title;
  final String thumbnail;
  final Color startColor;
  final Color endColor;
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            startColor.withValues(alpha: 0.92),
            const Color(0xFF1C1917),
            endColor.withValues(alpha: 0.68),
          ],
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.25),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            // 5.26.218: the thumbnail settles with a slight overshoot when the
            // next video (or listen item) replaces it.
            child: TweenAnimationBuilder<double>(
              key: ValueKey('listen-thumb-$thumbnail'),
              tween: Tween<double>(begin: 0.9, end: 1),
              duration: LogosMotion.reduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 320),
              curve: const CappedOvershootCurve(),
              builder: (context, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: thumbnail.isNotEmpty
                ? Image.network(
                    thumbnail,
                    cacheWidth: 240,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.headphones_rounded,
                      color: Colors.white,
                      size: 38,
                    ),
                  )
                : const Icon(
                    Icons.headphones_rounded,
                    color: Colors.white,
                    size: 38,
                  ),
            ),
          ),
          const SizedBox(width: 16),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  receivingAudioOnly ? '음성만 수신 중' : isLive ? '생방송 듣기 모드' : '말씀 듣기 모드',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


/// 5.26.209: direct numeric input (no preset buttons).
class _DirectNumberField extends StatefulWidget {
  const _DirectNumberField({
    super.key,
    required this.label,
    required this.helper,
    required this.initial,
    required this.min,
    required this.max,
    required this.onSubmit,
  });

  final String label;
  final String helper;
  final int initial;
  final int min;
  final int max;
  final ValueChanged<int> onSubmit;

  @override
  State<_DirectNumberField> createState() => _DirectNumberFieldState();
}

class _DirectNumberFieldState extends State<_DirectNumberField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial > 0 ? '${widget.initial}' : '');
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = parseDirectInt(_controller.text, min: widget.min, max: widget.max);
    if (value == null) {
      setState(() => _error = '${widget.min}~${widget.max} 사이 숫자를 입력해 주세요.');
      return;
    }
    setState(() => _error = null);
    widget.onSubmit(value);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: widget.label,
                helperText: widget.helper,
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _submit(),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: _submit,
              child: const Text('적용'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SleepDirectInput extends StatefulWidget {
  const _SleepDirectInput({required this.active, required this.onSet, required this.onClear});

  final bool active;
  final ValueChanged<int> onSet;
  final VoidCallback onClear;

  @override
  State<_SleepDirectInput> createState() => _SleepDirectInputState();
}

class _SleepDirectInputState extends State<_SleepDirectInput> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = parseDirectInt(_controller.text, min: 1, max: 600);
    if (value == null) {
      setState(() => _error = '1~600 사이 분을 입력해 주세요.');
      return;
    }
    widget.onSet(value);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('sleep-minutes-input'),
              controller: _controller,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: '직접 입력(분)',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _submit(),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FilledButton.tonal(
              key: const ValueKey('sleep-minutes-apply'),
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: _submit,
              child: const Text('적용'),
            ),
          ),
          if (widget.active)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: widget.onClear,
              child: const Text('해제'),
            ),
        ],
      ),
    );
  }
}
