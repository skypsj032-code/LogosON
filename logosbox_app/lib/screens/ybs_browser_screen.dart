import '../widgets/mini_player_dock.dart';
import '../widgets/logos_motion.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/ybs_catalog.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';
import 'playlists_screen.dart';

class YbsBrowserScreen extends StatefulWidget {
  const YbsBrowserScreen({super.key, this.initialGroupKey});

  final String? initialGroupKey;

  @override
  State<YbsBrowserScreen> createState() => _YbsBrowserScreenState();
}

class _YbsBrowserScreenState extends State<YbsBrowserScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  YbsGroup? _selectedGroup;
  YbsSection? _selectedSection;
  String _searchQuery = '';
  int _page = 1;
  int _lastPage = 0;
  bool _loading = false;
  String? _error;
  List<YbsVideo> _videos = const [];

  @override
  void initState() {
    super.initState();
    if (widget.initialGroupKey != null) {
      _selectedGroup = YbsCatalog.group(widget.initialGroupKey!);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String get _headerTitle {
    if (_searchQuery.isNotEmpty) return 'YBSTV 검색';
    if (_selectedSection != null) return _selectedSection!.title;
    if (_selectedGroup != null) return _selectedGroup!.title;
    return 'YBSTV 분류';
  }

  Future<void> _loadSection(YbsSection section, {int page = 1}) async {
    final state = AppStateScope.of(context);
    setState(() {
      _selectedSection = section;
      _searchQuery = '';
      _page = page;
      _loading = true;
      _error = null;
    });
    try {
      final res = await state.api.fetchYbsSection(section, page: page);
      if (!mounted) return;
      setState(() {
        _videos = res.videos;
        _lastPage = res.lastPage;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'YBSTV 목록을 불러오지 못했어요.';
      });
    }
  }

  Future<void> _runSearch(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final state = AppStateScope.of(context);
    if (page == 1) await state.rememberSearch(trimmed);
    if (!mounted) return;
    setState(() {
      _searchQuery = trimmed;
      _selectedSection = null;
      _page = page;
      _lastPage = 0;
      _loading = true;
      _error = null;
    });
    try {
      final list = await state.api.searchYbs(trimmed, page: page);
      if (!mounted) return;
      setState(() {
        _videos = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'YBSTV 검색 결과를 불러오지 못했어요.';
      });
    }
  }

  /// 5.26.201: resolve a YBSTV page to a playable [VideoItem] for card actions.
  Future<void> _withYbsVideo(YbsVideo item, Future<void> Function(VideoItem) action) async {
    final state = AppStateScope.of(context);
    try {
      ResolvingItems218.start(item.pageUrl);
      late final String stream;
      try {
        stream = await state.api.resolveYbsStream(item.pageUrl);
      } finally {
        ResolvingItems218.stop(item.pageUrl);
      }
      if (!mounted) return;
      await action(VideoItem(
        title: item.title,
        date: item.date,
        url: stream,
        thumbnail: item.thumbnail,
        seq: YbsCatalog.sequence(item.pageUrl),
        detailUrl: item.pageUrl,
        source: 'ybs',
      ));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(content: Text('이 영상의 스트림 주소를 찾지 못했어요.')),
      );
    }
  }

  Future<void> _playYbsVideo(YbsVideo item, {bool audioOnly = false}) async {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
      const SnackBar(content: Text('영상 주소를 불러오는 중입니다…')),
    );
    await _withYbsVideo(
      item,
      (video) => openPlaybackScreen(context, video, audioOnly: audioOnly),
    );
  }

  bool _handleInnerBack() {
    if (_searchQuery.isNotEmpty) {
      setState(() {
        _searchQuery = '';
        _videos = const [];
      });
      return true;
    }
    if (_selectedSection != null) {
      setState(() {
        _selectedSection = null;
        _videos = const [];
      });
      return true;
    }
    if (_selectedGroup != null && widget.initialGroupKey == null) {
      setState(() => _selectedGroup = null);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;

    return SwipeBackRegion(
      child: PopScope(
      canPop: _searchQuery.isEmpty &&
          _selectedSection == null &&
          (_selectedGroup == null || widget.initialGroupKey != null),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleInnerBack();
      },
      child: Scaffold(
        backgroundColor: c.canvas,
        body: Column(
          children: [
            SanctuaryHeader(
              title: _headerTitle,
              onBack: () {
                if (!_handleInnerBack()) {
                  Navigator.of(context).maybePop();
                }
              },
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
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _searchCtrl,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: _runSearch,
                                  decoration: InputDecoration(
                                    hintText: 'YBSTV 전체 영상 검색',
                                    prefixIcon: Icon(
                                      Icons.search_rounded,
                                      color: c.tertiary,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: () => _runSearch(_searchCtrl.text),
                                style: FilledButton.styleFrom(
                                  backgroundColor: c.softRed,
                                  foregroundColor: c.accent,
                                  side: BorderSide(color: c.softAccentBorder),
                                ),
                                child: const Text('검색'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          if (_selectedSection != null || _searchQuery.isNotEmpty)
                            ..._buildVideoResults(c)
                          else if (_selectedGroup != null)
                            SanctuaryMenuGroup(
                              children: _selectedGroup!.sections
                                  .map(
                                    (sec) => SanctuaryMenuRow(
                                      icon: Icons.play_circle_outline_rounded,
                                      title: sec.title,
                                      onTap: () => _loadSection(sec),
                                    ),
                                  )
                                  .toList(growable: false),
                            )
                          else
                            ...YbsCatalog.groups.map(
                              (group) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: SanctuaryCard(
                                  onTap: () =>
                                      setState(() => _selectedGroup = group),
                                  child: Row(
                                    children: [
                                      const SanctuaryIconTile(
                                        icon: Icons.video_library_rounded,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              group.title,
                                              style: TextStyle(
                                                fontSize: 15.5,
                                                fontWeight: FontWeight.w700,
                                                color: c.ink,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              group.description,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: c.secondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        color: c.tertiary,
                                      ),
                                    ],
                                  ),
                                ),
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
    ),
    );
  }

  List<Widget> _buildVideoResults(LogosColors c) {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 32),
          child: SanctuaryVideoListSkeleton(count: 3),
        ),
      ];
    }
    if (_error != null) {
      return [
        SanctuaryCard(
          child: Column(
            children: [
              Text(_error!, style: TextStyle(color: c.secondary)),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  if (_searchQuery.isNotEmpty) {
                    _runSearch(_searchQuery, page: _page);
                  } else if (_selectedSection != null) {
                    _loadSection(_selectedSection!, page: _page);
                  }
                },
                child: const Text('다시 시도'),
              ),
            ],
          ),
        ),
      ];
    }
    if (_videos.isEmpty) {
      return [
        SanctuaryCard(
          child: Text('표시할 YBSTV 영상이 없어요.', style: TextStyle(color: c.secondary)),
        ),
      ];
    }

    return [
      ..._videos.map(
        (v) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ResolvingItemOverlay218(
          id: v.pageUrl,
          child: VideoPosterCard(
            video: VideoItem(
              title: v.title,
              date: v.date,
              url: v.pageUrl,
              thumbnail: v.thumbnail,
              category: 'YBSTV',
            ),
            onPlay: () => _playYbsVideo(v),
            onListen: () => _playYbsVideo(v, audioOnly: true),
            onAddToPlaylist: () => _withYbsVideo(
              v,
              (video) => showAddToPlaylistSheet(context, video),
            ),
          ),
          ),
        ),
      ),
      if (_selectedSection != null || _searchQuery.isNotEmpty)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            OutlinedButton(
              onPressed: _page > 1
                  ? () => _selectedSection != null
                      ? _loadSection(_selectedSection!, page: _page - 1)
                      : _runSearch(_searchQuery, page: _page - 1)
                  : null,
              child: const Text('이전 페이지'),
            ),
            Text(
              _lastPage > 0 ? '$_page / $_lastPage 페이지' : '$_page 페이지',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: c.secondary,
              ),
            ),
            OutlinedButton(
              onPressed: (_lastPage == 0 || _page < _lastPage)
                  ? () => _selectedSection != null
                      ? _loadSection(_selectedSection!, page: _page + 1)
                      : _runSearch(_searchQuery, page: _page + 1)
                  : null,
              child: const Text('다음 페이지'),
            ),
          ],
        ),
    ];
  }
}
