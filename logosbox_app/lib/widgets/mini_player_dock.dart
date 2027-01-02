import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/audio_preferences_209.dart';
import '../services/live_engine.dart';
import '../services/playback_controller.dart';
import '../theme/logos_tokens.dart';
import 'sanctuary_widgets.dart';
import 'control_surface.dart';
import 'floating_tab_bar.dart';
import 'logos_motion.dart';

/// 5.26.195: repeating equalizer/pulse motion only while playing, and never in
/// widget tests (an endless ticker would make pumpAndSettle hang).
bool _allowRepeatingMotion() {
  return !WidgetsBinding.instance.runtimeType
      .toString()
      .contains('TestWidgetsFlutterBinding');
}

/// Extra trailing scroll space needed to reach content behind the compact player.
class MiniPlayerClearance extends InheritedWidget {
  const MiniPlayerClearance({super.key, required this.bottom, required super.child});

  final double bottom;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MiniPlayerClearance>()?.bottom ?? 0;

  @override
  bool updateShouldNotify(MiniPlayerClearance oldWidget) => bottom != oldWidget.bottom;
}

/// Registers a fixed bottom control that the compact player must stay above.
class MiniPlayerBottomObstacle extends StatefulWidget {
  const MiniPlayerBottomObstacle({super.key, required this.child});
  final Widget child;

  @override
  State<MiniPlayerBottomObstacle> createState() => _MiniPlayerBottomObstacleState();
}

class _MiniPlayerObstacleScope extends InheritedWidget {
  const _MiniPlayerObstacleScope({required this.report, required super.child});
  final void Function(Object, double?) report;

  @override
  bool updateShouldNotify(_MiniPlayerObstacleScope oldWidget) => false;
}

class _MiniPlayerBottomObstacleState extends State<MiniPlayerBottomObstacle> {
  final _key = GlobalKey();
  final _token = Object();
  _MiniPlayerObstacleScope? _scope;
  bool _active = false;

  void _scheduleReport() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scope?.report(_token, _active ? (_key.currentContext?.size?.height ?? 0) : null);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = context.dependOnInheritedWidgetOfExactType<_MiniPlayerObstacleScope>();
    if (_scope != scope) {
      final previous = _scope;
      WidgetsBinding.instance.addPostFrameCallback((_) => previous?.report(_token, null));
      _scope = scope;
    }
    _active = TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true);
    _scheduleReport();
  }

  @override
  void dispose() {
    final scope = _scope;
    WidgetsBinding.instance.addPostFrameCallback((_) => scope?.report(_token, null));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _active = TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true);
    _scheduleReport();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        _scheduleReport();
        return false;
      },
      child: SizeChangedLayoutNotifier(child: SizedBox(key: _key, child: widget.child)),
    );
  }
}

/// Keeps the screen usable beside the compact mini player.
class MiniPlayerLayout extends StatefulWidget {
  const MiniPlayerLayout({
    super.key,
    required this.child,
    required this.onOpenPlayer,
    this.visible = true,
  });

  final Widget child;
  final VoidCallback onOpenPlayer;
  final bool visible;

  @override
  State<MiniPlayerLayout> createState() => _MiniPlayerLayoutState();
}

class _MiniPlayerLayoutState extends State<MiniPlayerLayout> {
  final ValueNotifier<bool> _compact = ValueNotifier<bool>(false);
  final GlobalKey _dockKey = GlobalKey();
  double _dockHeight = 0;
  final Map<Object, double> _obstacles = {};

  void _reportObstacle(Object token, double? height) {
    if (!mounted) return;
    if (height == null || height <= 0) {
      if (!_obstacles.containsKey(token)) return;
      setState(() => _obstacles.remove(token));
    } else if (_obstacles[token] != height) {
      setState(() => _obstacles[token] = height);
    }
  }


  void _measureDock() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.visible || !_compact.value) return;
      final height = _dockKey.currentContext?.size?.height ?? 0;
      if (height != _dockHeight) setState(() => _dockHeight = height);
    });
  }

  @override
  void dispose() {
    _compact.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget dock() => MiniPlayerDock(
          onOpenPlayer: widget.onOpenPlayer,
          compactNotifier: _compact,
        );

    return ValueListenableBuilder<bool>(
      valueListenable: _compact,
      builder: (context, compact, _) {
        if (widget.visible && compact) _measureDock();
        return Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _MiniPlayerObstacleScope(
                    report: _reportObstacle,
                    child: MiniPlayerClearance(
                      bottom: widget.visible && compact ? _dockHeight : 0,
                      child: widget.child,
                    ),
                  ),
                  if (widget.visible && compact)
                    Positioned(
                      right: 0,
                      bottom: _obstacles.values.fold<double>(0, math.max),
                      child: NotificationListener<SizeChangedLayoutNotification>(
                        onNotification: (_) {
                          _measureDock();
                          return false;
                        },
                        child: SizeChangedLayoutNotifier(
                          child: SizedBox(key: _dockKey, child: dock()),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (widget.visible && !compact) dock(),
          ],
      );
      },
    );
  }
}

class MiniPlayerDock extends StatefulWidget {
  const MiniPlayerDock({
    super.key,
    required this.onOpenPlayer,
    this.compactNotifier,
  });

  final VoidCallback onOpenPlayer;
  final ValueNotifier<bool>? compactNotifier;

  @override
  State<MiniPlayerDock> createState() => _MiniPlayerDockState();
}

class _MiniPlayerDockState extends State<MiniPlayerDock> {
  double _dragOffset = 0;
  bool _dragging = false;
  final ValueNotifier<bool> _localCompact = ValueNotifier<bool>(false);

  ValueNotifier<bool> get _compact => widget.compactNotifier ?? _localCompact;

  @override
  void dispose() {
    _localCompact.dispose();
    super.dispose();
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    setState(() {
      _dragging = true;
      _dragOffset = (_dragOffset + details.delta.dy).clamp(-96.0, 96.0);
    });
  }

  void _onVerticalDragEnd(DragEndDetails details, VoidCallback onClose) {
    final velocity = details.primaryVelocity ?? 0;
    final shouldOpen = _dragOffset <= -36 || velocity <= -350;
    final shouldClose = !shouldOpen && (_dragOffset >= 36 || velocity >= 350);
    setState(() {
      _dragging = false;
      _dragOffset = 0;
    });
    if (shouldOpen) {
      widget.onOpenPlayer();
    } else if (shouldClose) {
      onClose();
    }
  }

  void _onVerticalDragCancel() {
    if (_dragOffset == 0 && !_dragging) return;
    setState(() {
      _dragging = false;
      _dragOffset = 0;
    });
  }

  String _statusLine(PlaybackController playback) {
    final time = formatDurationMs(playback.position.inMilliseconds);
    if (playback.isLive) {
      return playback.isPlaying ? '내 재생 · 재생 중' : '내 재생 · 일시정지';
    }
    final label = !playback.isPlaying
        ? '일시정지'
        : playback.audioOnly
            ? '듣기 모드'
            : '재생 중';
    return '$label · $time';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final playback = state.playback;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([playback, _compact]),
        builder: (context, _) {
          final video = playback.currentVideo;
          if (video == null) {
            if (_compact.value) {
              // Reset compact mode once the session ends.
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && playback.currentVideo == null && _compact.value) {
                  _compact.value = false;
                }
              });
            }
            return const SizedBox.shrink();
          }

          final compactCover = MediaQuery.sizeOf(context).width <= 360;
          final reduceMotion = LogosMotion.reduceMotion(context);
          final status = _statusLine(playback);
          final durationMs = playback.duration.inMilliseconds;
          final progress = playback.isLive || durationMs <= 0
              ? null
              : (playback.position.inMilliseconds / durationMs).clamp(0.0, 1.0);

          final Widget content = _compact.value
              ? Align(
                  alignment: Alignment.centerRight,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: _CompactPill(
                    key: const ValueKey('mini-player-compact'),
                    playback: playback,
                    status: status,
                    onExpand: () => _compact.value = false,
                  ),
                )
              : _ExpandedDock(
                  key: const ValueKey('mini-player-expanded'),
                  playback: playback,
                  status: status,
                  progress: progress,
                  compactCover: compactCover,
                  onOpenPlayer: widget.onOpenPlayer,
                  onShrink: () => _compact.value = true,
                );

          return Padding(
            padding: EdgeInsets.fromLTRB(
                compactCover ? 8 : 12, 0, compactCover ? 8 : 12, 8),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              hint: '위로 밀면 재생 화면이 열리고 아래로 밀면 닫혀요',
              customSemanticsActions: {
                const CustomSemanticsAction(label: '재생 화면 열기'):
                    widget.onOpenPlayer,
                const CustomSemanticsAction(label: '미니 플레이어 닫기'):
                    () => unawaited(playback.stop()),
              },
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onVerticalDragUpdate: _onVerticalDragUpdate,
                onVerticalDragEnd: (details) =>
                    _onVerticalDragEnd(details, playback.stop),
                onVerticalDragCancel: _onVerticalDragCancel,
                child: AnimatedContainer(
                  duration:
                      _dragging || reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  transform: Matrix4.translationValues(0, _dragOffset, 0),
                  child: AnimatedOpacity(
                    duration: _dragging || reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    opacity: (1 - (_dragOffset.clamp(0.0, 96.0) / 120)).clamp(0.45, 1.0),
                    child: AnimatedSize(
                      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.bottomRight,
                      child: AnimatedSwitcher(
                        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        child: content,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 5.26.221: the same video surface the full player uses, drawn small inside
/// the mini player. It reuses the running controller (no second player, no
/// reopen), so playback stays continuous. The full player route is opaque and
/// is disposed when minimized, so only one visible view shows the texture at a
/// time outside the sheet transition; textures can be drawn by several views.
class MiniPlayerVideoSurface extends StatelessWidget {
  const MiniPlayerVideoSurface({super.key, required this.playback});

  final PlaybackController playback;

  /// True when the mini player should draw the moving video instead of the
  /// thumbnail (initialized controller, video mode, no error).
  static bool showsVideo(PlaybackController playback) {
    final ctrl = playback.controller;
    return ctrl != null &&
        ctrl.value.isInitialized &&
        !ctrl.value.hasError &&
        !playback.audioOnly &&
        playback.errorMessage == null;
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = playback.controller!;
    final size = ctrl.value.size;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: size.width > 0 ? size.width : 1280,
          height: size.height > 0 ? size.height : 720,
          child: playbackSurface(ctrl),
        ),
      ),
    );
  }
}

/// 16:9 mini preview: the playing video surface when available, otherwise thumbnail.
class _MiniPreview extends StatelessWidget {
  const _MiniPreview({required this.playback, required this.width});

  final PlaybackController playback;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final video = playback.currentVideo;
    final thumb = video?.thumbnail ?? '';
    Widget fallback() => ColoredBox(
          color: c.surfaceMuted,
          child: Center(
            child: Icon(
              playback.isLive
                  ? Icons.sensors_rounded
                  : playback.audioOnly
                      ? Icons.headphones_rounded
                      : Icons.play_circle_fill_rounded,
              size: width * 0.32,
              color: c.accent,
            ),
          ),
        );
    final Widget base = thumb.isNotEmpty
        ? Image.network(
            thumb,
            cacheWidth: 240,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback(),
          )
        : fallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: width,
        height: width * 9 / 16,
        child: Stack(
          fit: StackFit.expand,
          children: [
            base,
            if (MiniPlayerVideoSurface.showsVideo(playback))
              IgnorePointer(
                child: MiniPlayerVideoSurface(
                  key: const ValueKey('mini-player-video'),
                  playback: playback,
                ),
              ),
            if (playback.isPlaying)
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0x99000000)],
                  ),
                ),
              ),
            if (playback.isPlaying)
              Positioned(
                left: 4,
                bottom: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const _EqualizerBars(color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Three animated equalizer bars. Animates only while mounted and only when
/// repeating motion is allowed; otherwise draws static bars.
class _EqualizerBars extends StatefulWidget {
  const _EqualizerBars({required this.color});
  final Color color;

  @override
  State<_EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<_EqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_allowRepeatingMotion() && !LogosMotion.reduceMotion(context)) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double _h(double t, double phase) {
    final v = 0.5 + 0.5 * math.sin((t + phase) * 2 * math.pi);
    return 4 + 8 * v.clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.isAnimating ? _ctrl.value : 0.35;
        return SizedBox(
          key: const ValueKey('mini-player-equalizer'),
          width: 14,
          height: 12,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final phase in const [0.0, 0.33, 0.66])
                Container(
                  width: 3,
                  height: _h(t, phase),
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.active, required this.color});
  final bool active;
  final Color color;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  void _sync() {
    final run = widget.active && _allowRepeatingMotion() &&
        !LogosMotion.reduceMotion(context);
    if (run && !_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    } else if (!run && _ctrl.isAnimating) {
      _ctrl.stop();
      _ctrl.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _PulseDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.isAnimating ? _ctrl.value : 0.0;
        return Container(
          key: const ValueKey('mini-player-pulse'),
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: widget.active ? 1 - 0.45 * t : 0.45),
            shape: BoxShape.circle,
          ),
        );
      },
    );
  }
}

class _ExpandedDock extends StatelessWidget {
  const _ExpandedDock({
    super.key,
    required this.playback,
    required this.status,
    required this.progress,
    required this.compactCover,
    required this.onOpenPlayer,
    required this.onShrink,
  });

  final PlaybackController playback;
  final String status;
  final double? progress;
  final bool compactCover;
  final VoidCallback onOpenPlayer;
  final VoidCallback onShrink;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final video = playback.currentVideo!;
    // 5.26.218: phones match the floating tab bar (24dp, same border/shadow).
    final phone = MediaQuery.sizeOf(context).width < 600;
    final radius = phone ? FloatingChrome218.radius : 18.0;
    final dock = ControlSurface(
      radius: radius,
      child: SanctuaryCard(
      padding: EdgeInsets.zero,
      backgroundColor: Colors.transparent,
      radius: radius,
      borderColor: phone ? FloatingChrome218.borderColor(context) : null,
      onTap: onOpenPlayer,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(compactCover ? 8 : 10, 8, 4, 8),
              child: Row(
                children: [
                  _MiniPreview(playback: playback, width: compactCover ? 64 : 80),
                  SizedBox(width: compactCover ? 8 : 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          video.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            _PulseDot(
                              active: playback.isPlaying,
                              color: c.primaryFill,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                status,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: playback.isPlaying ? c.accent : c.secondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('mini-player-shrink'),
                    onPressed: onShrink,
                    tooltip: '작게 보기',
                    icon: Icon(Icons.keyboard_arrow_down_rounded, size: 22, color: c.secondary),
                  ),
                  IconButton(
                    key: const ValueKey('mini-player-play-toggle'),
                    onPressed: playback.errorMessage != null
                        ? playback.retry
                        : playback.togglePlayPause,
                    tooltip: playback.isPlaying ? '일시정지' : '재생',
                    icon: MorphPlayPauseIcon(
    failed: playback.errorMessage != null,
    playing: playback.isPlaying,
),
                  ),
                  IconButton(
                    onPressed: playback.stop,
                    tooltip: '닫기',
                    icon: Icon(Icons.close_rounded, size: 20, color: c.tertiary),
                  ),
                ],
              ),
            ),
            // 5.26.195: 2.5dp real-time progress bar along the bottom edge.
            SizedBox(
              key: const ValueKey('mini-player-progress'),
              height: 2.5,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: c.surfaceMuted),
                  if (progress != null)
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: progress,
                      child: ColoredBox(color: c.primaryFill),
                    )
                  else if (playback.isLive && playback.isPlaying)
                    ColoredBox(color: c.primaryFill),
                ],
              ),
            ),
          ],
        ),
      ),
    ));
    if (!phone) return dock;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: FloatingChrome218.maxWidth),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            boxShadow: FloatingChrome218.shadow(context),
          ),
          child: dock,
        ),
      ),
    );
  }
}

class _CompactPill extends StatelessWidget {
  const _CompactPill({
    super.key,
    required this.playback,
    required this.status,
    required this.onExpand,
  });

  final PlaybackController playback;
  final String status;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final highContrast = MediaQuery.highContrastOf(context);
    final flat = AudioPreferences209.instance.oledWorship || highContrast;
    return Semantics(
      button: true,
      label: '작게 보기 해제',
      child: Material(
        color: c.surface,
        elevation: flat ? 0 : 3,
        shadowColor: Colors.black.withValues(alpha: 0.25),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LogosButton.radius),
          side: BorderSide(
            color: FloatingChrome218.borderColor(context),
            width: highContrast ? 1.25 : LogosGeometry.cardStroke,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onExpand,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 5, 4, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MiniPreview(playback: playback, width: 52),
                const SizedBox(width: 8),
                _PulseDot(active: playback.isPlaying, color: c.primaryFill),
                const SizedBox(width: 5),
                Text(
                  playback.isPlaying ? '재생 중' : '일시정지',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
                IconButton(
                  key: const ValueKey('mini-player-compact-play-toggle'),
                  onPressed: playback.errorMessage != null
                      ? playback.retry
                      : playback.togglePlayPause,
                  tooltip: playback.isPlaying ? '일시정지' : '재생',
                  icon: MorphPlayPauseIcon(
    failed: playback.errorMessage != null,
    playing: playback.isPlaying,
),
                ),
                IconButton(
                  onPressed: playback.stop,
                  tooltip: '닫기',
                  icon: Icon(Icons.close_rounded, size: 18, color: c.tertiary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
