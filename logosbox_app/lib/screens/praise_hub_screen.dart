import '../widgets/mini_player_dock.dart';
import '../widgets/logos_motion.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/ybs_catalog.dart';
import '../services/app_state.dart';
import '../services/audio_preferences_209.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';

/// 5.26.209: 「찬양」 hub filters. Each filter maps to YBSTV section codes.
enum PraiseFilter {
  all('전체', ['BS202', 'BS203', 'BS204', 'BS201', 'BS111', 'BS200']),
  worship('예배 찬양', ['BS202']),
  offering('예물찬양 · 특송', ['BS203', 'BS204']),
  choir('찬양대', ['BS201']),
  prayer('찬양기도 · 집회', ['BS111', 'BS200']);

  const PraiseFilter(this.label, this.codes);
  final String label;
  final List<String> codes;
}

class PraiseHubScreen extends StatefulWidget {
  const PraiseHubScreen({super.key, this.loader});

  /// Test hook: replaces the network fetch for a section code.
  final Future<List<YbsVideo>> Function(String code)? loader;

  @override
  State<PraiseHubScreen> createState() => _PraiseHubScreenState();
}

class _PraiseHubScreenState extends State<PraiseHubScreen> {
  PraiseFilter _filter = PraiseFilter.all;
  final Map<String, List<YbsVideo>> _cache = {};
  bool _loading = false;
  bool _starting = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<List<YbsVideo>> _fetch(String code) async {
    final loader = widget.loader;
    if (loader != null) return loader(code);
    final section = YbsCatalog.section(code);
    if (section == null) return const [];
    final api = AppStateScope.of(context).api;
    final res = await api.fetchYbsSection(section);
    return res.videos;
  }

  Future<void> _load() async {
    final ticket = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      for (final code in _filter.codes) {
        if (_cache.containsKey(code)) continue;
        final items = await _fetch(code);
        if (!mounted || ticket != _request) return;
        _cache[code] = items;
      }
    } catch (_) {
      if (!mounted || ticket != _request) return;
      _error = '찬양 목록을 불러오지 못했어요. 연결을 확인해 주세요.';
    }
    if (!mounted || ticket != _request) return;
    setState(() => _loading = false);
  }

  List<YbsVideo> get _items {
    final seen = <String>{};
    final out = <YbsVideo>[];
    for (final code in _filter.codes) {
      for (final v in _cache[code] ?? const <YbsVideo>[]) {
        if (seen.add(v.pageUrl)) out.add(v);
      }
    }
    return out;
  }

  Future<VideoItem?> _resolve(YbsVideo item) async {
    final api = AppStateScope.of(context).api;
    try {
      final stream = await api.resolveYbsStream(item.pageUrl);
      return VideoItem(
        title: item.title,
        date: item.date,
        url: stream,
        thumbnail: item.thumbnail,
        seq: YbsCatalog.sequence(item.pageUrl),
        detailUrl: item.pageUrl,
        source: 'ybs',
        category: '찬양',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _play(YbsVideo item, {bool audioOnly = false}) async {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(content: Text('영상 주소를 불러오는 중입니다…')));
    ResolvingItems218.start(item.pageUrl);
    final video = await _resolve(item);
    ResolvingItems218.stop(item.pageUrl);
    if (!mounted) return;
    if (video == null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('이 영상의 스트림 주소를 찾지 못했어요.')));
      return;
    }
    ScaffoldMessenger.of(context).clearSnackBars();
    await openPlaybackScreen(context, video, audioOnly: audioOnly);
  }

  /// 전체 듣기 / 셔플 재생: resolves the list and plays it as one queue in
  /// listen mode, so volume stabilization and crossfade apply between songs.
  Future<void> _playAll({required bool shuffle}) async {
    final items = List<YbsVideo>.from(_items);
    if (items.isEmpty || _starting) return;
    if (shuffle) items.shuffle(Random());
    setState(() => _starting = true);
    final resolved = <VideoItem>[];
    // Resolve the first playable item first so playback starts quickly.
    var index = 0;
    while (index < items.length && resolved.isEmpty) {
      final v = await _resolve(items[index]);
      index++;
      if (v != null) resolved.add(v);
    }
    if (!mounted) return;
    if (resolved.isEmpty) {
      setState(() => _starting = false);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('재생할 수 있는 찬양을 찾지 못했어요.')));
      return;
    }
    final rest = items.sublist(index);
    final playback = AppStateScope.of(context).playback;
    await AudioPreferences209.instance.load();
    if (!mounted) return;
    setState(() => _starting = false);
    unawaited(openPlaybackScreen(context, resolved.first, audioOnly: true, playlist: resolved));
    // Remaining songs are resolved in the background and appended to the queue.
    unawaited(() async {
      for (final item in rest) {
        if (!mounted) return;
        final v = await _resolve(item);
        if (v == null) continue;
        if (playback.currentVideo == null) return;
        playback.addToCurrentQueue(v);
      }
    }());
  }

  // 5.26.210: selection for the wide (>= 900dp) detail pane.
  YbsVideo? _paneSelected;

  Widget _paneDetail(LogosColors c) {
    final item = _paneSelected;
    if (item == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('찬양을 고르면 여기에 자세히 보여요.',
              style: TextStyle(fontSize: 14, color: c.secondary)),
        ),
      );
    }
    return ListView(
      key: const ValueKey('praise-detail-pane'),
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MiniPlayerClearance.of(context)),
      children: [
        if (item.thumbnail.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(item.thumbnail, height: 180, fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink()),
          ),
        const SizedBox(height: 12),
        Text(item.title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.ink)),
        if (item.date.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(item.date, style: TextStyle(fontSize: 13, color: c.secondary)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const ValueKey('praise-detail-play'),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => _play(item),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('영상으로 보기'),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          key: const ValueKey('praise-detail-listen'),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => _play(item, audioOnly: true),
          icon: const Icon(Icons.headphones_rounded),
          label: const Text('듣기 모드로 재생'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final items = _items;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SanctuaryHeader(
            title: '찬양',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                for (final f in PraiseFilter.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: SanctuaryFilterChip(
                      key: ValueKey('praise-filter-${f.name}'),
                      label: f.label,
                      selected: _filter == f,
                      onTap: () {
                        if (_filter == f) return;
                        setState(() => _filter = f);
                        unawaited(_load());
                      },
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('praise-play-all'),
                    style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: items.isEmpty || _starting ? null : () => _playAll(shuffle: false),
                    icon: const Icon(Icons.headphones_rounded),
                    label: const Text('전체 듣기'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('praise-shuffle'),
                    style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: items.isEmpty || _starting ? null : () => _playAll(shuffle: true),
                    icon: const Icon(Icons.shuffle_rounded),
                    label: const Text('셔플 재생'),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: wide
                ? Row(
                    key: const ValueKey('praise-two-pane'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 11, child: _praiseList(c, items, wide: true)),
                      const VerticalDivider(width: 1),
                      Expanded(flex: 9, child: _paneDetail(c)),
                    ],
                  )
                : _praiseList(c, items, wide: false),
          ),
        ],
      ),
    ),
    );
  }

  Widget _praiseList(LogosColors c, List<YbsVideo> items, {required bool wide}) {
    if (_loading && items.isEmpty) {
      return const SanctuaryVideoListSkeleton(count: 3);
    }
    if (_error != null && items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: c.secondary),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('praise-retry-btn'),
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('다시 시도'),
              ),
            ],
          ),
        ),
      );
    }
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        color: c.accent,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 120),
            Center(child: Text('찬양 영상이 없어요.')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      color: c.accent,
      child: ListView.builder(
        key: const ValueKey('praise-list'),
        padding: EdgeInsets.only(bottom: MiniPlayerClearance.of(context)),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: items.length,
        itemBuilder: (context, i) {
                              final item = items[i];
                              final isSel = wide && _paneSelected?.pageUrl == item.pageUrl;
                              return StaggerIn(group: 'praise-list', index: i, child: ResolvingItemOverlay218(id: item.pageUrl, child: InkWell(
                                onTap: () {
                                  if (wide) {
                                    setState(() => _paneSelected = item);
                                    return;
                                  }
                                  _play(item);
                                },
                                child: Container(
                                  color: isSel ? c.softRed : Colors.transparent,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: SizedBox(
                                          width: 84,
                                          height: 50,
                                          child: item.thumbnail.isNotEmpty
                                              ? Image.network(
                                                  item.thumbnail,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, _, _) => ColoredBox(
                                                    color: c.surfaceMuted,
                                                    child: Icon(Icons.music_note_rounded, color: c.accent),
                                                  ),
                                                )
                                              : ColoredBox(
                                                  color: c.surfaceMuted,
                                                  child: Icon(Icons.music_note_rounded, color: c.accent),
                                                ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              item.title,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w600,
                                                color: c.ink,
                                              ),
                                            ),
                                            if (item.date.isNotEmpty) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                item.date,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(fontSize: 12, color: c.secondary),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: '듣기 모드로 재생',
                                        icon: Icon(Icons.headphones_rounded, color: c.secondary),
                                        onPressed: () => _play(item, audioOnly: true),
                                      ),
                                    ],
                                  ),
                                ),
                              )));
                            },
      ),
    );
  }
}
