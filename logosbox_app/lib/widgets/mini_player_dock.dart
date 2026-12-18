import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import 'sanctuary_widgets.dart';

class MiniPlayerDock extends StatelessWidget {
  const MiniPlayerDock({
    super.key,
    required this.onOpenPlayer,
  });

  final VoidCallback onOpenPlayer;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final playback = state.playback;
    final video = playback.currentVideo;
    if (video == null) return const SizedBox.shrink();

    final c = context.logos;
    final subtitle = playback.isLive
        ? '실시간 방송'
        : playback.audioOnly
            ? '듣기 모드'
            : '${formatDurationMs(playback.position.inMilliseconds)} 재생 중';

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: SanctuaryCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        radius: 16,
        onTap: onOpenPlayer,
        child: Row(
          children: [
            SanctuaryIconTile(
              icon: playback.isLive
                  ? Icons.sensors_rounded
                  : playback.audioOnly
                      ? Icons.headphones_rounded
                      : Icons.play_circle_fill_rounded,
              size: 40,
            ),
            const SizedBox(width: 11),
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
                      fontSize: 11.5,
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
              tooltip: '닫기',
              icon: Icon(Icons.close_rounded, size: 20, color: c.tertiary),
            ),
          ],
        ),
      ),
    );
  }
}
