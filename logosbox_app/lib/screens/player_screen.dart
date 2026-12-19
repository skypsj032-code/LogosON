import 'dart:async';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'phone_features.dart';
import 'media_tools.dart';
import 'scheduled_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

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
  double _level = 1;
  String? _hint;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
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
    _hide?.cancel();
    if (_changedLight) unawaited(_light(null));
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
    await launchUrl(uri, mode: LaunchMode.externalApplication);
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
    final ready = ctrl != null && ctrl.value.isInitialized;
    final allowDrag = _fullscreen && !_locked && _gestures && ready &&
        !playback.audioOnly && state.capabilities.sdkInt >= 24;
    final durMs = playback.duration.inMilliseconds;
    final rawPosMs = playback.position.inMilliseconds;
    final displayPosMs =
        (_scrubMs?.round() ?? rawPosMs).clamp(0, durMs > 0 ? durMs : 1 << 30);

    return Scaffold(
      backgroundColor: _fullscreen ? c.overlay : c.canvas,
      body: Stack(fit: StackFit.expand, children: [
        AbsorbPointer(absorbing: _locked, child: Column(
        children: [
          Container(
            color: c.overlay,
            child: SafeArea(
              bottom: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 52,
                    child: Row(
                      children: [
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
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                video.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                playback.isLive
                                    ? '실시간 방송'
                                    : (video.date.isNotEmpty
                                        ? video.date
                                        : '말씀·찬양'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.white.withValues(alpha: 0.72),
                                ),
                              ),
                            ],
                          ),
                        ),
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
                              minimumSize: const Size(48, 36),
                            ),
                            child: Text(
                              '${playback.speed.toStringAsFixed(playback.speed == 1.0 || playback.speed == 2.0 ? 1 : 2)}x',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if (state.capabilities.supportsPip)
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
                      ],
                    ),
                  ),
                  Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: _fullscreen ? double.infinity : 860,
                        maxHeight: _fullscreen
                            ? MediaQuery.sizeOf(context).height - 120
                            : 440,
                      ),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: LayoutBuilder(builder: (context, box) => GestureDetector(
                          onDoubleTapDown: _gestures && !_locked && ready && !playback.isLive
                            ? (d) => _jump = d.localPosition.dx < box.maxWidth/2 ? -10 : 10 : null,
                          onDoubleTap: _gestures && !_locked && ready && !playback.isLive ? () {
                            playback.skipBy(Duration(seconds: _jump));
                            _notice(_jump < 0 ? '10초 뒤로' : '10초 앞으로');
                          } : null,
                          onVerticalDragStart: allowDrag ? (d) {
                            _left = d.localPosition.dx < box.maxWidth/2;
                            _level = ctrl?.value.volume ?? 1.0;
                          } : null,
                          onVerticalDragUpdate: allowDrag ? (d) {
                            final step = -d.delta.dy / box.maxHeight;
                            if (_left) {
                              _light(step);
                            } else {
                              _level = (_level + step).clamp(0.0,1.0).toDouble();
                              ctrl?.setVolume(_level);
                              _notice('영상 소리 ${(_level * 100).round()}%');
                            }
                          } : null,
                          onTap: _locked ? null : () =>
                              setState(() => _showOverlay = !_showOverlay),
                          child: Container(
                            color: Colors.black,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (playback.audioOnly)
                                  _ListenStage(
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
                                      child: VideoPlayer(ctrl),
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
                                    color: c.overlay.withValues(alpha: 0.36),
                                  ),
                                if (_showOverlay)
                                  Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.overlay.withValues(alpha: 0.78),
                                        borderRadius: BorderRadius.circular(
                                          LogosGeometry.cardRadius,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (!playback.isLive)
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
                                            onPressed: playback.togglePlayPause,
                                            tooltip: playback.isPlaying
                                                ? '일시정지'
                                                : '재생',
                                            icon: Icon(
                                              playback.isPlaying
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              color: Colors.white,
                                              size: 36,
                                            ),
                                          ),
                                          if (!playback.isLive)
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
                                    bottom: 8,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.overlay.withValues(alpha: 0.84),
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
                                                value: durMs > 0
                                                    ? displayPosMs
                                                        .toDouble()
                                                        .clamp(
                                                          0,
                                                          durMs.toDouble(),
                                                        )
                                                    : 0,
                                                max: durMs > 0
                                                    ? durMs.toDouble()
                                                    : 1,
                                                activeColor: c.liveDot,
                                                inactiveColor: Colors.white
                                                    .withValues(alpha: 0.25),
                                                onChanged: durMs > 0
                                                    ? (val) => setState(
                                                        () => _scrubMs = val,
                                                      )
                                                    : null,
                                                onChangeEnd: durMs > 0
                                                    ? (val) async {
                                                        setState(
                                                          () => _scrubMs = null,
                                                        );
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
                                              formatDurationMs(durMs),
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: Colors.white
                                                    .withValues(alpha: 0.8),
                                              ),
                                            ),
                                          ] else
                                            const Spacer(),
                                          IconButton(
                                            onPressed: () {
                                              if (_changedLight) _light(null);
                                              setState(() => _fullscreen = !_fullscreen);
                                            },
                                            tooltip: _fullscreen
                                                ? '기본 화면'
                                                : '전체화면',
                                            constraints: const BoxConstraints(
                                              minWidth: 36,
                                              minHeight: 36,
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
                                if (_hint != null)
                                  IgnorePointer(child: Center(child: Container(
                                    color: Colors.black87, padding: const EdgeInsets.all(10),
                                    child: Text(_hint!,style: const TextStyle(color: Colors.white))))),
                              ],
                            ),
                          ),
                        )),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!_fullscreen)
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: SanctuaryCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                SanctuaryStatusBadge(
                                  label: playback.isLive
                                      ? '실시간 방송'
                                      : (playback.audioOnly
                                          ? '듣기 모드'
                                          : '영상 재생'),
                                  highlighted: playback.isLive ||
                                      playback.audioOnly,
                                  showDot: playback.isLive,
                                ),
                                if (video.category.isNotEmpty)
                                  SanctuaryStatusBadge(label: video.category),
                              ],
                            ),
                            const SizedBox(height: 12),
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
                                          ? '영상으로 돌아가기'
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
                            SwitchListTile(
                              title: const Text('재생 제스처'),
                              subtitle: const Text('두 번 눌러 10초 이동 · 전체화면 왼쪽 밝기, 오른쪽 소리'),
                              value: _gestures,
                              onChanged: (value) async {
                                setState(() => _gestures = value);
                                final prefs = await SharedPreferences.getInstance();
                                await prefs.setBool('videoGestures',value);
                              },
                            ),
                            if (state.capabilities.sdkInt >= 24)
                              OutlinedButton.icon(
                                onPressed: () => phonePage(context, 'player'),
                                icon: const Icon(Icons.fullscreen),
                                label: const Text('고급 플레이어 · 제스처와 화면 잠금'),
                              ),
                            if (!playback.isLive && state.capabilities.sdkInt >= 24)
                              OutlinedButton.icon(
                                onPressed: () => queueMedia(context, video),
                                icon: const Icon(Icons.download),
                                label: const Text('백그라운드 다운로드'),
                              ),
                            if (!playback.isLive && state.capabilities.sdkInt >= 29)
                              OfflineButton(key: ValueKey(video.url), url: video.url, title: video.title),
                            if (state.capabilities.sdkInt >= 29 && captureSource != null)
                              LiveCaptureControl(key: ValueKey(captureSource), source: captureSource),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
        )),
        if (_fullscreen && (_locked || _showOverlay))
          Positioned(left: 8, top: 60, child: SafeArea(child: Material(
            color: Colors.black54, shape: const CircleBorder(),
            child: IconButton(
              tooltip: _locked ? '화면 잠금 해제' : '화면 잠금',
              icon: Icon(_locked ? Icons.lock : Icons.lock_open, color: Colors.white),
              onPressed: () => setState(() {
                _locked = !_locked;
                _showOverlay = !_locked;
              }),
            ),
          ))),
      ]),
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
  const _ListenStage({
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
                  isLive ? '생방송 듣기 모드' : '말씀 듣기 모드',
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
