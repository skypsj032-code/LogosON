import '../widgets/mini_player_dock.dart';
import '../widgets/logos_motion.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'playlist_share_sheet.dart';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/video_preview_overlay.dart';
import 'playback_launcher.dart';

Future<String?> _promptPlaylistName(
  BuildContext context, {
  required String title,
  String initialValue = '',
  String confirmLabel = '만들기',
}) async {
  final controller = TextEditingController(text: initialValue);
  final result = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: TextField(textInputAction: TextInputAction.done, 
        controller: controller,
        autofocus: true,
        maxLength: 40,
        decoration: const InputDecoration(
          hintText: '재생목록 이름 입력',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (value) {
          final trimmed = value.trim();
          if (trimmed.isNotEmpty) Navigator.pop(dialog, trimmed);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () {
            final trimmed = controller.text.trim();
            if (trimmed.isNotEmpty) Navigator.pop(dialog, trimmed);
          },
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  // Dispose after the dialog's exit animation releases the TextField.
  Future<void>.delayed(const Duration(seconds: 1), controller.dispose);
  return result;
}

Future<void> showAddToPlaylistSheet(
  BuildContext context,
  VideoItem video,
) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: _AddToPlaylistSheetBody(video: video),
        ),
      );
    },
  );
}

/// 5.26.199: add several sermons at once (e.g. every sermon of topic `성령`)
/// to an existing playlist or to a new playlist pre-filled with [suggestedName].
Future<void> showAddVideosToPlaylistSheet(
  BuildContext context,
  List<VideoItem> videos, {
  String suggestedName = '',
}) async {
  if (videos.isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: _AddVideosToPlaylistSheetBody(
            videos: videos,
            suggestedName: suggestedName,
          ),
        ),
      );
    },
  );
}

class _AddVideosToPlaylistSheetBody extends StatelessWidget {
  const _AddVideosToPlaylistSheetBody({
    required this.videos,
    required this.suggestedName,
  });

  final List<VideoItem> videos;
  final String suggestedName;

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;
    final playlists = state.userPlaylists;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 480),
      child: SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '전체 재생목록에 추가',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                ),
                const SizedBox(height: 4),
                Text(
                  '영상 ${videos.length}개',
                  style: TextStyle(fontSize: 12.5, color: c.secondary),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              key: const ValueKey('playlist-bulk-create'),
              onPressed: () async {
                final name = await _promptPlaylistName(
                  context,
                  title: '새 재생목록',
                  initialValue: suggestedName,
                );
                if (name == null || !context.mounted) return;
                final created = await state.createPlaylist(name);
                if (created == null) return;
                final added = await state.addVideosToPlaylist(created.id, videos);
                if (!context.mounted) return;
                Navigator.of(context).pop();
                _snack(context, '‘$name’ 재생목록에 ${added == 0 ? videos.length : added}개를 담았어요.');
              },
              icon: const Icon(Icons.playlist_add_rounded, size: 18),
              label: Text(
                suggestedName.isEmpty
                    ? '새 재생목록 만들기'
                    : '새 재생목록 만들기 (‘$suggestedName’)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (playlists.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Text(
                '아직 만든 재생목록이 없어요. 위 버튼으로 새 목록을 만들어 보세요.',
                style: TextStyle(fontSize: 13, color: c.secondary),
              ),
            )
          else
            ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: playlists.length,
                itemBuilder: (context, index) {
                  final playlist = playlists[index];
                  return ListTile(
                    key: ValueKey('playlist-bulk-target-${playlist.id}'),
                    leading: const Icon(Icons.playlist_play_rounded),
                    title: Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: c.ink),
                    ),
                    subtitle: Text(
                      '영상 ${playlist.videos.length}개',
                      style: TextStyle(fontSize: 12, color: c.secondary),
                    ),
                    trailing: const Icon(Icons.add_rounded),
                    onTap: () async {
                      final added = await state.addVideosToPlaylist(playlist.id, videos);
                      if (!context.mounted) return;
                      Navigator.of(context).pop();
                      _snack(
                        context,
                        added == 0
                            ? '‘${playlist.name}’에 이미 모두 담겨 있어요.'
                            : '‘${playlist.name}’에 $added개를 추가했어요.',
                      );
                    },
                  );
                },
            ),
          const SizedBox(height: 8),
        ],
        ),
      ),
    );
  }
}

class _AddToPlaylistSheetBody extends StatelessWidget {
  const _AddToPlaylistSheetBody({required this.video});

  final VideoItem video;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;
    final playlists = state.userPlaylists;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 460),
      child: SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '재생목록에 추가',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: c.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  video.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: c.secondary),
                ),
              ],
            ),
          ),
          // 5.26.209: add to the queue that is playing now without interrupting it.
          if (state.playback.hasSession &&
              !state.playback.isLive &&
              state.playback.currentVideo?.url != video.url) ...[
            ListTile(
              key: const ValueKey('queue-add-end'),
              minTileHeight: 48,
              leading: const Icon(Icons.playlist_add_rounded),
              title: const Text('현재 재생목록에 바로 추가'),
              subtitle: const Text('맨 뒤에 추가'),
              onTap: () {
                final ok = state.playback.addToCurrentQueue(video);
                Navigator.pop(context);
                ScaffoldMessenger.of(context)
                  ..clearSnackBars()
                  ..showSnackBar(SnackBar(
                    content: Text(ok ? '현재 재생목록 맨 뒤에 추가했어요.' : '이미 현재 재생목록에 있어요.'),
                  ));
              },
            ),
            ListTile(
              key: const ValueKey('queue-add-next'),
              minTileHeight: 48,
              leading: const Icon(Icons.queue_play_next_rounded),
              title: const Text('다음에 바로 재생'),
              subtitle: const Text('현재 재생목록의 다음 곡으로 예약'),
              onTap: () {
                final ok = state.playback.addToCurrentQueue(video, playNext: true);
                Navigator.pop(context);
                ScaffoldMessenger.of(context)
                  ..clearSnackBars()
                  ..showSnackBar(SnackBar(
                    content: Text(ok ? '다음 곡으로 예약했어요.' : '이미 현재 재생목록에 있어요.'),
                  ));
              },
            ),
            const Divider(height: 12),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              onPressed: () async {
                final name = await _promptPlaylistName(
                  context,
                  title: '새 재생목록',
                );
                if (name == null || !context.mounted) return;
                await state.createPlaylist(name, initialVideo: video);
                if (!context.mounted) return;
                FlyToLibrary.fly(context);
                ScaffoldMessenger.of(context)
                  ..clearSnackBars()
                  ..showSnackBar(
                    SnackBar(
                      content: Row(
                        children: [
                          const DrawnCheck(size: 22, color: Colors.white),
                          const SizedBox(width: 10),
                          Expanded(child: Text('‘$name’ 재생목록에 추가했어요.')),
                        ],
                      ),
                    ),
                  );
              },
              icon: const Icon(Icons.playlist_add_rounded, size: 18),
              label: const Text('새 재생목록 만들기'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (playlists.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Text(
                '아직 만든 재생목록이 없어요. 위 버튼으로 새 목록을 만들어 보세요.',
                style: TextStyle(fontSize: 13, color: c.secondary),
              ),
            )
          else
            ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: playlists.length,
                itemBuilder: (context, index) {
                  final playlist = playlists[index];
                  final included = playlist.containsVideo(video);
                  return CheckboxListTile(
                    value: included,
                    title: Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    subtitle: Text(
                      '영상 ${playlist.videos.length}개',
                      style: TextStyle(fontSize: 12, color: c.secondary),
                    ),
                    onChanged: (_) async {
                      final added =
                          await state.toggleVideoInPlaylist(playlist.id, video);
                      if (!context.mounted) return;
                      if (added) FlyToLibrary.fly(context);
                      ScaffoldMessenger.of(context)
                        ..clearSnackBars()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              added
                                  ? '‘${playlist.name}’에 추가했어요.'
                                  : '‘${playlist.name}’에서 뺐어요.',
                            ),
                          ),
                        );
                    },
                  );
                },
            ),
          const SizedBox(height: 8),
        ],
        ),
      ),
    );
  }
}

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;
    final playlists = state.userPlaylists;

    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '재생목록',
            onBack: () => Navigator.of(context).maybePop(),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  key: const ValueKey('playlist-import-button'),
                  onPressed: () => showPlaylistImportDialog(context),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('가져오기'),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                ),
                TextButton.icon(
              onPressed: () async {
                final name = await _promptPlaylistName(
                  context,
                  title: '새 재생목록',
                );
                if (name == null || !context.mounted) return;
                await state.createPlaylist(name);
              },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('새 재생목록'),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 860),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (playlists.isEmpty)
                          SanctuaryCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '저장된 재생목록이 없어요.',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: c.ink,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '자주 듣는 설교와 찬양을 목적별로 묶어 연속 재생할 수 있어요. 목록을 지워도 원본 영상과 저장 파일은 유지돼요.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.45,
                                    color: c.secondary,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                FilledButton.icon(
                                  onPressed: () async {
                                    final name = await _promptPlaylistName(
                                      context,
                                      title: '새 재생목록',
                                    );
                                    if (name == null || !context.mounted) {
                                      return;
                                    }
                                    await state.createPlaylist(name);
                                  },
                                  icon: const Icon(Icons.playlist_add_rounded, size: 18),
                                  label: const Text('새 재생목록 만들기'),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 48),
                                    tapTargetSize: MaterialTapTargetSize.padded,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          SanctuaryCard(
                            padding: EdgeInsets.zero,
                            child: Column(
                              children: [
                                for (var i = 0; i < playlists.length; i++) ...[
                                  _PlaylistRow(playlist: playlists[i]),
                                  if (i < playlists.length - 1)
                                    Divider(
                                      height: 1,
                                      indent: 16,
                                      endIndent: 16,
                                      color: c.separator,
                                    ),
                                ],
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
      ),
    ),
    );
  }
}

class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({required this.playlist});

  final UserPlaylist playlist;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;

    return ListTile(
      minTileHeight: 56,
      leading: const SanctuaryIconTile(
        icon: Icons.playlist_play_rounded,
        size: 40,
      ),
      title: Text(
        playlist.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: c.ink,
        ),
      ),
      subtitle: RollingNumberText(
        '영상 ${playlist.videos.length}개',
        style: TextStyle(fontSize: 12.5, color: c.secondary),
      ),
      onTap: () {
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => PlaylistDetailScreen(playlistId: playlist.id),
          ),
        );
      },
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (playlist.videos.isNotEmpty)
            IconButton(
              tooltip: '전체 재생',
              onPressed: () => openPlaybackScreen(
                context,
                playlist.videos.first,
                playlist: playlist.videos,
              ),
              icon: Icon(Icons.play_arrow_rounded, color: c.accent),
            ),
          PopupMenuButton<String>(
            useRootNavigator: true,
            tooltip: '재생목록 관리',
            onSelected: (action) async {
              if (action == 'rename') {
                final nextName = await _promptPlaylistName(
                  context,
                  title: '재생목록 이름 변경',
                  initialValue: playlist.name,
                  confirmLabel: '저장',
                );
                if (nextName == null || !context.mounted) return;
                await state.renamePlaylist(playlist.id, nextName);
              } else if (action == 'delete') {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: const Text('재생목록 삭제'),
                    content: Text(
                      '‘${playlist.name}’ 목록을 삭제할까요?\n목록만 지워지고 원본 영상과 저장 파일은 그대로 남아요.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        child: const Text('취소'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialog, true),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        child: const Text('삭제'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && context.mounted) {
                  await state.deletePlaylist(playlist.id);
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('이름 변경')),
              PopupMenuItem(value: 'delete', child: Text('목록 삭제')),
            ],
          ),
        ],
      ),
    );
  }
}

List<VideoItem> shuffledPlaylistVideos(List<VideoItem> videos, [Random? random]) {
  final copy = List<VideoItem>.from(videos);
  copy.shuffle(random ?? Random());
  return copy;
}


/// 5.26.201: playlist detail sort modes.
enum PlaylistSortOrder {
  manual('직접 정렬'),
  recentlyAdded('최근 담은 순'),
  newestDate('최신 날짜순'),
  oldestDate('오래된 날짜순'),
  titleAsc('제목 가나다순'),
  titleDesc('제목 역순');

  const PlaylistSortOrder(this.label);
  final String label;
}

/// Returns [videos] ordered by [order]. Stable for ties; empty dates go last.
List<VideoItem> sortPlaylistVideos(List<VideoItem> videos, PlaylistSortOrder order) {
  final indexed = [for (var i = 0; i < videos.length; i++) (i, videos[i])];
  int byDate(VideoItem a, VideoItem b, {required bool newestFirst}) {
    final ad = a.date.trim();
    final bd = b.date.trim();
    if (ad.isEmpty && bd.isEmpty) return 0;
    if (ad.isEmpty) return 1;
    if (bd.isEmpty) return -1;
    return newestFirst ? bd.compareTo(ad) : ad.compareTo(bd);
  }

  switch (order) {
    case PlaylistSortOrder.manual:
      break;
    case PlaylistSortOrder.recentlyAdded:
      indexed.sort((a, b) => b.$1.compareTo(a.$1));
    case PlaylistSortOrder.newestDate:
      indexed.sort((a, b) {
        final c = byDate(a.$2, b.$2, newestFirst: true);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    case PlaylistSortOrder.oldestDate:
      indexed.sort((a, b) {
        final c = byDate(a.$2, b.$2, newestFirst: false);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    case PlaylistSortOrder.titleAsc:
      indexed.sort((a, b) {
        final c = a.$2.title.trim().compareTo(b.$2.title.trim());
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    case PlaylistSortOrder.titleDesc:
      indexed.sort((a, b) {
        final c = b.$2.title.trim().compareTo(a.$2.title.trim());
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
  }
  return [for (final e in indexed) e.$2];
}

class PlaylistDetailScreen extends StatefulWidget {
  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
    this.random,
  });

  final String playlistId;
  final Random? random;

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  PlaylistSortOrder _sort = PlaylistSortOrder.manual;

  String get playlistId => widget.playlistId;
  Random? get random => widget.random;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;
    final matches = state.userPlaylists.where((p) => p.id == playlistId);
    final playlist = matches.isEmpty ? null : matches.first;

    if (playlist == null) {
      return Scaffold(
        backgroundColor: c.canvas,
        body: Column(
          children: [
            SanctuaryHeader(
              title: '재생목록',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: Center(
                child: Text(
                  '재생목록을 찾을 수 없어요.',
                  style: TextStyle(fontSize: 14, color: c.secondary),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final sortedVideos = sortPlaylistVideos(playlist.videos, _sort);
    final manualOrder = _sort == PlaylistSortOrder.manual;
    return Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: playlist.name,
            onBack: () => Navigator.of(context).maybePop(),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (playlist.videos.isNotEmpty)
                  IconButton(
                    key: const ValueKey('playlist-share-button'),
                    tooltip: '재생목록 공유',
                    icon: const Icon(Icons.share_rounded),
                    onPressed: () => showPlaylistShareSheet(context, playlist),
                  ),

              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 860),
                    child: sortedVideos.isEmpty
                        ? SanctuaryCard(
                            child: Text(
                              '담긴 영상이 없어요. 재생 화면이나 영상 카드에서 ‘재생목록에 추가’를 눌러 담아 보세요.',
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.5,
                                color: c.secondary,
                              ),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    FilledButton.icon(
                                      key: const ValueKey('playlist-play-from-start'),
                                      onPressed: () => openPlaybackScreen(
                                        context,
                                        sortedVideos.first,
                                        startAtMs: 0,
                                        ignoreResume: true,
                                        playlist: sortedVideos,
                                      ),
                                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                                      label: const Text('재생'),
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(0, 44),
                                        tapTargetSize: MaterialTapTargetSize.padded,
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      key: const ValueKey('playlist-play-shuffle'),
                                      onPressed: () {
                                        final shuffled = shuffledPlaylistVideos(
                                          sortedVideos,
                                          random,
                                        );
                                        openPlaybackScreen(
                                          context,
                                          shuffled.first,
                                          playlist: shuffled,
                                        );
                                      },
                                      icon: const Icon(Icons.shuffle_rounded, size: 17),
                                      label: const Text('셔플 재생'),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 44),
                                        tapTargetSize: MaterialTapTargetSize.padded,
                                      ),
                                    ),
                                    PopupMenuButton<PlaylistSortOrder>(
                                      useRootNavigator: true,
                                      key: const ValueKey('playlist-sort-menu'),
                                      tooltip: '정렬',
                                      initialValue: _sort,
                                      onSelected: (value) => setState(() => _sort = value),
                                      itemBuilder: (_) => [
                                        for (final option in PlaylistSortOrder.values)
                                          PopupMenuItem<PlaylistSortOrder>(
                                            key: ValueKey('playlist-sort-${option.name}'),
                                            value: option,
                                            child: Row(
                                              children: [
                                                Icon(
                                                  option == _sort
                                                      ? Icons.check_rounded
                                                      : Icons.sort_rounded,
                                                  size: 18,
                                                ),
                                                const SizedBox(width: 8),
                                                Text(option.label),
                                              ],
                                            ),
                                          ),
                                      ],
                                      child: Container(
                                        constraints: const BoxConstraints(minHeight: 44),
                                        padding: const EdgeInsets.symmetric(horizontal: 14),
                                        decoration: BoxDecoration(
                                          color: c.surfaceMuted,
                                          borderRadius: BorderRadius.circular(14),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.sort_rounded, size: 17, color: c.ink),
                                            const SizedBox(width: 6),
                                            Text(
                                              _sort.label,
                                              key: const ValueKey('playlist-sort-label'),
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: c.ink,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ReorderableListView.builder(
                                  key: const ValueKey('playlist-reorderable-list'),
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  buildDefaultDragHandles: false,
                                  itemCount: sortedVideos.length,
                                  onReorderItem: (oldIndex, newIndex) {
                                    if (!manualOrder) return;
                                    state.reorderPlaylistVideos(
                                      playlist.id,
                                      oldIndex,
                                      newIndex,
                                    );
                                  },
                                  itemBuilder: (context, i) {
                                    final video = sortedVideos[i];
                                    return Column(
                                      key: ValueKey('playlist-item-${video.resumeKey}'),
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        LongPressVideoPreview(
                                          inlineBelow: true,
                                          source: PreviewSource.video(
                                            title: video.title,
                                            url: video.url,
                                            thumbnail: video.thumbnail,
                                          ),
                                          child: _PlaylistTrackRow(
                                            index: i,
                                            video: video,
                                            active: state.playback.currentVideo?.url == video.url &&
                                                video.url.isNotEmpty,
                                            onTap: () => openPlaybackScreen(
                                              context,
                                              video,
                                              playlist: sortedVideos,
                                            ),
                                            trailing: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                if (manualOrder)
                                                  ReorderableDragStartListener(
                                                    index: i,
                                                    child: Padding(
                                                      padding: const EdgeInsets.all(8),
                                                      child: Icon(
                                                        Icons.drag_handle_rounded,
                                                        color: c.tertiary,
                                                      ),
                                                    ),
                                                  ),
                                                IconButton(
                                                  tooltip: '목록에서 빼기',
                                                  onPressed: () async {
                                                    final removed = video;
                                                    final index = playlist.videos.indexOf(video);
                                                    final messenger =
                                                        ScaffoldMessenger.of(context);
                                                    await state.removeVideoFromPlaylist(
                                                      playlist.id,
                                                      removed,
                                                    );
                                                    messenger
                                                      ..clearSnackBars()
                                                      ..showSnackBar(
                                                        SnackBar(
                                                          content: Text(
                                                            '‘${playlist.name}’에서 뺐어요',
                                                          ),
                                                          action: SnackBarAction(
                                                            label: '되돌리기',
                                                            onPressed: () =>
                                                                state.restoreVideoToPlaylist(
                                                              playlist.id,
                                                              removed,
                                                              index,
                                                            ),
                                                          ),
                                                        ),
                                                      );
                                                  },
                                                  icon: Icon(
                                                    Icons.remove_circle_outline_rounded,
                                                    color: c.tertiary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if (i < sortedVideos.length - 1)
                                          const SizedBox(height: 8),
                                      ],
                                    );
                                  },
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
    );
  }
}

/// 5.26.199: compact 성경대학 lecture-list style row — number (or equalizer when
/// playing) + title + date, highlighted when it is the current track.
class _PlaylistTrackRow extends StatelessWidget {
  const _PlaylistTrackRow({
    required this.index,
    required this.video,
    required this.active,
    required this.onTap,
    required this.trailing,
  });

  final int index;
  final VideoItem video;
  final bool active;
  final VoidCallback onTap;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Material(
      key: active ? const ValueKey('playlist-active-track') : null,
      color: active ? c.softRed : c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: active ? c.accent : c.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              SizedBox(
                width: 32,
                child: Center(
                  child: active
                      ? Icon(Icons.equalizer_rounded, color: c.accent, size: 22)
                      : Text(
                          '${index + 1}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: c.accent,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 10),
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
                      Text(
                        video.date,
                        style: TextStyle(fontSize: 12, color: c.tertiary),
                      ),
                    ],
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}
