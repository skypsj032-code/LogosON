import '../widgets/mini_player_dock.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/bible_college_api.dart';
import '../theme/logos_tokens.dart';
import '../widgets/modern_search_bar.dart';
import '../widgets/logos_motion.dart';
import '../widgets/sanctuary_widgets.dart';
import 'bible_college_player_screen.dart';
import 'bible_college_quiz_screen.dart';

/// Opens a normal YouTube page in the external app/browser (never extracts streams).
Future<bool> openBibleCollegeUrl(Uri uri) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return true;
  } catch (_) {
    // Fall through to the platform default handler.
  }
  try {
    return await launchUrl(uri, mode: LaunchMode.platformDefault);
  } catch (_) {
    return false;
  }
}

/// 5.26.196: 성경대학 — NOKEAD (@jeesfather) lectures grouped by playlist.
/// Independent from 예배 / 예배 다시보기.
class BibleCollegeScreen extends StatefulWidget {
  const BibleCollegeScreen({super.key, this.api, this.openUrl, this.embedBuilder});

  final BibleCollegeApi? api;
  final Future<bool> Function(Uri uri)? openUrl;

  /// Test hook forwarded to [BibleCollegePlayerScreen].
  final Widget Function(String videoId)? embedBuilder;

  @override
  State<BibleCollegeScreen> createState() => _BibleCollegeScreenState();
}

class _BibleCollegeScreenState extends State<BibleCollegeScreen> {
  late final BibleCollegeApi _api = widget.api ?? BibleCollegeApi();
  final TextEditingController _search = TextEditingController();
  final ScrollController _chipScroll = ScrollController();

  List<BibleCollegePlaylist> _playlists = BibleCollegeApi.fallbackPlaylists;
  bool _loadingPlaylists = true;
  String? _selectedId;
  final Map<String, List<BibleCollegeVideo>> _videos = {};
  final Set<String> _loadingVideos = {};
  final Map<String, String> _videoErrors = {};
  String _query = '';

  @override
  void initState() {
    super.initState();
    unawaited(_loadPlaylists());
  }

  @override
  void dispose() {
    _search.dispose();
    _chipScroll.dispose();
    if (widget.api == null) _api.close();
    super.dispose();
  }

  Future<void> _loadPlaylists() async {
    setState(() => _loadingPlaylists = true);
    final list = await _api.fetchPlaylists();
    if (!mounted) return;
    setState(() {
      _playlists = list;
      _loadingPlaylists = false;
    });
  }

  Future<void> _loadVideos(String playlistId, {bool force = false}) async {
    if (_loadingVideos.contains(playlistId)) return;
    if (!force && _videos.containsKey(playlistId)) return;
    setState(() {
      _loadingVideos.add(playlistId);
      _videoErrors.remove(playlistId);
    });
    try {
      final videos = await _api.fetchPlaylistVideos(playlistId);
      if (!mounted) return;
      setState(() => _videos[playlistId] = videos);
    } catch (_) {
      if (!mounted) return;
      setState(() => _videoErrors[playlistId] = '강의를 불러오지 못했어요. 연결을 확인해 주세요.');
    } finally {
      if (mounted) setState(() => _loadingVideos.remove(playlistId));
    }
  }

  void _select(String? playlistId) {
    if (_selectedId == playlistId) return;
    setState(() {
      _selectedId = playlistId;
      _query = '';
      _search.clear();
    });
    if (playlistId != null) unawaited(_loadVideos(playlistId));
  }

  Future<void> _refresh() async {
    await _loadPlaylists();
    final id = _selectedId;
    if (id != null) await _loadVideos(id, force: true);
  }

  Future<void> _open(Uri uri) async {
    final opener = widget.openUrl ?? openBibleCollegeUrl;
    final ok = await opener(uri);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(content: Text('YouTube를 열 수 없어요.')),
      );
    }
  }

  /// 5.26.198: lectures play inside LogosON with the official YouTube embed.
  void _playLecture(
    BibleCollegePlaylist playlist,
    List<BibleCollegeVideo> playlistVideos,
    BibleCollegeVideo video,
  ) {
    Navigator.of(context, rootNavigator: true).push<void>(
      LogosSheetRoute<void>(
        builder: (_) => BibleCollegePlayerScreen(
          initialVideo: video,
          playlistTitle: playlist.title,
          playlistVideos: playlistVideos,
          openUrl: widget.openUrl,
          embedBuilder: widget.embedBuilder,
        ),
      ),
    );
  }

  bool _matches(String text) {
    final q = _query.trim().toLowerCase();
    return q.isEmpty || text.toLowerCase().contains(q);
  }

  BibleCollegePlaylist? get _selected {
    final id = _selectedId;
    if (id == null) return null;
    for (final p in _playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final selected = _selected;
    return SwipeBackRegion(
      child: Column(
      children: [
        SanctuaryHeader(
          title: '성경대학',
          onBack: () => Navigator.of(context).maybePop(),
          trailing: IconButton(
            key: const ValueKey('bible-college-refresh'),
            tooltip: '새로고침',
            onPressed: _refresh,
            icon: Icon(Icons.refresh_rounded, color: c.ink),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          key: const ValueKey('bible-college-open-quiz'),
                          onPressed: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => const BibleCollegeQuizPickerScreen(),
                            ),
                          ),
                          icon: const Icon(Icons.quiz_rounded, size: 18),
                          label: const Text('강의 요약 · 복습 퀴즈'),
                        ),
                      ),
                        Text(
                          '성경 공부 · 강좌',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: c.tertiary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ModernSearchBar(
                          controller: _search,
                          hintText: selected == null
                              ? '재생목록 이름으로 찾기'
                              : '이 재생목록에서 강의 찾기',
                          onSubmit: () => setState(() => _query = _search.text),
                          onChanged: (v) => setState(() => _query = v),
                          onClear: () => setState(() => _query = ''),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    key: const ValueKey('bible-college-chips'),
                    constraints: const BoxConstraints(minHeight: 48),
                    child: SingleChildScrollView(
                      controller: _chipScroll,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          SanctuaryFilterChip(
                            key: const ValueKey('bible-college-chip-all'),
                            label: '전체',
                            selected: _selectedId == null,
                            onTap: () => _select(null),
                          ),
                          for (final p in _playlists) ...[
                            const SizedBox(width: 8),
                            SanctuaryFilterChip(
                              key: ValueKey('bible-college-chip-${p.id}'),
                              label: p.title,
                              selected: _selectedId == p.id,
                              onTap: () => _select(p.id),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (_loadingPlaylists)
                    const LinearProgressIndicator(minHeight: 2)
                  else
                    const SizedBox(height: 2),
                  Expanded(
                    child: selected == null
                        ? _buildPlaylistGrid(c)
                        : _buildVideoList(c, selected),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
    );
  }

  Widget _empty(LogosColors c, String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(text, style: TextStyle(color: c.tertiary, fontSize: 14)),
        ),
      );

  Widget _buildPlaylistGrid(LogosColors c) {
    final items = _playlists.where((p) => _matches(p.title)).toList();
    if (items.isEmpty) return _empty(c, '검색 결과가 없어요.');
    return ListView.separated(
      key: const ValueKey('bible-college-playlists'),
      padding: EdgeInsets.fromLTRB(16, 10, 16, 24 + MiniPlayerClearance.of(context)),
      itemCount: items.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        if (i == 0) {
          return Text(
            _query.trim().isEmpty
                ? '재생목록 ${items.length}개'
                : '검색 결과 ${items.length}건',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: c.tertiary,
            ),
          );
        }
        final p = items[i - 1];
        return _PlaylistCard(
          playlist: p,
          onOpen: () => _select(p.id),
          onOpenYoutube: () => _open(Uri.parse(p.playlistUrl)),
        );
      },
    );
  }

  Widget _buildVideoList(LogosColors c, BibleCollegePlaylist playlist) {
    final id = playlist.id;
    final loading = _loadingVideos.contains(id);
    final error = _videoErrors[id];
    final all = _videos[id];

    Widget body;
    if (all == null && loading) {
      body = const SanctuaryVideoListSkeleton(count: 3);
    } else if (all == null && error != null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error, style: TextStyle(color: c.tertiary)),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('bible-college-retry'),
              onPressed: () => _loadVideos(id, force: true),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('다시 시도'),
            ),
            TextButton(
              onPressed: () => _open(Uri.parse(playlist.playlistUrl)),
              child: const Text('YouTube에서 재생목록 보기'),
            ),
          ],
        ),
      );
    } else {
      final source = all ?? const <BibleCollegeVideo>[];
      final items = <(int, BibleCollegeVideo)>[
        for (var i = 0; i < source.length; i++)
          if (_matches(source[i].title)) (i + 1, source[i]),
      ];
      if (items.isEmpty) {
        body = _empty(c, '검색 결과가 없어요.');
      } else {
        body = ListView.separated(
          key: ValueKey('bible-college-videos-$id'),
          padding: EdgeInsets.fromLTRB(16, 6, 16, 24 + MiniPlayerClearance.of(context)),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, i) {
            final (number, v) = items[i];
            return StaggerIn(group: 'bible-college', index: i, child: _LectureCard(
              number: number,
              video: v,
              onTap: () => _playLecture(playlist, source, v),
            ));
          },
        );
      }
    }

    return SwipeBackRegion(
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  all == null
                      ? playlist.title
                      : '${playlist.title} · ${all.length}강',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('bible-college-open-playlist'),
                tooltip: 'YouTube에서 재생목록 보기',
                onPressed: () => _open(Uri.parse(playlist.playlistUrl)),
                icon: Icon(Icons.open_in_new_rounded, size: 20, color: c.accent),
              ),
            ],
          ),
        ),
        Expanded(child: body),
      ],
    ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.url, required this.width});

  final String url;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final placeholder = ColoredBox(
      color: c.surfaceMuted,
      child: Center(
        child: Icon(Icons.menu_book_rounded, color: c.tertiary, size: 26),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: width,
        height: width * 9 / 16,
        child: url.isEmpty
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    required this.playlist,
    required this.onOpen,
    required this.onOpenYoutube,
  });

  final BibleCollegePlaylist playlist;
  final VoidCallback onOpen;
  final VoidCallback onOpenYoutube;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              _Thumb(url: playlist.thumbnailUrl, width: 112),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (playlist.videoCountText.isNotEmpty) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: c.surfaceMuted,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              playlist.videoCountText,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: c.tertiary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            '재생목록 보기',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: c.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'YouTube에서 재생목록 보기',
                onPressed: onOpenYoutube,
                icon: Icon(Icons.playlist_play_rounded, color: c.accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LectureCard extends StatelessWidget {
  const _LectureCard({
    required this.number,
    required this.video,
    required this.onTap,
  });

  final int number;
  final BibleCollegeVideo video;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: c.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Stack(
                children: [
                  _Thumb(url: video.thumbnailUrl, width: 128),
                  if (video.durationText.isNotEmpty)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          video.durationText,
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
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$number강',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: c.accent,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      video.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    if (video.publishedText.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        video.publishedText,
                        style: TextStyle(fontSize: 12, color: c.tertiary),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.play_circle_outline_rounded, color: c.accent),
            ],
          ),
        ),
      ),
    );
  }
}
