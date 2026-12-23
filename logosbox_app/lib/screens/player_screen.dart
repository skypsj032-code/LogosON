import 'dart:async';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'phone_features.dart';
import 'playlists_screen.dart';
import 'media_tools.dart';
import 'scheduled_audio.dart';
import 'sermon_browser_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/live_engine.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/live_capture_control.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  bool _showOverlay = true;
  bool _fullscreen = false;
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

  void _resetTimer() {
    _controls?.cancel();
    if (_locked || !_showOverlay || !_controlsPlaying || _scrubMs != null) return;
    _controls = Timer(const Duration(seconds: 3), () {
      if (mounted && _controlsPlaying && _scrubMs == null) {
        setState(() => _showOverlay = false);
      }
    });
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
    unawaited(_orient(full ? 'full' : 'inline'));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final playback = AppStateScope.of(context).playback;
    if (_session != playback.playbackGeneration) {
      _session = playback.playbackGeneration;
      _zoom = 1;
      _lastJump = null;
      _releaseSpeed = null;
      _relatedExpanded = false;
    }
    _ensureFallbackVideos(AppStateScope.of(context));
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
    _maybeScheduleAutoRecord(AppStateScope.of(context));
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

  List<VideoItem> _buildRelatedVideos(VideoItem current, List<VideoItem> playlist) {
    final seenKeys = <String>{current.resumeKey};
    final seenUrls = <String>{if (current.url.isNotEmpty) current.url};
    final result = <VideoItem>[];

    void addIfNew(VideoItem item) {
      if (item.url.isEmpty) return;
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
                Row(
                  children: [
                    Text(
                      '관련 영상',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                    const Spacer(),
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
                      child: const Text('예배 다시보기 열기'),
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
    final hasResume = resume != null && resume.positionMs > 1000;

    return InkWell(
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
                  Row(
                    children: [
                      if (hasResume) ...[
                        Text(
                          '이어보기 ${formatDurationMs(resume.positionMs)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: c.accent,
                          ),
                        ),
                        if (item.date.isNotEmpty || item.category.isNotEmpty)
                          Text(' · ', style: TextStyle(fontSize: 12, color: c.tertiary)),
                      ],
                      Flexible(
                        child: Text(
                          [
                            if (item.date.isNotEmpty) item.date,
                            if (item.category.isNotEmpty) item.category,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.secondary),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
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
        (kind != 'audio' && kind != 'video')) {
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

  @override
  void initState() {
    super.initState();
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
    _controls?.cancel();
    _hide?.cancel();
    _autoRecordTimer?.cancel();
    _endBoost();
    unawaited(_orient('leave'));
    super.dispose();
  }

  static const _speeds = [0.75, 1.0, 1.25, 1.5, 2.0];

  Future<void> _cycleSpeed(AppState state) async {
    final current = state.playback.speed;
    final idx = _speeds.indexWhere((s) => (s - current).abs() < 0.05);
    final next = _speeds[(idx + 1) % _speeds.length];
    await state.playback.setSpeed(next);
  }

  Future<void> _openExternally(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    final playback = AppStateScope.of(context).playback;
    final ctrl = playback.controller;
    final wasPlaying = ctrl?.value.isPlaying == true;
    if (wasPlaying) await ctrl?.pause();
    if (!mounted || playback.controller != ctrl) return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on PlatformException {
      // Restore playback when Android cannot resolve the link.
    }
    if (!mounted || playback.controller != ctrl) return;
    if (wasPlaying) await ctrl?.play();
    _notice('외부 앱을 열 수 없어요.');
  }

  Future<void> _tools(AppState state) async {
    final p = state.playback;
    final ctrl = p.controller;
    final source = p.liveAudioSource;
    _controls?.cancel();
    await showModalBottomSheet<void>(context: context, isScrollControlled:true, builder: (sheet) =>
      SafeArea(child:SingleChildScrollView(padding:const EdgeInsets.all(18),child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (p.isLive && source != null && state.capabilities.sdkInt >= 29)
            LiveCaptureControl(source:source),
          if (!p.isLive && p.duration > Duration.zero)
            ListTile(leading:const Icon(Icons.repeat), title:Text(p.repeatStart==null?'반복 시작점 A 지정':p.repeatEnd==null?'반복 끝점 B 지정':'구간 반복 해제'),
              onTap: () {Navigator.pop(sheet);_notice(p.markRepeat());}),
          if (_zoom > 1)
            ListTile(title: const Text('원래 크기로'), onTap:(){Navigator.pop(sheet);setState(()=>_zoom=1);}),
          const Text('취침 타이머 · 마지막 15초 동안 소리가 작아져요'),
          Wrap(children: [for(final n in [15,30,60,90,0])
            TextButton(onPressed:(){Navigator.pop(sheet);p.sleepAfter(n);_notice(n==0?'타이머 해제':'$n분 뒤 재생 종료');}, child:Text(n==0?'해제':'$n분'))]),
          if (!p.audioOnly && ctrl != null) ...[
            const Text('화질 상한 · 방송에서 제공하는 화질에 따라 달라져요'),
            Wrap(children:[for(final height in [0,360,480,720,1080])
              TextButton(child:Text(height==0?'자동':'${height}p'),onPressed:() async {
                Navigator.pop(sheet);
                try {
                  if (ctrl is AndroidLiveController) {
                    await ctrl.limitHeight(height);
                  } else if (height == 0) {
                    await ctrl.selectVideoTrack(null);
                  } else {
                    final tracks = (await ctrl.getVideoTracks()).where((t)=>t.height!=null && t.height!<=height).toList()
                      ..sort((a,b)=>b.height!.compareTo(a.height!));
                    if (tracks.isEmpty) { _notice('선택 가능한 화질이 없어요.'); return; }
                    await ctrl.selectVideoTrack(tracks.first);
                  }
                  _notice(height==0?'자동 화질':'최대 ${height}p');
                } catch (_) { _notice('이 영상은 화질을 변경할 수 없어요.'); }
              })]),
          ],
        ]))));
    if(mounted) _resetTimer();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final playback = state.playback;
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
                child: Text('재생 중인 영상이 없습니다.'),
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
      onLongPressStart: canSeek ? (_) {
        if (_pinching) return;
        final original = playback.speed;
        _releaseSpeed = () {
          if (playback.controller == ctrl) unawaited(ctrl.setPlaybackSpeed(original));
        };
        unawaited(ctrl.setPlaybackSpeed(2));
        _notice('2배속');
      } : null,
      onLongPressEnd: canSeek ? (_) => _endBoost() : null,
      onLongPressCancel: canSeek ? _endBoost : null,
      onDoubleTapDown: gestureMode && seekable && !playback.isLive
        ? (d) => _jump = d.localPosition.dx < box.maxWidth/2 ? -10 : 10 : null,
      onDoubleTap: gestureMode && seekable && !playback.isLive ? () {
        if (_pinching) return;
        final now = DateTime.now();
        final again = _lastJump != null && now.difference(_lastJump!).inMilliseconds < 1100 && _jumpTotal.sign == _jump.sign;
        _jumpTotal = again ? _jumpTotal + _jump : _jump;
        _lastJump = now;
        playback.skipBy(Duration(seconds: _jump));
        _notice('${_jumpTotal.abs()}초 ${_jump < 0 ? "뒤로" : "앞으로"}');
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
        }
      } : null,
      onTap: _locked ? null : () {
        setState(() => _showOverlay = !_showOverlay);
        _resetTimer();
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
              Center(
                child: AspectRatio(
                  aspectRatio: ctrl.value.aspectRatio > 0
                      ? ctrl.value.aspectRatio
                      : 16 / 9,
                  child: Transform.scale(scale: _zoom,child: playbackSurface(ctrl)),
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
                        icon: Icon(
                          failed ? Icons.refresh : playback.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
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
            if (_showOverlay)
              Positioned(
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
                        playback.isLive
                            ? 'LIVE'
                            : formatDurationMs(
                                displayPosMs,
                              ),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      if (!playback.isLive) ...[
                        Expanded(
                          child: Slider(
                            value: durMs > 0 ? displayPosMs.toDouble() : 0.0,
                            max: durMs > 0
                                ? durMs.toDouble()
                                : 1,
                            activeColor: c.liveDot,
                            inactiveColor: Colors.white
                                .withValues(alpha: 0.25),
                            onChanged: seekable
                                ? (val) => setState(
                                    () => _scrubMs = val,
                                  )
                                : null,
                            onChangeEnd: seekable
                                ? (val) async {
                                    setState(
                                      () => _scrubMs = null,
                                    );
                                    _resetTimer();
                                    await playback.seekTo(
                                      Duration(
                                        milliseconds:
                                            val.round(),
                                      ),
                                    );
                                  }
                                : null,
                          ),
                        ),
                        Text(
                          durMs > 0 ? formatDurationMs(durMs) : '–:––',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white
                                .withValues(alpha: 0.8),
                          ),
                        ),
                      ] else
                        const Spacer(),
                      IconButton(
                        onPressed: () => _setFull(!_fullscreen),
                        tooltip: _fullscreen
                            ? '기본 화면'
                            : '전체화면',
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
            if (_fullscreen && _showOverlay && !_locked)
              Positioned(top: 6, left: 58, child: IconButton(
                tooltip: '재생 도구', icon: const Icon(Icons.tune,color: Colors.white),
                onPressed: () => _tools(state))),
            if (_fullscreen && _showOverlay)
                  Positioned(top: 6, left: 6, child: IconButton(
                    onPressed: () => _setFull(false),
                    tooltip: '전체화면 닫기',
                    icon: const Icon(Icons.arrow_back, color: Colors.white),
                  )),
                if (_hint != null)
              IgnorePointer(child: Center(child: Container(
                color: Colors.black87, padding: const EdgeInsets.all(10),
                child: Text(_hint!,style: const TextStyle(color: Colors.white))))),
            if (_fullscreen && playback.autoplaySeconds != null && playback.nextVideo != null)
              Center(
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
          ],
        ),
      ),
    )));

    final header = SizedBox(
      height: 52,
      child: Row(children: [
        IconButton(
          onPressed: () async {
            await state.refreshResumeMap();
            if (context.mounted) {
              Navigator.of(context).maybePop();
            }
          },
          tooltip: '닫기',
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 28,
            color: Colors.white,
          ),
        ),
        Expanded(child: Text(
          playback.isLive ? '라이브' : playback.audioOnly ? '듣기 모드' : '다시보기',
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        )),
        if (!playback.isLive && state.capabilities.sdkInt >= 26)
          IconButton(
            tooltip: '예약 재생',
            onPressed: () => scheduleAudio(context, video.title, video.url),
            icon: const Icon(Icons.alarm, color: Colors.white, size: 20),
          ),
        if (!playback.isLive)
          TextButton(
            onPressed: () => _cycleSpeed(state),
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
        if (state.capabilities.supportsPip &&
            state.playbackSettings.pipButton &&
            !playback.audioOnly &&
            ready)
          IconButton(
            onPressed: () async {
              final entered = await state.nativeBridge.enterPip();
              if (entered || !context.mounted) return;
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(
                    content: Text('작은 화면으로 전환하지 못했어요. 앱 설정에서 작은 화면 권한을 확인해 주세요.'),
                  ),
                );
            },
            tooltip: '작은 화면(PIP)',
            icon: const Icon(
              Icons.picture_in_picture_alt_rounded,
              size: 20,
              color: Colors.white,
            ),
          ),
        const SizedBox(width: 4),
      ]),
    );

    final details = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: SanctuaryCard(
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
            if (video.date.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                video.date,
                style: TextStyle(
                  fontSize: 13,
                  color: c.secondary,
                ),
              ),
            ],
            if (playback.videoSwitchFailed && playback.errorMessage == null)
              const Text('영상을 불러오지 못했어요. 듣기 모드를 유지합니다.'),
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
                child: Text(
                  playback.errorMessage!,
                  style: TextStyle(
                    fontSize: 13,
                    color: c.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: playback.toggleAudioOnly,
                    icon: Icon(
                      playback.audioOnly
                          ? Icons.videocam_rounded
                          : Icons.headphones_rounded,
                      size: 18,
                    ),
                    label: Text(
                      playback.audioOnly
                          ? '영상 보기'
                          : '듣기 모드',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        _openExternally(video.url),
                    icon: const Icon(
                      Icons.open_in_new_rounded,
                      size: 18,
                    ),
                    label: const Text('외부 열기'),
                  ),
                ),
              ],
            ),
            if (!playback.isLive) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => queueDirectDownload(context, video, audio: false),
                      icon: const Icon(Icons.download_rounded, size: 17),
                      label: const Text('영상 받기'),
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                        minimumSize: const Size(0, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => queueDirectDownload(context, video, audio: true),
                      icon: const Icon(Icons.audiotrack_rounded, size: 17),
                      label: const Text('음성 받기'),
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                        minimumSize: const Size(0, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (!playback.isLive && !playback.audioOnly) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => showAddToPlaylistSheet(context, video),
                  icon: const Icon(Icons.playlist_add_rounded, size: 18),
                  label: const Text('재생목록에 추가'),
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, 48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (!playback.isLive &&
                (playback.previousVideo != null || playback.nextVideo != null)) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.surfaceMuted,
                  borderRadius: BorderRadius.circular(LogosGeometry.subCardRadius),
                  border: Border.all(color: c.separator),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (playback.nextVideo != null) ...[
                      Text(
                        playback.autoplaySeconds != null
                            ? '${playback.autoplaySeconds}초 뒤 다음 ${playback.audioOnly ? "듣기" : "영상"} 자동 재생'
                            : (playback.audioOnly ? '다음 듣기' : '다음 영상'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: playback.autoplaySeconds != null ? c.accent : c.secondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        playback.nextVideo!.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (playback.autoplaySeconds != null) ...[
                            Expanded(
                              child: OutlinedButton(
                                onPressed: playback.cancelAutoplay,
                                child: const Text('취소'),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () => playback.playNext(),
                              icon: const Icon(Icons.skip_next_rounded, size: 18),
                              label: const Text('지금 재생'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (playback.previousVideo != null) ...[
                      if (playback.nextVideo != null) const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => playback.playPrevious(),
                          icon: const Icon(Icons.skip_previous_rounded, size: 18),
                          label: Text(
                            '이전 영상 · ${playback.previousVideo!.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (ready)
              TextButton.icon(onPressed: () => _tools(state), icon: const Icon(Icons.tune), label: const Text('재생 도구')),
            if (state.capabilities.sdkInt >= 29 && captureSource != null)
              LiveCaptureControl(key: ValueKey(captureSource), source: captureSource),
            if (!playback.isLive && state.capabilities.sdkInt >= 24)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                leading: const Icon(Icons.download),
                title: const Text('오프라인 저장'),
                children: [
                  SizedBox(width: double.infinity, child: OutlinedButton(
                    onPressed: () => queueMedia(context, video),
                    child: const Text('영상·음성 받기 (백그라운드)'),
                  )),
                  if (state.capabilities.sdkInt >= 29) ...[
                    const SizedBox(height: 8),
                    SizedBox(width: double.infinity, child: OfflineButton(
                      key: ValueKey(video.url), url: video.url, title: video.title)),
                  ],
                ],
              ),
          ]),
        ),
      ),
    );

    return PopScope<void>(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) {
          if (_locked) {
            setState(() { _locked = false; _showOverlay = true; });
            _resetTimer();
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
            child: _fullscreen
              ? Stack(fit: StackFit.expand, children: [
                  AbsorbPointer(absorbing: _locked, child: stage),
                  if (_showOverlay && !_locked && !playback.audioOnly)
                    Positioned(right: 64, top: 6, child: Material(
                      color: Colors.black54, shape: const CircleBorder(),
                      child: IconButton(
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
                  if (_locked || _showOverlay)
                    Positioned(right: 8, top: 6, child: Material(
                      color: Colors.black54, shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: _locked ? '화면 잠금 해제' : '화면 잠금',
                        icon: Icon(_locked ? Icons.lock : Icons.lock_open, color: Colors.white),
                        onPressed: () {
                          setState(() { _locked = !_locked; _showOverlay = !_locked; });
                          _resetTimer();
                        },
                      ),
                    )),
                ])
              : LayoutBuilder(builder: (context, box) {
                  final short = box.maxHeight < 440;
                  final player = Center(child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 860,
                      maxHeight: (box.maxHeight * (short ? 0.68 : 0.52)).clamp(160.0,440.0).toDouble(),
                    ),
                    child: AspectRatio(aspectRatio: 16/9, child: stage),
                  ));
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
            child: thumbnail.isNotEmpty
                ? Image.network(
                    thumbnail,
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
