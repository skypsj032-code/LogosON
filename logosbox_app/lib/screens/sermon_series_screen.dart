import '../widgets/mini_player_dock.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/sermon_series.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';
import 'playlists_screen.dart';

/// 5.26.201: card for a series / duplicate-title group in 설교 다시보기.
class SermonSeriesCard extends StatelessWidget {
  const SermonSeriesCard({
    super.key,
    required this.group,
    required this.onOpen,
  });

  final SermonSeriesGroup group;
  final VoidCallback onOpen;

  Widget _icon(
    LogosColors c, {
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 21),
      style: IconButton.styleFrom(
        foregroundColor: c.ink,
        backgroundColor: c.surfaceMuted,
        minimumSize: const Size(42, 42),
        fixedSize: const Size(42, 42),
        padding: EdgeInsets.zero,
        shape: const CircleBorder(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final latest = group.latest;
    final first = group.first;
    return SanctuaryCard(
      key: ValueKey('sermon-series-card-${group.groupKey}'),
      padding: EdgeInsets.zero,
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(LogosGeometry.cardRadius - 1),
            ),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (latest.thumbnail.isNotEmpty)
                    Image.network(
                      latest.thumbnail,
                      fit: BoxFit.cover,
                      cacheWidth: 640,
                      errorBuilder: (_, _, _) => ColoredBox(color: c.softRed),
                    )
                  else
                    ColoredBox(
                      color: c.softRed,
                      child: Center(
                        child: Icon(Icons.video_library_rounded, size: 40, color: c.accent),
                      ),
                    ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      key: ValueKey('sermon-series-badge-${group.groupKey}'),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.68),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        group.badgeLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.baseTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    height: 1.32,
                    color: c.ink,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  group.dateRangeLabel,
                  key: ValueKey('sermon-series-range-${group.groupKey}'),
                  style: TextStyle(fontSize: 12.5, color: c.secondary),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _icon(
                      c,
                      key: ValueKey('sermon-series-play-${group.groupKey}'),
                      icon: Icons.play_arrow_rounded,
                      tooltip: '1편부터 재생',
                      onPressed: () => openPlaybackScreen(context, first, playlist: group.items),
                    ),
                    const SizedBox(width: 8),
                    _icon(
                      c,
                      key: ValueKey('sermon-series-playlist-${group.groupKey}'),
                      icon: Icons.playlist_add_rounded,
                      tooltip: '시리즈 전체 담기',
                      onPressed: () => showAddVideosToPlaylistSheet(
                        context,
                        group.items,
                        suggestedName: group.baseTitle,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '목록 보기',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.secondary),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 20, color: c.secondary),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 5.26.201: series detail — 성경대학-style numbered rows (1편 → 2편 → …).
class SermonSeriesScreen extends StatelessWidget {
  const SermonSeriesScreen({super.key, required this.group});

  final SermonSeriesGroup group;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final state = AppStateScope.of(context);
    final items = group.items;
    return SwipeBackRegion(
      child: Scaffold(
      key: const ValueKey('sermon-series-screen'),
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: group.baseTitle,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 880),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '시리즈 · ${group.dateRangeLabel}',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.secondary),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              key: const ValueKey('series-play-in-order'),
                              onPressed: () => openPlaybackScreen(context, items.first, playlist: items),
                              icon: const Icon(Icons.play_arrow_rounded, size: 18),
                              label: const Text('1편부터 재생'),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey('series-play-shuffle'),
                              onPressed: () {
                                final shuffled = shuffledPlaylistVideos(items);
                                openPlaybackScreen(context, shuffled.first, playlist: shuffled);
                              },
                              icon: const Icon(Icons.shuffle_rounded, size: 18),
                              label: const Text('셔플'),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey('series-add-all'),
                              onPressed: () => showAddVideosToPlaylistSheet(
                                context,
                                items,
                                suggestedName: group.baseTitle,
                              ),
                              icon: const Icon(Icons.playlist_add_rounded, size: 18),
                              label: const Text('전체 담기'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        for (var i = 0; i < items.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _SeriesEpisodeRow(
                              index: i,
                              label: group.numbered ? '${i + 1}편' : '${i + 1}',
                              video: items[i],
                              active: state.playback.currentVideo?.url == items[i].url &&
                                  items[i].url.isNotEmpty,
                              onTap: () => openPlaybackScreen(context, items[i], playlist: items),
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
      ),
    ),
    );
  }
}

class _SeriesEpisodeRow extends StatelessWidget {
  const _SeriesEpisodeRow({
    required this.index,
    required this.label,
    required this.video,
    required this.active,
    required this.onTap,
  });

  final int index;
  final String label;
  final VideoItem video;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Material(
      key: ValueKey('series-episode-$index'),
      color: active ? c.softRed : c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: active ? c.accent : c.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Row(
            children: [
              SizedBox(
                width: 38,
                child: Center(
                  child: active
                      ? Icon(Icons.equalizer_rounded, color: c.accent, size: 22)
                      : Text(
                          label,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.accent),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              if (video.thumbnail.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    video.thumbnail,
                    width: 96,
                    height: 54,
                    fit: BoxFit.cover,
                    cacheWidth: 240,
                    errorBuilder: (_, _, _) => const SizedBox(width: 96, height: 54),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      video.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    if (video.date.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(video.date, style: TextStyle(fontSize: 12, color: c.tertiary)),
                    ],
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('series-episode-playlist-$index'),
                tooltip: '재생목록에 추가',
                onPressed: () => showAddToPlaylistSheet(context, video),
                icon: Icon(Icons.playlist_add_rounded, color: c.secondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
