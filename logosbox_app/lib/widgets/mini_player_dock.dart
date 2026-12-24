import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import 'sanctuary_widgets.dart';

class MiniPlayerDock extends StatefulWidget {
  const MiniPlayerDock({
    super.key,
    required this.onOpenPlayer,
  });

  final VoidCallback onOpenPlayer;

  @override
  State<MiniPlayerDock> createState() => _MiniPlayerDockState();
}

class _MiniPlayerDockState extends State<MiniPlayerDock> {
  double _dragOffset = 0;
  bool _dragging = false;

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    setState(() {
      _dragging = true;
      _dragOffset = (_dragOffset + details.delta.dy).clamp(0.0, 96.0);
    });
  }

  void _onVerticalDragEnd(DragEndDetails details, VoidCallback onClose) {
    final velocity = details.primaryVelocity ?? 0;
    final shouldClose = _dragOffset >= 36 || velocity > 350;
    setState(() {
      _dragging = false;
      _dragOffset = 0;
    });
    if (shouldClose) {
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

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final playback = state.playback;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: playback,
        builder: (context, _) {
    final video = playback.currentVideo;
    if (video == null) return const SizedBox.shrink();

    final c = context.logos;
    final compactCover = MediaQuery.sizeOf(context).width <= 360;
    final artSize = compactCover ? 34.0 : 40.0;
    final subtitle = playback.isLive
        ? '실시간 방송'
        : playback.audioOnly
            ? '듣기 모드'
            : '${formatDurationMs(playback.position.inMilliseconds)} 재생 중';

    final fallbackTile = SanctuaryIconTile(
      icon: playback.isLive
          ? Icons.sensors_rounded
          : playback.audioOnly
              ? Icons.headphones_rounded
              : Icons.play_circle_fill_rounded,
      size: artSize,
    );

    final Widget artwork = video.thumbnail.isNotEmpty
        ? SizedBox(
            width: artSize,
            height: artSize,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(LogosGeometry.iconTileRadius),
                  child: Image.network(
                    video.thumbnail,
                    width: artSize,
                    height: artSize,
                    cacheWidth: 160,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => fallbackTile,
                  ),
                ),
                if (playback.audioOnly)
                  Positioned(
                    right: -3,
                    bottom: -3,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.surface, width: 1.5),
                      ),
                      child: const Icon(
                        Icons.headphones_rounded,
                        size: 10,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          )
        : fallbackTile;

    return Padding(
      padding: EdgeInsets.fromLTRB(compactCover ? 8 : 12, 0, compactCover ? 8 : 12, 8),
      // 5.26.184 (L13): hint that swiping down closes the mini player.
      child: Semantics(
        hint: '아래로 밀면 닫혀요',
        child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragUpdate: _onVerticalDragUpdate,
        onVerticalDragEnd: (details) => _onVerticalDragEnd(details, playback.stop),
        onVerticalDragCancel: _onVerticalDragCancel,
        child: AnimatedContainer(
          duration: _dragging ? Duration.zero : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _dragOffset, 0),
          child: AnimatedOpacity(
            duration: _dragging ? Duration.zero : const Duration(milliseconds: 180),
            opacity: (1 - (_dragOffset / 120)).clamp(0.45, 1.0),
            child: SanctuaryCard(
              padding: EdgeInsets.symmetric(horizontal: compactCover ? 8 : 12, vertical: 8),
              radius: 16,
              onTap: widget.onOpenPlayer,
              child: Row(
                children: [
                  artwork,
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
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.0,
                            color: c.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: playback.togglePlayPause,
                    tooltip: playback.isPlaying ? '일시정지' : '재생',
                    icon: Icon(
                      playback.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: c.ink,
                    ),
                  ),
                  IconButton(
                    onPressed: playback.stop,
                    tooltip: '닫기 (아래로 밀어도 닫혀요)',
                    icon: Icon(Icons.close_rounded, size: 20, color: c.tertiary),
                  ),
                ],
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
