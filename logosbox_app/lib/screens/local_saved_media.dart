import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../services/app_state.dart';
import '../services/media_session_router.dart';
import '../services/native_bridge.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'media_tools.dart';
import 'phone_features.dart';
import 'rename_recording_dialog.dart';

class LocalSavedMedia extends StatefulWidget {
  const LocalSavedMedia({
    super.key,
    required this.uri,
    required this.title,
    required this.video,
    this.controller,
    this.initialPositionMs = 0,
  });

  final Uri uri;
  final String title;
  final bool video;
  final VideoPlayerController? controller;

  /// 5.26.207: start playback at a sermon timestamp (review note / search jump).
  final int initialPositionMs;

  @override
  State<LocalSavedMedia> createState() => _LocalSavedMediaState();
}

class _LocalSavedMediaState extends State<LocalSavedMedia> {
  static const _channel = MethodChannel('com.church.logosbox/native_engine');
  static const _mediaChannel = MediaSessionRouter.channel;
  static const _speeds = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  bool _pausedChurchPlayback = false;
  bool _mediaHandlerBound = false;

  late String _title = widget.title;

  late final VideoPlayerController _player =
      widget.controller ??
      VideoPlayerController.contentUri(
        widget.uri,
        videoPlayerOptions: VideoPlayerOptions(
          allowBackgroundPlayback:
              !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
        ),
      );
  late final Future<void> _initialize = _load();

  bool _showOverlay = true;
  bool _fullscreen = false;
  bool _locked = false;
  bool _gestures = true;
  bool _left = false;
  bool _centerDrag = false;
  bool _changedLight = false;
  double _speed = 1.0;
  double? _scrubMs;
  double _vertical = 0;
  double _seekStart = 0;
  double _seekDelta = 0;
  int _jump = 0;
  int _volumeRequest = 0;
  String? _hint;
  Timer? _hide;
  Timer? _controls;
  bool _lastMediaPlaying = false;
  int _lastMediaPosMs = -100000;
  int _lastMediaDurMs = -1;
  String? _lastMediaTitle;

  Future<void> _load() async {
    final kind = widget.video ? 'video' : 'audio';
    try {
      await _player.initialize();
      if (widget.initialPositionMs > 0) {
        final dur = _player.value.duration.inMilliseconds;
        final target = dur > 0 && widget.initialPositionMs > dur ? dur : widget.initialPositionMs;
        await _player.seekTo(Duration(milliseconds: target));
      }
    } catch (error) {
      unawaited(
        const NativeBridge().logInfo(
          'SAVED_OPEN error kind=$kind ${error.runtimeType}',
        ),
      );
      rethrow;
    }
    unawaited(
      const NativeBridge().logInfo(
        'SAVED_OPEN kind=$kind durationMs=${_player.value.duration.inMilliseconds}',
      ),
    );
    if (!mounted) return;
    _player.addListener(_onPlayerTick);
    _bindMediaSession();
    await _player.play();
    _syncMediaSession(force: true);
  }

  Future<void> _onMediaSessionCommand(String cmd, Map<Object?, Object?> args) async {
    switch (cmd) {
      case 'play':
        await _playFromStartIfEnded();
      case 'pause':
        await _player.pause();
      case 'becomingNoisy':
        if (_player.value.isPlaying) await _player.pause();
      case 'stop':
        await _player.pause();
      case 'rewind':
        await _skipBy(const Duration(seconds: -10));
      case 'forward':
        await _skipBy(const Duration(seconds: 10));
      case 'seek':
        final ms = (args['positionMs'] as num?)?.toInt();
        if (ms != null) await _seekTo(Duration(milliseconds: ms));
    }
  }

  void _bindMediaSession() {
    if (_mediaHandlerBound || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _mediaHandlerBound = true;
    MediaSessionRouter.register('saved', _onMediaSessionCommand);
  }

  Future<void> _playFromStartIfEnded() async {
    final val = _player.value;
    final end = val.duration.inMilliseconds;
    if (val.isCompleted || (end > 0 && val.position.inMilliseconds >= end - 500)) {
      await _player.seekTo(Duration.zero);
    }
    await _player.play();
  }

  void _onPlayerTick() {
    if (!mounted) return;
    final val = _player.value;
    if (val.isPlaying != _lastMediaPlaying) {
      _resetTimer();
    }
    _syncMediaSession();
  }

  void _syncMediaSession({bool force = false}) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final val = _player.value;
    if (!val.isInitialized) return;
    final posMs = val.position.inMilliseconds;
    final durMs = val.duration.inMilliseconds;
    final changed =
        force ||
        _title != _lastMediaTitle ||
        val.isPlaying != _lastMediaPlaying ||
        durMs != _lastMediaDurMs ||
        (posMs - _lastMediaPosMs).abs() > 2500;
    if (!changed) return;
    _lastMediaTitle = _title;
    _lastMediaPlaying = val.isPlaying;
    _lastMediaDurMs = durMs;
    _lastMediaPosMs = posMs;
    unawaited(
      _mediaChannel
          .invokeMethod<void>('update', {
            'owner': 'saved',
            'title': _title,
            'playing': val.isPlaying,
            'isLive': false,
            'positionMs': posMs,
            'durationMs': durMs,
            'speed': _speed,
          })
          .catchError((Object _) {}),
    );
  }

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) {
        setState(() => _gestures = p.getBool('videoGestures') ?? true);
      }
    });
  }

  Future<void> _orient(String mode) async {
    try {
      await _channel.invokeMethod<void>('playerOrientation', {'mode': mode});
    } on MissingPluginException {
      // Non-Android.
    } on PlatformException {
      // Resizable hosts may decline rotation changes.
    }
  }

  void _setFull(bool full) {
    if (!widget.video) return;
    if (!full && _changedLight) unawaited(_light(null));
    setState(() {
      _fullscreen = full;
      _locked = false;
      _showOverlay = true;
      _scrubMs = null;
    });
    _resetTimer();
    unawaited(_orient(full ? 'full' : 'inline'));
  }

  void _resetTimer() {
    _controls?.cancel();
    if (!widget.video ||
        _locked ||
        !_showOverlay ||
        !_player.value.isPlaying ||
        _scrubMs != null) {
      return;
    }
    _controls = Timer(const Duration(seconds: 3), () {
      if (mounted && _player.value.isPlaying && _scrubMs == null) {
        setState(() => _showOverlay = false);
      }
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
      final value = await _channel.invokeMethod<int>('videoBrightness', {
        'step': step,
      });
      if (value != null && mounted) _notice('밝기 $value%');
    } on PlatformException {
      _notice('밝기를 조절하지 못했어요.');
    } on MissingPluginException {
      return;
    }
  }

  Future<void> _mediaVolume(double fraction, {bool start = false}) async {
    final request = ++_volumeRequest;
    try {
      final percent = await _channel.invokeMethod<int>('mediaVolume', {
        'start': start,
        'fraction': fraction,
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

  Future<void> _seekTo(Duration target) async {
    final maxMs = _player.value.duration.inMilliseconds;
    if (maxMs <= 0) return;
    final clamped = Duration(
      milliseconds: target.inMilliseconds.clamp(0, maxMs).toInt(),
    );
    await _player.seekTo(clamped);
    _syncMediaSession(force: true);
  }

  Future<void> _skipBy(Duration delta) =>
      _seekTo(_player.value.position + delta);

  Future<void> _cycleSpeed() async {
    final idx = _speeds.indexWhere((s) => (s - _speed).abs() < 0.05);
    final next = _speeds[(idx + 1) % _speeds.length];
    try {
      await _player.setPlaybackSpeed(next);
      if (!mounted) return;
      setState(() => _speed = next);
      _syncMediaSession(force: true);
    } catch (_) {
      if (mounted) _notice('재생 속도를 변경할 수 없어요.');
    }
  }

  // 5.26.203: PiP RemoteActions for the saved video player.
  AppState? _pipActionState;

  void _pauseChurchPlaybackOnce() {
    if (_pausedChurchPlayback) return;
    _pausedChurchPlayback = true;
    final playback = AppStateScope.maybeOf(context)?.playback;
    if (playback != null && playback.isPlaying) {
      scheduleMicrotask(() {
        if (playback.isPlaying) {
          unawaited(playback.togglePlayPause());
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pauseChurchPlaybackOnce();
    if (!widget.video) return;
    final state = AppStateScope.maybeOf(context);
    if (_pipActionState == null && state != null) {
      _pipActionState = state;
      state.registerPipActionTarget(_onPipAction);
      _player.addListener(_reportPipPlayback);
    }
  }

  void _reportPipPlayback() {
    _pipActionState?.reportPipPlaybackState(_player.value.isPlaying);
  }

  Future<void> _onPipAction(String action) async {
    switch (action) {
      case 'toggle':
        if (_player.value.isPlaying) {
          await _player.pause();
        } else {
          await _player.play();
        }
      case 'listen':
        // Saved video has no separate 듣기 모드: keep playing with the window closed.
        break;
      case 'stop':
        await _player.pause();
        if (mounted) Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    final pipState = _pipActionState;
    if (pipState != null) {
      _player.removeListener(_reportPipPlayback);
      pipState.unregisterPipActionTarget(_onPipAction);
      _pipActionState = null;
    }
    _controls?.cancel();
    _hide?.cancel();
    if (_changedLight) unawaited(_light(null));
    if (_fullscreen) unawaited(_orient('leave'));
    _player.removeListener(_onPlayerTick);
    if (_mediaHandlerBound) {
      _mediaHandlerBound = false;
      MediaSessionRouter.unregister('saved', _onMediaSessionCommand);
    }
    unawaited(
      _mediaChannel
          .invokeMethod<void>('clear', {'owner': 'saved'})
          .catchError((Object _) {}),
    );
    _player.dispose();
    super.dispose();
  }

  // 5.26.202: swipe the top header down to close (back button removed).
  double _dismissDy = 0;
  double _headerDrag = 0;

  Widget _swipeHeader(Widget header) {
    return GestureDetector(
      key: const ValueKey('saved-media-header-drag'),
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (d) {
        if (_fullscreen) return;
        _headerDrag += d.delta.dy;
        final dy = _headerDrag.clamp(0.0, 240.0);
        if (dy != _dismissDy) setState(() => _dismissDy = dy);
      },
      onVerticalDragEnd: (d) {
        if (_fullscreen) return;
        final close = _headerDrag >= 56 ||
            ((d.primaryVelocity ?? 0) >= 700 && _headerDrag > 12);
        _headerDrag = 0;
        if (close) {
          Navigator.of(context).maybePop();
        } else if (_dismissDy != 0) {
          setState(() => _dismissDy = 0);
        }
      },
      child: header,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;

    return PopScope<void>(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) {
          if (_locked) {
            setState(() {
              _locked = false;
              _showOverlay = true;
            });
            _resetTimer();
          } else {
            _setFull(false);
          }
        }
      },
      child: Scaffold(
        backgroundColor: _fullscreen ? Colors.black : c.canvas,
        body: Transform.translate(
          offset: Offset(0, _fullscreen ? 0 : _dismissDy),
          child: SafeArea(
          child: FutureBuilder<void>(
            future: _initialize,
            builder: (_, loading) {
              if (loading.hasError) {
                return Column(
                  children: [
                    _swipeHeader(
                      SanctuaryHeader(
                        title: _title,
                        onBack: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                    const Expanded(
                      child: Center(child: Text('저장 파일을 재생하지 못했어요.')),
                    ),
                  ],
                );
              }
              if (loading.connectionState != ConnectionState.done) {
                return Column(
                  children: [
                    _swipeHeader(
                      SanctuaryHeader(
                        title: _title,
                        onBack: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                    const Expanded(
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ],
                );
              }
              // 5.26.191: position ticks no longer rebuild the header, the list or
              // the video surface. Only the small control/label builders below listen
              // to the player value (see _playerTicks / _positionTicks).
              if (widget.video && _fullscreen) {
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _locked
                          ? () => _notice('화면이 잠겨 있어요. 오른쪽 위 잠금 해제를 눌러 주세요.')
                          : null,
                      child: AbsorbPointer(
                        absorbing: _locked,
                        child: _buildVideoStage(c),
                      ),
                    ),
                    if (_showOverlay && !_locked)
                      Positioned(
                        right: 64,
                        top: 6,
                        child: Material(
                          color: Colors.black54,
                          shape: const CircleBorder(),
                          child: IconButton(
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            tooltip: _gestures ? '제스처 끄기' : '제스처 켜기',
                            icon: Icon(
                              Icons.touch_app,
                              color: _gestures ? Colors.white : Colors.white38,
                            ),
                            onPressed: () async {
                              final enabled = !_gestures;
                              setState(() => _gestures = enabled);
                              _resetTimer();
                              _notice(enabled ? '제스처 켜짐' : '제스처 꺼짐');
                              final prefs =
                                  await SharedPreferences.getInstance();
                              await prefs.setBool('videoGestures', enabled);
                            },
                          ),
                        ),
                      ),
                    if (_locked)
                      Positioned(
                        right: 8,
                        top: 6,
                        child: Tooltip(
                          message: '화면 잠금 해제',
                          child: Material(
                            key: const ValueKey('saved-player-unlock-button'),
                            color: Colors.black.withValues(alpha: 0.78),
                            shape: StadiumBorder(
                              side: BorderSide(color: Colors.white.withValues(alpha: 0.7), width: 1.2),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  _locked = false;
                                  _showOverlay = true;
                                });
                                _resetTimer();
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
                      Positioned(
                        right: 8,
                        top: 6,
                        child: Material(
                          color: Colors.black54,
                          shape: const CircleBorder(),
                          child: IconButton(
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            tooltip: '화면 잠금',
                            icon: const Icon(
                              Icons.lock_open,
                              color: Colors.white,
                            ),
                            onPressed: () {
                              setState(() {
                                _locked = true;
                                _showOverlay = false;
                              });
                              _notice('화면이 잠겼어요. 오른쪽 위 잠금 해제를 누르면 풀려요.');
                            },
                          ),
                        ),
                      ),
                  ],
                );
              }

              return Column(
                children: [
                  _swipeHeader(
                    SanctuaryHeader(
                      title: _title,
                      onBack: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 820),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _playerTicks(
                                  child: widget.video
                                      ? ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            LogosGeometry.cardRadius,
                                          ),
                                          child: _aspectBox(
                                            child: _buildVideoStage(c),
                                          ),
                                        )
                                      : null,
                                  builder: (value, statusLabel, stableChild) =>
                                      Semantics(
                                        label: statusLabel,
                                        liveRegion: !value.isPlaying,
                                        child: widget.video
                                            ? stableChild!
                                            : SanctuaryCard(
                                                child: Column(
                                                  children: [
                                                    const SizedBox(height: 12),
                                                    Icon(
                                                      value.isCompleted
                                                          ? Icons
                                                                .check_circle_outline_rounded
                                                          : Icons
                                                                .headphones_rounded,
                                                      size: 64,
                                                      color: c.accent,
                                                    ),
                                                    const SizedBox(height: 12),
                                                    Text(
                                                      statusLabel,
                                                      style: TextStyle(
                                                        fontSize: 14,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: c.secondary,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),
                                                  ],
                                                ),
                                              ),
                                      ),
                                ),
                                const SizedBox(height: 14),
                                SanctuaryCard(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _positionTicks(
                                        (
                                          value,
                                          end,
                                          rawPos,
                                          displayPos,
                                        ) => Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            if (end > 0) ...[
                                              Slider(
                                                value: displayPos.toDouble(),
                                                max: end.toDouble(),
                                                onChanged: (ms) => setState(
                                                  () => _scrubMs = ms,
                                                ),
                                                onChangeEnd: (ms) async {
                                                  setState(
                                                    () => _scrubMs = null,
                                                  );
                                                  await _seekTo(
                                                    Duration(
                                                      milliseconds: ms.round(),
                                                    ),
                                                  );
                                                },
                                              ),
                                              Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                    ),
                                                child: Row(
                                                  children: [
                                                    Text(
                                                      formatDurationMs(
                                                        displayPos,
                                                      ),
                                                      style: TextStyle(
                                                        fontSize: 12.5,
                                                        color: c.secondary,
                                                      ),
                                                    ),
                                                    const Spacer(),
                                                    Text(
                                                      formatDurationMs(end),
                                                      style: TextStyle(
                                                        fontSize: 12.5,
                                                        color: c.secondary,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                            const SizedBox(height: 8),
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                if (end > 0)
                                                  IconButton(
                                                    tooltip: '10초 뒤로',
                                                    icon: const Icon(
                                                      Icons.replay_10_rounded,
                                                      size: 28,
                                                    ),
                                                    onPressed: () => _skipBy(
                                                      const Duration(
                                                        seconds: -10,
                                                      ),
                                                    ),
                                                  ),
                                                const SizedBox(width: 8),
                                                IconButton.filled(
                                                  tooltip: value.isPlaying
                                                      ? '일시정지'
                                                      : '재생',
                                                  icon: Icon(
                                                    value.isPlaying
                                                        ? Icons.pause_rounded
                                                        : Icons
                                                              .play_arrow_rounded,
                                                    size: 32,
                                                  ),
                                                  onPressed: () async {
                                                    if (value.isPlaying) {
                                                      await _player.pause();
                                                    } else {
                                                      await _playFromStartIfEnded();
                                                    }
                                                    _syncMediaSession(
                                                      force: true,
                                                    );
                                                  },
                                                ),
                                                const SizedBox(width: 8),
                                                if (end > 0)
                                                  IconButton(
                                                    tooltip: '10초 앞으로',
                                                    icon: const Icon(
                                                      Icons.forward_10_rounded,
                                                      size: 28,
                                                    ),
                                                    onPressed: () => _skipBy(
                                                      const Duration(
                                                        seconds: 10,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        alignment: WrapAlignment.center,
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: _cycleSpeed,
                                            icon: const Icon(
                                              Icons.speed_rounded,
                                              size: 18,
                                            ),
                                            label: Text(
                                              '${_speed.toStringAsFixed(_speed == 1.0 || _speed == 2.0 ? 1 : 2)}x',
                                            ),
                                          ),
                                          if (widget.video)
                                            OutlinedButton.icon(
                                              onPressed: () => _setFull(true),
                                              icon: const Icon(
                                                Icons.fullscreen_rounded,
                                                size: 18,
                                              ),
                                              label: const Text('전체화면'),
                                            ),
                                          if (widget.video &&
                                              state.capabilities.supportsPip &&
                                              state.playbackSettings.pipButton)
                                            OutlinedButton.icon(
                                              onPressed: () =>
                                                  state.nativeBridge.enterPip(),
                                              icon: const Icon(
                                                Icons
                                                    .picture_in_picture_alt_rounded,
                                                size: 18,
                                              ),
                                              label: const Text('작은 화면'),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      if (!widget.video &&
                                          _player.value.duration >
                                              Duration.zero) ...[
                                        OutlinedButton.icon(
                                          icon: const Icon(Icons.content_cut),
                                          label: const Text('파형·구간 편집'),
                                          onPressed: () async {
                                            await _player.pause();
                                            if (!context.mounted) return;
                                            await Navigator.of(context)
                                                .push<void>(
                                                  MaterialPageRoute(
                                                    builder: (_) => AudioEditor(
                                                      uri: widget.uri,
                                                      title: widget.title,
                                                      duration: _player
                                                          .value
                                                          .duration
                                                          .inMilliseconds,
                                                    ),
                                                  ),
                                                );
                                          },
                                        ),
                                        const SizedBox(height: 8),
                                      ],
                                      OutlinedButton.icon(
                                        key: const ValueKey(
                                          'saved-file-actions',
                                        ),
                                        icon: const Icon(Icons.more_horiz),
                                        label: const Text('이름 변경·공유·다른 앱으로 열기'),
                                        onPressed: () async {
                                          await _player.pause();
                                          if (!context.mounted) return;
                                          final action =
                                              await showModalBottomSheet<
                                                String
                                              >(
                                                context: context,
                                                builder: (sheet) => SafeArea(
                                                  child: Column(
                                                    key: const ValueKey(
                                                      'saved-file-actions-sheet',
                                                    ),
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      ListTile(
                                                        key: const ValueKey(
                                                          'saved-action-rename',
                                                        ),
                                                        minTileHeight: 48,
                                                        leading: const Icon(
                                                          Icons.edit_outlined,
                                                        ),
                                                        title: const Text(
                                                          '이름 변경',
                                                        ),
                                                        onTap: () =>
                                                            Navigator.pop(
                                                              sheet,
                                                              'rename',
                                                            ),
                                                      ),
                                                      ListTile(
                                                        key: const ValueKey(
                                                          'saved-action-share',
                                                        ),
                                                        minTileHeight: 48,
                                                        leading: const Icon(
                                                          Icons.share_outlined,
                                                        ),
                                                        title: const Text('공유'),
                                                        onTap: () =>
                                                            Navigator.pop(
                                                              sheet,
                                                              'share',
                                                            ),
                                                      ),
                                                      ListTile(
                                                        key: const ValueKey(
                                                          'saved-action-open',
                                                        ),
                                                        minTileHeight: 48,
                                                        leading: const Icon(
                                                          Icons
                                                              .open_in_new_rounded,
                                                        ),
                                                        title: const Text(
                                                          '다른 앱으로 열기',
                                                        ),
                                                        onTap: () =>
                                                            Navigator.pop(
                                                              sheet,
                                                              'open',
                                                            ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                          if (action == null ||
                                              !context.mounted) {
                                            return;
                                          }
                                          if (action == 'rename') {
                                            final renamed =
                                                await showRenameRecordingDialog(
                                                  context,
                                                  uri: widget.uri.toString(),
                                                  currentName: _title,
                                                );
                                            if (renamed && mounted) {
                                              final rows = await state
                                                  .nativeBridge
                                                  .listRecordings();
                                              final match = rows?.where(
                                                (row) =>
                                                    row['uri']?.toString() ==
                                                    widget.uri.toString(),
                                              );
                                              final name =
                                                  match == null || match.isEmpty
                                                  ? null
                                                  : match.first['name']
                                                        ?.toString();
                                              if (name != null &&
                                                  name.isNotEmpty &&
                                                  mounted) {
                                                setState(() => _title = name);
                                                _syncMediaSession(force: true);
                                              }
                                            }
                                          } else if (action == 'share') {
                                            await phonePage(
                                              context,
                                              'shareSaved',
                                              uri: widget.uri,
                                              title: _title,
                                            );
                                          } else if (action == 'open') {
                                            await openSavedExternally(
                                              context,
                                              widget.uri,
                                              title: _title,
                                            );
                                          }
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        ),
      ),
    );
  }

  int get _endMs => _player.value.duration.inMilliseconds;

  int get _rawPosMs {
    final end = _endMs;
    return _player.value.position.inMilliseconds
        .clamp(0, end > 0 ? end : 1 << 30)
        .toInt();
  }

  /// 5.26.191: rebuilds only [builder] on player value changes; [child] (the
  /// video surface subtree) is kept as-is across position ticks.
  Widget _playerTicks({
    Widget? child,
    required Widget Function(
      VideoPlayerValue value,
      String statusLabel,
      Widget? child,
    )
    builder,
  }) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: _player,
      child: child,
      builder: (_, value, stableChild) {
        final statusLabel = widget.video
            ? (value.isPlaying ? '영상 정상 재생 중. 저장 영상 재생 중' : '저장 영상 일시정지')
            : (value.isCompleted
                  ? '녹음 재생 완료'
                  : (value.isPlaying ? '녹음 재생 중' : '녹음 일시정지'));
        return builder(value, statusLabel, stableChild);
      },
    );
  }

  /// 5.26.191: position/playing-dependent controls only (sliders, times, play icon).
  Widget _positionTicks(
    Widget Function(VideoPlayerValue value, int end, int rawPos, int displayPos)
    builder,
  ) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: _player,
      builder: (_, value, _) {
        final end = value.duration.inMilliseconds;
        final rawPos = value.position.inMilliseconds
            .clamp(0, end > 0 ? end : 1 << 30)
            .toInt();
        final displayPos = (_scrubMs?.round() ?? rawPos)
            .clamp(0, end > 0 ? end : 1 << 30)
            .toInt();
        return builder(value, end, rawPos, displayPos);
      },
    );
  }

  /// Keeps the video box ratio in sync without rebuilding the surface widget.
  Widget _aspectBox({required Widget child}) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: _player,
      child: child,
      builder: (_, value, stableChild) => AspectRatio(
        aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
        child: stableChild,
      ),
    );
  }

  Widget _buildVideoStage(LogosColors c) {
    final gestureMode = _fullscreen && _gestures && !_locked;
    final allowDrag = !_locked && (!_fullscreen || _gestures);
    // Handlers below are attached whenever the gesture mode allows seeking and
    // check the duration (_endMs) at gesture time, so the stage itself never
    // needs to rebuild on position ticks.
    final canSeek = gestureMode;

    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _locked
            ? null
            : () {
                setState(() => _showOverlay = !_showOverlay);
                _resetTimer();
              },
        onDoubleTapDown: canSeek
            ? (d) {
                if (_endMs <= 0) return;
                _jump = d.localPosition.dx < box.maxWidth / 2 ? -10 : 10;
              }
            : null,
        onDoubleTap: canSeek
            ? () {
                if (_endMs <= 0) return;
                unawaited(_skipBy(Duration(seconds: _jump)));
                _notice(_jump < 0 ? '10초 뒤로' : '10초 앞으로');
              }
            : null,
        onHorizontalDragStart: canSeek
            ? (_) {
                if (_endMs <= 0) return;
                _controls?.cancel();
                _seekStart = _rawPosMs.toDouble();
                _seekDelta = 0;
              }
            : null,
        onHorizontalDragUpdate: canSeek
            ? (d) {
                final end = _endMs;
                if (end <= 0) return;
                _seekDelta += d.delta.dx / box.maxWidth * end.clamp(1, 120000);
                _scrubMs = (_seekStart + _seekDelta).clamp(0.0, end.toDouble());
                _notice(formatDurationMs(_scrubMs!.round()));
              }
            : null,
        onHorizontalDragCancel: canSeek
            ? () {
                setState(() => _scrubMs = null);
                _resetTimer();
              }
            : null,
        onHorizontalDragEnd: canSeek
            ? (_) {
                final target = _scrubMs;
                setState(() => _scrubMs = null);
                _resetTimer();
                if (target != null) {
                  unawaited(_seekTo(Duration(milliseconds: target.round())));
                }
              }
            : null,
        onVerticalDragStart: allowDrag
            ? (d) {
                _vertical = 0;
                final x = d.localPosition.dx / box.maxWidth;
                _centerDrag = !_fullscreen || (x >= .38 && x <= .62);
                _left = x < .5;
                if (!_centerDrag && !_left) {
                  unawaited(_mediaVolume(0, start: true));
                }
              }
            : null,
        onVerticalDragUpdate: allowDrag
            ? (d) {
                _vertical += d.delta.dy;
                if (_centerDrag) return;
                if (_left) {
                  unawaited(_light(-d.delta.dy / box.maxHeight));
                } else {
                  unawaited(_mediaVolume(-_vertical / box.maxHeight));
                }
              }
            : null,
        onVerticalDragEnd: allowDrag
            ? (d) {
                if (!_centerDrag) return;
                final delta =
                    _vertical + (d.primaryVelocity ?? 0).clamp(-800, 800) * .05;
                if (!_fullscreen && delta <= -36) {
                  _setFull(true);
                } else if (_fullscreen && delta >= 36) {
                  _setFull(false);
                }
              }
            : null,
        child: Container(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: _aspectBox(
                  child: RepaintBoundary(
                    child: VideoPlayer(_player, key: ObjectKey(_player)),
                  ),
                ),
              ),
              if (_showOverlay)
                _positionTicks(
                  (value, end, rawPos, displayPos) => Center(
                    child: Container(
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
                          if (end > 0)
                            IconButton(
                              tooltip: '10초 뒤로',
                              onPressed: () =>
                                  _skipBy(const Duration(seconds: -10)),
                              icon: const Icon(
                                Icons.replay_10_rounded,
                                color: Colors.white,
                                size: 28,
                              ),
                            ),
                          IconButton(
                            tooltip: value.isPlaying ? '일시정지' : '재생',
                            onPressed: () async {
                              if (value.isPlaying) {
                                await _player.pause();
                              } else {
                                await _playFromStartIfEnded();
                              }
                              _syncMediaSession(force: true);
                            },
                            icon: Icon(
                              value.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 36,
                            ),
                          ),
                          if (end > 0)
                            IconButton(
                              tooltip: '10초 앞으로',
                              onPressed: () =>
                                  _skipBy(const Duration(seconds: 10)),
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
                ),
              if (_showOverlay)
                _positionTicks(
                  (value, end, rawPos, displayPos) => Positioned(
                    left: 10,
                    right: 10,
                    bottom: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.overlay.withValues(alpha: 0.64),
                        borderRadius: BorderRadius.circular(
                          LogosGeometry.buttonRadius,
                        ),
                      ),
                      child: Row(
                        children: [
                          Text(
                            formatDurationMs(displayPos),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white,
                            ),
                          ),
                          Expanded(
                            child: Slider(
                              value: end > 0 ? displayPos.toDouble() : 0,
                              max: end > 0 ? end.toDouble() : 1,
                              activeColor: c.liveDot,
                              inactiveColor: Colors.white.withValues(
                                alpha: 0.25,
                              ),
                              onChanged: end > 0
                                  ? (ms) => setState(() => _scrubMs = ms)
                                  : null,
                              onChangeEnd: end > 0
                                  ? (ms) async {
                                      setState(() => _scrubMs = null);
                                      _resetTimer();
                                      await _seekTo(
                                        Duration(milliseconds: ms.round()),
                                      );
                                    }
                                  : null,
                            ),
                          ),
                          Text(
                            end > 0 ? formatDurationMs(end) : '–:––',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.8),
                            ),
                          ),
                          IconButton(
                            onPressed: () => _setFull(!_fullscreen),
                            tooltip: _fullscreen ? '기본 화면' : '전체화면',
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              _fullscreen
                                  ? Icons.fullscreen_exit_rounded
                                  : Icons.fullscreen_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_fullscreen && _showOverlay)
                Positioned(
                  top: 6,
                  left: 6,
                  child: IconButton(
                    onPressed: () => _setFull(false),
                    tooltip: '전체화면 닫기',
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                  ),
                ),
              if (_hint != null)
                IgnorePointer(
                  child: Center(
                    child: Container(
                      color: Colors.black87,
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        _hint!,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
