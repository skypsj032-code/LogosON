import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/church_api.dart';
import '../data/models.dart';
import '../data/ybs_catalog.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/modern_search_bar.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/confirm_dialog.dart';
import 'playback_launcher.dart';
import 'playlists_screen.dart';

class VideoSearchScreen extends StatefulWidget {
  const VideoSearchScreen({super.key});

  @override
  State<VideoSearchScreen> createState() => _VideoSearchScreenState();
}

class _VideoSearchScreenState extends State<VideoSearchScreen> {
  final TextEditingController _ctrl = TextEditingController();
  String _categoryKey = '';
  List<VideoItem> _results = const [];
  List<YbsVideo> _ybsResults = const [];
  List<String> _trends = const [];
  int _page = 1;
  int _searchSeq = 0;
  bool _hasMore = false;
  bool _loadingMore = false;
  bool _searching = false;
  bool _searchingYbs = false;
  bool _hasSearched = false;
  String? _error;

  static const _categories = [
    ('', '전체'),
    ('SERMON', '설교'),
    ('B139', '설교 다시보기'),
    ('B140', '찬양'),
    ('B141', '뉴스'),
    ('B142', '문화·행사'),
    ('B143', '기획·특집'),
    ('B144', '어린이'),
  ];

  List<YbsVideo> _filterYbsByCategory(List<YbsVideo> items, {String? categoryKey}) {
    final key = categoryKey ?? _categoryKey;
    if (key.isEmpty) return items;
    final groupKey = key == 'SERMON' ? 'B139' : key;
    final group = YbsCatalog.group(groupKey);
    if (group == null) return items;
    final codes = group.sections.map((s) => s.code).toSet();
    return items.where((v) {
      final sec = YbsCatalog.sectionForUrl(v.pageUrl);
      return sec != null && codes.contains(sec.code);
    }).toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadTrends());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _loadTrends() async {
    final state = AppStateScope.of(context);
    try {
      final list = await state.api.fetchSearchTrends();
      if (mounted) setState(() => _trends = list);
    } catch (_) {}
  }

  Future<void> _submit([String? overrideQuery, bool fromTrend = false]) async {
    final query = (overrideQuery ?? _ctrl.text).trim();
    if (overrideQuery != null) {
      _ctrl.text = overrideQuery;
      _ctrl.selection = TextSelection.collapsed(offset: overrideQuery.length);
    }
    if (query.isEmpty) return;

    final state = AppStateScope.of(context);
    await state.rememberSearch(query);
    if (!mounted) return;
    final seq = ++_searchSeq;
    final categoryKey = _categoryKey;
    setState(() {
      _searching = true;
      _searchingYbs = true;
      _hasSearched = true;
      _page = 1;
      _hasMore = false;
      _results = const [];
      _ybsResults = const [];
      _error = null;
    });
    // Render YBSTV results independently so a slow archive response (up to 12s)
    // never blocks LogosON search results from showing immediately.
    unawaited(
      state.api
          .searchYbs(query, page: 1)
          .then((list) => _filterYbsByCategory(list, categoryKey: categoryKey))
          .then((ybsItems) {
            if (!mounted || seq != _searchSeq) return;
            setState(() {
              _ybsResults = ybsItems;
              _searchingYbs = false;
            });
          })
          .catchError((Object _) {
            if (!mounted || seq != _searchSeq) return;
            setState(() => _searchingYbs = false);
          }),
    );
    try {
      final items = await state.api.searchVideos(
        query,
        categoryKey: categoryKey,
        page: 1,
      );
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = items;
        // 5.26.195: searchVideos returns the full match set on page 1.
        _hasMore = false;
        _searching = false;
      });
      if (!fromTrend && state.playbackSettings.usageStatsSend && items.isNotEmpty) {
        final matched = items
            .map((item) => ChurchApi.publicTrendTerm(item.title, query))
            .firstWhere((t) => t.isNotEmpty, orElse: () => '');
        if (matched.isNotEmpty) {
          final clientId = await state.store.trendClientId();
          unawaited(state.api.voteSearchTrend(matched, clientId));
        }
      }
    } catch (_) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searching = false;
        _error = '검색 결과를 불러오지 못했어요. 잠시 후 다시 시도해 주세요.';
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final query = _ctrl.text.trim();
    if (query.isEmpty) return;
    final state = AppStateScope.of(context);
    setState(() => _loadingMore = true);
    try {
      final nextPage = _page + 1;
      final extra = await state.api.searchVideos(
        query,
        categoryKey: _categoryKey,
        page: nextPage,
      );
      if (!mounted) return;
      final seen = _results.map((e) => e.url).toSet();
      final fresh = extra.where((e) => seen.add(e.url)).toList();
      setState(() {
        _results = [..._results, ...fresh];
        _page = nextPage;
        _hasMore = extra.length >= 25 && fresh.isNotEmpty;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _searchYbs() async {
    final query = _ctrl.text.trim();
    if (query.isEmpty || _searchingYbs) return;
    final state = AppStateScope.of(context);
    setState(() => _searchingYbs = true);
    try {
      final found = _filterYbsByCategory(await state.api.searchYbs(query));
      if (!mounted) return;
      setState(() {
        _ybsResults = found;
        _searchingYbs = false;
      });
    } catch (_) {
      if (mounted) setState(() => _searchingYbs = false);
    }
  }

  /// 5.26.201: resolve a YBSTV page to a playable [VideoItem] for card actions.
  Future<void> _withYbsVideo(YbsVideo item, Future<void> Function(VideoItem) action) async {
    final state = AppStateScope.of(context);
    try {
      final stream = await state.api.resolveYbsStream(item.pageUrl);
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
        const SnackBar(content: Text('YBSTV 영상 주소를 불러오지 못했어요.')),
      );
    }
  }

  Future<void> _playYbs(YbsVideo item, {bool audioOnly = false}) =>
      _withYbsVideo(item, (video) => openPlaybackScreen(context, video, audioOnly: audioOnly));

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;

    return Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '영상 검색',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 880),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ModernSearchBar(
                          controller: _ctrl,
                          hintText: '설교 제목 · 찬양 · 키워드 입력',
                          onSubmit: () => _submit(),
                          onClear: () => setState(() {
                            _hasSearched = false;
                            _results = const [];
                            _ybsResults = const [];
                            _error = null;
                          }),
                        ),
                        const SizedBox(height: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: _categories
                                .map(
                                  (cat) => Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: SanctuaryFilterChip(
                                      label: cat.$2,
                                      selected: _categoryKey == cat.$1,
                                      onTap: () {
                                        setState(() => _categoryKey = cat.$1);
                                        if (_hasSearched &&
                                            _ctrl.text.trim().isNotEmpty) {
                                          _submit();
                                        }
                                      },
                                    ),
                                  ),
                                )
                                .toList(growable: false),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (!_hasSearched) ...[
                          if (state.recentSearches.isNotEmpty) ...[
                            SanctuarySectionHeader(
                              title: '최근 검색어',
                              compact: true,
                              actionLabel: '모두 지우기',
                              onAction: () async {
                                final ok = await confirmDelete(
                                  context,
                                  title: '최근 검색어를 모두 지울까요?',
                                  confirmLabel: '지우기',
                                  confirmKey: const ValueKey('clear-searches-confirm'),
                                );
                                if (ok) await state.clearSearches();
                              },
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: state.recentSearches
                                  .map(
                                    (term) => InputChip(
                                      avatar: Icon(
                                        Icons.history_rounded,
                                        size: 17,
                                        color: c.tertiary,
                                      ),
                                      label: Text(term),
                                      labelStyle: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: c.ink,
                                      ),
                                      backgroundColor: c.surfaceMuted,
                                      side: BorderSide.none,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      deleteIcon: Icon(
                                        Icons.close_rounded,
                                        size: 16,
                                        color: c.tertiary,
                                      ),
                                      deleteButtonTooltipMessage: '이 검색어 지우기',
                                      onDeleted: () => state.removeSearch(term),
                                      onPressed: () => _submit(term, true),
                                    ),
                                  )
                                  .toList(growable: false),
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (_trends.isNotEmpty) ...[
                            const SanctuarySectionHeader(
                              title: '실시간 인기 검색어',
                              compact: true,
                            ),
                            SanctuaryCard(
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: _trends
                                    .map(
                                      (term) => SanctuaryFilterChip(
                                        label: term,
                                        selected: false,
                                        onTap: () => _submit(term, true),
                                      ),
                                    )
                                    .toList(growable: false),
                              ),
                            ),
                          ],
                        ] else if (_searching)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 32),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_error != null)
                          SanctuaryCard(
                            child: Column(
                              children: [
                                Text(
                                  _error!,
                                  style: TextStyle(color: c.secondary),
                                ),
                                const SizedBox(height: 12),
                                FilledButton(
                                  onPressed: () => _submit(),
                                  child: const Text('다시 검색'),
                                ),
                              ],
                            ),
                          )
                        else if (_results.isEmpty && _ybsResults.isEmpty)
                          SanctuaryCard(
                            child: Text(
                              '‘${_ctrl.text.trim()}’ 검색 결과가 없어요.',
                              style: TextStyle(color: c.secondary),
                            ),
                          )
                        else ...[
                          Padding(
                            key: const ValueKey('search-result-count'),
                            padding: const EdgeInsets.only(bottom: 10, left: 2),
                            child: Text(
                              '검색 결과 ${_results.length + _ybsResults.length}건',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: c.secondary,
                              ),
                            ),
                          ),
                          ..._results.map(
                            (v) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: VideoPosterCard(
                                video: v,
                                resume: state.resumeFor(v),
                                onPlay: () => openPlaybackScreen(context, v, playlist: _results),
                                onListen: () => openPlaybackScreen(
                                  context,
                                  v,
                                  audioOnly: true,
                                  playlist: _results,
                                ),
                                onAddToPlaylist: () => showAddToPlaylistSheet(context, v),
                              ),
                            ),
                          ),
                          if (_loadingMore)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (_hasMore)
                            OutlinedButton(
                              onPressed: _loadMore,
                              child: const Text('검색 결과 더 불러오기'),
                            ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _searchingYbs ? null : _searchYbs,
                            icon: const Icon(Icons.video_library_rounded, size: 18),
                            label: Text(_searchingYbs ? 'YBSTV 검색 중…' : 'YBSTV 아카이브에서 더 찾기'),
                          ),
                          if (_ybsResults.isNotEmpty) ...[
                            const SanctuarySectionHeader(title: 'YBSTV 검색 결과', compact: true),
                            ..._ybsResults.map(
                              (item) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: VideoPosterCard(
                                  video: VideoItem(
                                    title: item.title,
                                    date: item.date,
                                    url: item.pageUrl,
                                    thumbnail: item.thumbnail,
                                    category: 'YBSTV',
                                  ),
                                  onPlay: () => _playYbs(item),
                                  onListen: () => _playYbs(item, audioOnly: true),
                                  onAddToPlaylist: () => _withYbsVideo(
                                    item,
                                    (video) => showAddToPlaylistSheet(context, video),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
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
