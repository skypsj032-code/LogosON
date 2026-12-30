import '../widgets/logos_motion.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import '../services/playback_controller.dart';
import '../theme/logos_tokens.dart';

/// Foldable cover-sized viewports: compact square/short covers (Galaxy Z Flip cover class),
/// matching the original church-tv-mod `CoverNowPlayingActivity` heuristic, plus very short
/// windows (height <= 360dp). Tall narrow Z Fold cover panels (e.g. 340x748) keep the
/// normal compact 4-tab shell.
bool isCoverScreenSize(Size size) {
  final w = size.width;
  final h = size.height;
  if (w <= 0 || h <= 0) return false;
  final shortSide = w < h ? w : h;
  final longSide = w < h ? h : w;
  final squareCover =
      shortSide <= 400 && longSide <= 430 && longSide / shortSide <= 1.35;
  return squareCover || h <= 360;
}

/// Compact "지금 재생 중" cover screen (Flutter port of CoverNowPlayingActivity).
/// Shows the current title, play/pause, previous/next, mute and a live quick control.
/// While idle it offers live playback and, when available, the most recent resume item.
class CoverNowPlayingScreen extends StatefulWidget {
  const CoverNowPlayingScreen({super.key, this.onOpenFullApp});

  /// Switches to the normal 4-tab app UI while still on the cover display.
  final VoidCallback? onOpenFullApp;

  @override
  State<CoverNowPlayingScreen> createState() => _CoverNowPlayingScreenState();
}

class _CoverNowPlayingScreenState extends State<CoverNowPlayingScreen> {
  bool _startingLive = false;
  String? _liveMessage;

  Future<void> _startLive() async {
    if (_startingLive) return;
    final state = AppStateScope.of(context);
    setState(() {
      _startingLive = true;
      _liveMessage = null;
    });
    try {
      final live = await state.api.fetchLiveStatus();
      if (!mounted) return;
      if (live.open && live.url.isNotEmpty) {
        await state.playback.open(
          VideoItem(title: '연세중앙교회 생방송', date: '', url: live.url, category: '생방송'),
          isLive: true,
          liveAudioSource: LiveAudioSource.church,
        );
      } else {
        setState(() =>
            _liveMessage = live.message.isEmpty ? '지금은 방송 중이 아니에요' : live.message);
      }
    } catch (_) {
      if (mounted) setState(() => _liveMessage = '라이브를 확인하지 못했어요');
    } finally {
      if (mounted) setState(() => _startingLive = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final playback = state.playback;
    final c = context.logos;
    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: playback,
          builder: (context, _) {
            final video = playback.currentVideo;
            return LayoutBuilder(
              builder: (context, box) {
                final short = box.maxHeight < 380;
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: short ? 6 : 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '지금 재생 중',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: short ? 14 : 17,
                          fontWeight: FontWeight.w800,
                          color: c.ink,
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(
                            child: video == null
                                ? _idle(context, state, short)
                                : _playing(context, playback, video, short),
                          ),
                        ),
                      ),
                      if (widget.onOpenFullApp != null)
                        TextButton.icon(
                          key: const ValueKey('cover-open-full-app'),
                          onPressed: widget.onOpenFullApp,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          icon: const Icon(Icons.apps_rounded, size: 18),
                          label: const Text('전체 메뉴', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _playing(
    BuildContext context,
    PlaybackController playback,
    VideoItem video,
    bool short,
  ) {
    final c = context.logos;
    final status = playback.isLive
        ? '방송 중'
        : playback.audioOnly
            ? '듣기 모드'
            : formatCoverTime(playback.position);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          video.title,
          key: const ValueKey('cover-title'),
          textAlign: TextAlign.center,
          maxLines: short ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink),
        ),
        const SizedBox(height: 2),
        Text(
          status,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.accent),
        ),
        SizedBox(height: short ? 4 : 10),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CoverButton(
                icon: Icons.skip_previous_rounded,
                tooltip: '이전 영상',
                onPressed: playback.previousVideo == null
                    ? null
                    : () => unawaited(playback.playPrevious()),
              ),
              _CoverButton(
                icon: playback.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                morphPlaying: playback.isPlaying,
                tooltip: playback.isPlaying ? '일시정지' : '재생',
                primary: true,
                onPressed: () => unawaited(playback.togglePlayPause()),
              ),
              _CoverButton(
                icon: Icons.skip_next_rounded,
                tooltip: '다음 영상',
                onPressed:
                    playback.nextVideo == null ? null : () => unawaited(playback.playNext()),
              ),
              _CoverButton(
                icon: playback.isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                tooltip: playback.isMuted ? '소리 켜기' : '음소거',
                onPressed: () => unawaited(playback.toggleMuted()),
              ),
            ],
          ),
        ),
        if (!playback.isLive) ...[
          SizedBox(height: short ? 2 : 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _CoverSeekButton(
                  key: const ValueKey('cover-seek-back-10'),
                  icon: Icons.replay_10_rounded,
                  label: '-10초',
                  tooltip: '10초 뒤로',
                  onPressed: () => unawaited(
                    playback.seekTo(_clampedCoverSeek(playback, const Duration(seconds: -10))),
                  ),
                ),
                const SizedBox(width: 8),
                _CoverSeekButton(
                  key: const ValueKey('cover-seek-forward-10'),
                  icon: Icons.forward_10_rounded,
                  label: '+10초',
                  tooltip: '10초 앞으로',
                  onPressed: () => unawaited(
                    playback.seekTo(_clampedCoverSeek(playback, const Duration(seconds: 10))),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: short ? 4 : 10),
          _liveButton(context, label: '라이브 시청'),
        ],
      ],
    );
  }

  Widget _idle(BuildContext context, AppState state, bool short) {
    final c = context.logos;
    final recent = state.sortedResumeList.where((r) => r.url.isNotEmpty).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _liveMessage ?? '재생 중인 방송이 없어요',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: c.secondary),
        ),
        SizedBox(height: short ? 8 : 14),
        _liveButton(context, label: '라이브 시청', primary: true),
        if (recent.isNotEmpty) ...[
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => unawaited(_resumeRecent(state, recent.first)),
            child: const Text('최근 기록', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ],
    );
  }

  Future<void> _resumeRecent(AppState state, ResumeRecord record) async {
    await state.playback.open(
      VideoItem(
        title: record.title,
        date: record.date,
        url: record.url,
        thumbnail: record.thumbnail,
      ),
      audioOnly: record.audioOnly,
      startAtMs: record.positionMs,
    );
  }

  Widget _liveButton(BuildContext context, {required String label, bool primary = false}) {
    final child = _startingLive
        ? const SizedBox(
            width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.sensors_rounded, size: 18),
              const SizedBox(width: 6),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          );
    final onPressed = _startingLive ? null : () => unawaited(_startLive());
    return primary
        ? FilledButton(onPressed: onPressed, child: child)
        : OutlinedButton(onPressed: onPressed, child: child);
  }
}

class _CoverButton extends StatelessWidget {
  const _CoverButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.primary = false,
    this.morphPlaying,
  });

  final IconData icon;

  /// 5.26.218: when set, the play/pause icon morphs between shapes.
  final bool? morphPlaying;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        iconSize: primary ? 36 : 28,
        style: IconButton.styleFrom(
          minimumSize: const Size(52, 52),
          backgroundColor: primary ? c.accent : null,
          foregroundColor: primary ? Colors.white : c.ink,
        ),
        icon: morphPlaying == null
            ? Icon(icon)
            : MorphPlayPauseIcon(
                playing: morphPlaying!,
                size: primary ? 36 : 28,
                color: primary ? Colors.white : c.ink,
              ),
      ),
    );
  }
}

Duration _clampedCoverSeek(PlaybackController playback, Duration delta) {
  final target = playback.position + delta;
  if (target < Duration.zero) return Duration.zero;
  final dur = playback.duration;
  if (dur > Duration.zero && target > dur) return dur;
  return target;
}

class _CoverSeekButton extends StatelessWidget {
  const _CoverSeekButton({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Tooltip(
      message: tooltip,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          foregroundColor: c.ink,
          side: BorderSide(color: c.controlBorder),
        ),
        icon: Icon(icon, size: 18),
        label: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

String formatCoverTime(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}
