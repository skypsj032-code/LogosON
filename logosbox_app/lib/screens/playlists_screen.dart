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
      content: TextField(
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
  controller.dispose();
  return result;
}

Future<void> showAddToPlaylistSheet(
  BuildContext context,
  VideoItem video,
) async {
  await showModalBottomSheet<void>(
    context: context,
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
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(content: Text('‘$name’ 재생목록에 추가했어요.')),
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
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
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
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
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
            ),
          const SizedBox(height: 8),
        ],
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

    return Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '재생목록',
            onBack: () => Navigator.of(context).maybePop(),
            trailing: TextButton.icon(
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
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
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
                                    if (name == null || !context.mounted) return;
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
      subtitle: Text(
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

class PlaylistDetailScreen extends StatelessWidget {
  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
    this.random,
  });

  final String playlistId;
  final Random? random;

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

    return Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: playlist.name,
            onBack: () => Navigator.of(context).maybePop(),
            trailing: playlist.videos.isNotEmpty
                ? TextButton.icon(
                    onPressed: () => openPlaybackScreen(
                      context,
                      playlist.videos.first,
                      playlist: playlist.videos,
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('전체 재생'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                  )
                : null,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 860),
                    child: playlist.videos.isEmpty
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
                                    OutlinedButton.icon(
                                      key: const ValueKey('playlist-play-from-start'),
                                      onPressed: () => openPlaybackScreen(
                                        context,
                                        playlist.videos.first,
                                        startAtMs: 0,
                                        ignoreResume: true,
                                        playlist: playlist.videos,
                                      ),
                                      icon: const Icon(Icons.replay_rounded, size: 17),
                                      label: const Text('처음부터 재생'),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 44),
                                        tapTargetSize: MaterialTapTargetSize.padded,
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      key: const ValueKey('playlist-play-shuffle'),
                                      onPressed: () {
                                        final shuffled = shuffledPlaylistVideos(
                                          playlist.videos,
                                          random,
                                        );
                                        openPlaybackScreen(
                                          context,
                                          shuffled.first,
                                          playlist: shuffled,
                                        );
                                      },
                                      icon: const Icon(Icons.shuffle_rounded, size: 17),
                                      label: const Text('무작위 재생'),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 44),
                                        tapTargetSize: MaterialTapTargetSize.padded,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SanctuaryCard(
                                padding: EdgeInsets.zero,
                                child: ReorderableListView.builder(
                                  key: const ValueKey('playlist-reorderable-list'),
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  buildDefaultDragHandles: false,
                                  itemCount: playlist.videos.length,
                                  onReorderItem: (oldIndex, newIndex) =>
                                      state.reorderPlaylistVideos(
                                    playlist.id,
                                    oldIndex,
                                    newIndex,
                                  ),
                                  itemBuilder: (context, i) {
                                    final video = playlist.videos[i];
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
                                          child: ListTile(
                                          minTileHeight: 56,
                                          leading: CircleAvatar(
                                            radius: 15,
                                            backgroundColor: c.surfaceMuted,
                                            child: Text(
                                              '${i + 1}',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: c.ink,
                                              ),
                                            ),
                                          ),
                                          title: Text(
                                            video.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: c.ink,
                                            ),
                                          ),
                                          subtitle: video.date.isNotEmpty
                                              ? Text(
                                                  video.date,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: c.secondary,
                                                  ),
                                                )
                                              : null,
                                          onTap: () => openPlaybackScreen(
                                            context,
                                            video,
                                            playlist: playlist.videos,
                                          ),
                                          trailing: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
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
                                                  final index = i;
                                                  final messenger =
                                                      ScaffoldMessenger.of(context);
                                                  await state.removeVideoFromPlaylist(
                                                    playlist.id,
                                                    removed,
                                                  );
                                                  messenger
                                                    ..hideCurrentSnackBar()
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
                                        if (i < playlist.videos.length - 1)
                                          Divider(
                                            height: 1,
                                            indent: 16,
                                            endIndent: 16,
                                            color: c.separator,
                                          ),
                                      ],
                                    );
                                  },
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
    );
  }
}
