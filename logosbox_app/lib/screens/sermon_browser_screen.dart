import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/church_api.dart';
import '../services/catalog_cache_service.dart';
import '../data/models.dart';
import '../data/sermon_filters.dart';
import '../data/sermon_series.dart';
import '../data/sermon_topics.dart';
import '../data/video_search_utils.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/modern_search_bar.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';
import 'playlists_screen.dart';
import 'sermon_series_screen.dart';

class SermonBrowserScreen extends StatefulWidget {
  const SermonBrowserScreen({
    super.key,
    this.initialTopic = '',
  });

  final String initialTopic;

  @override
  State<SermonBrowserScreen> createState() => _SermonBrowserScreenState();
}

class _SermonBrowserScreenState extends State<SermonBrowserScreen> {
  final TextEditingController _queryCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final List<VideoItem> _loaded = [];
  int _nextPage = 1;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;
  String _selectedTopic = '';
  String _selectedService = '';
  String _selectedYear = '전체';
  String _filterQuery = '';
  bool _archiveLoading = false;
  bool _archiveComplete = false;
  int _archiveToken = 0;

  // 5.26.199: the full archive can hold 5,000+ sermons; build cards in pages so
  // the list stays responsive.
  static const int _renderStep = 40;
  int _visibleLimit = _renderStep;

  /// 5.26.202: `시리즈` topic chip shows only real series (2+ sermons).
  static const String _seriesTopic = '시리즈';
  bool get _seriesOnly => _selectedTopic == _seriesTopic;

  /// 5.26.204: `시리즈` list sort (`최신순` default / `편수 많은 순`).
  SermonSeriesSort _seriesSort = SermonSeriesSort.latest;
  CatalogCacheStats? _cacheStats;

  static const _serviceFilters = [
    ('', '전체 설교'),
    ('주일1부', '주일 1부'),
    ('주일2부', '주일 2부'),
    ('주일3부', '주일 3부'),
    ('주일4부', '주일 4부'),
    ('삼일', '삼일예배'),
    ('금요철야', '금요철야'),
    ('성회', '성회·세미나'),
    ('새벽', '새벽·특별'),
    // 5.26.199: dedicated categories for Chinese-speaking and Deaf members.
    ('중국어', '중국어 설교'),
    ('수어', '수어 설교'),
  ];

  static const _chineseService = '중국어';
  static const _signService = '수어';

  @override
  void initState() {
    super.initState();
    _selectedTopic = widget.initialTopic;
    SermonArchiveDiskCache.revision.addListener(_refreshCacheStats);
    unawaited(_refreshCacheStats());
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInitial());
  }

  @override
  void dispose() {
    SermonArchiveDiskCache.revision.removeListener(_refreshCacheStats);
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _queryCtrl.dispose();
    super.dispose();
  }

  /// 5.26.199: the B139 archive (2001~) is loaded progressively in 500-item
  /// pages with up to [archiveParallel] requests in flight; each page is shown
  /// the moment it arrives (no waiting for the slowest page of a batch).
  /// Each failed page is retried once and never aborts the remaining pages.
  ///
  /// The server drops deleted/hidden rows, so a middle page can return fewer
  /// than [archivePageSize] items while later pages still have videos. Paging
  /// therefore stops only after two consecutive empty pages.
  ///
  /// A completed archive is persisted on disk. On the next visit/app start the
  /// saved list is shown immediately and only page 1 is refreshed in the
  /// background (a full refresh only when the saved copy is older than 7 days).
  static const int archivePageSize = 500;
  static const int archiveMaxPage = 14;
  static const int archiveParallel = 5;

  Future<List<VideoItem>?> _fetchArchivePage(ChurchApi api, int page) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        return await api.fetchCategoryPage('B139', page: page, size: archivePageSize);
      } catch (_) {
        // Retry once; a single hiccup must not abort the archive.
      }
    }
    return null;
  }

  void _mergeArchive(Iterable<VideoItem> items) {
    final seen = _loaded.map((e) => e.url).toSet();
    _loaded.addAll(items.where((v) => seen.add(v.url)));
  }

  static void _mergeIntoApiCache(ChurchApi api, Iterable<VideoItem> items, {bool front = false}) {
    final cachedUrls = api.sermonArchiveCache.map((e) => e.url).toSet();
    final fresh = items.where((v) => cachedUrls.add(v.url)).toList();
    if (front) {
      api.sermonArchiveCache.insertAll(0, fresh);
    } else {
      api.sermonArchiveCache.addAll(fresh);
    }
  }

  Future<void> _loadArchive() async {
    if (_archiveLoading || _archiveComplete) return;
    final state = AppStateScope.of(context);
    final api = state.api;
    final token = ++_archiveToken;

    // 1) In-memory cache from an earlier visit in this session.
    if (api.sermonArchiveCache.isNotEmpty) {
      _mergeArchive(api.sermonArchiveCache);
      if (api.sermonArchiveCacheComplete) {
        setState(() {
          _archiveComplete = true;
          _hasMore = false;
        });
        return;
      }
    } else {
      // 2) Disk cache: show the saved archive right away.
      final snapshot = await SermonArchiveDiskCache.load();
      if (!mounted || token != _archiveToken) return;
      if (snapshot != null && snapshot.items.isNotEmpty) {
        _mergeIntoApiCache(api, snapshot.items);
        _mergeArchive(snapshot.items);
        if (snapshot.complete && !snapshot.isStale) {
          api.sermonArchiveCacheComplete = true;
          setState(() {
            _archiveComplete = true;
            _hasMore = false;
          });
          unawaited(_refreshNewestPage(api, token));
          return;
        }
        setState(() {});
      }
    }

    // 3) Full progressive load (first run, incomplete or stale cache).
    await _runFullArchiveLoad(api, token);
  }

  Future<void> _runFullArchiveLoad(ChurchApi api, int token) async {
    setState(() => _archiveLoading = true);
    final results = <int, List<VideoItem>?>{};
    var nextPage = 1;

    // The archive ends at the first pair of consecutive empty pages, once
    // every earlier page has answered (responses can arrive out of order).
    int? endPage() {
      for (var p = 1; p < archiveMaxPage; p++) {
        if (!results.containsKey(p)) return null;
        final a = results[p];
        if (a == null || a.isNotEmpty) continue;
        if (!results.containsKey(p + 1)) return null;
        final b = results[p + 1];
        if (b != null && b.isEmpty) return p;
      }
      return null;
    }

    var inFlight = 0;
    var waiters = <Completer<void>>[];
    void wakeWaiters() {
      final pending = waiters;
      waiters = <Completer<void>>[];
      for (final w in pending) {
        if (!w.isCompleted) w.complete();
      }
    }

    int contiguousDone() {
      var h = 0;
      while (results.containsKey(h + 1)) {
        h++;
      }
      return h;
    }

    Future<void> worker() async {
      while (true) {
        if (!mounted || token != _archiveToken) return;
        final end = endPage();
        if (end != null || nextPage > archiveMaxPage) return;
        // Stay at most 2 pages ahead of the last contiguously finished page so
        // requests are not sent past the end of the archive.
        if (nextPage > contiguousDone() + 2) {
          if (inFlight == 0) return;
          final waiter = Completer<void>();
          waiters.add(waiter);
          await waiter.future;
          continue;
        }
        final page = nextPage++;
        inFlight++;
        final batch = api.sermonArchiveCachedPages.contains(page)
            ? const <VideoItem>[] // already merged earlier; treat as seen
            : await _fetchArchivePage(api, page);
        if (!mounted || token != _archiveToken) return;
        if (api.sermonArchiveCachedPages.contains(page) && batch != null && batch.isEmpty) {
          results[page] = const <VideoItem>[VideoItem(title: '', date: '', url: 'cached')];
          inFlight--;
          wakeWaiters();
          continue;
        }
        results[page] = batch;
        inFlight--;
        wakeWaiters();
        if (batch != null && batch.isNotEmpty) {
          api.sermonArchiveCachedPages.add(page);
          _mergeIntoApiCache(api, batch);
          _mergeArchive(batch);
          setState(() {});
        }
      }
    }

    await Future.wait([for (var i = 0; i < archiveParallel; i++) worker()]);
    if (!mounted || token != _archiveToken) return;

    final failed = results.values.any((b) => b == null);
    final complete = !failed && (endPage() != null || nextPage > archiveMaxPage);
    if (complete) {
      _archiveComplete = true;
      api.sermonArchiveCacheComplete = true;
      unawaited(SermonArchiveDiskCache.save(api.sermonArchiveCache, complete: true));
    }
    setState(() {
      _archiveLoading = false;
      if (_archiveComplete) _hasMore = false;
    });
  }

  /// Background check for brand-new sermons: fetch page 1 only and merge.
  Future<void> _refreshNewestPage(ChurchApi api, int token) async {
    final batch = await _fetchArchivePage(api, 1);
    if (batch == null || batch.isEmpty || !mounted || token != _archiveToken) return;
    final known = api.sermonArchiveCache.map((e) => e.url).toSet();
    final fresh = batch.where((v) => !known.contains(v.url)).toList();
    if (fresh.isEmpty) return;
    _mergeIntoApiCache(api, fresh, front: true);
    _mergeArchive(fresh);
    setState(() {});
    unawaited(SermonArchiveDiskCache.save(api.sermonArchiveCache, complete: true));
  }

  void _onServiceSelected(String service) {
    setState(() => _selectedService = service);
    _loadArchive();
  }

  // 5.26.202: videos before 2001 (2000 · 1999 · 1986, 39 items) exist only in
  // the S000 전체 영상 archive, not in B139 설교 다시보기.
  bool _legacyArchiveLoaded = false;
  bool _legacyArchiveLoading = false;

  Future<void> _loadLegacyArchive() async {
    if (_legacyArchiveLoaded || _legacyArchiveLoading) return;
    _legacyArchiveLoading = true;
    final api = AppStateScope.of(context).api;
    final found = <VideoItem>[];
    try {
      for (var page = 1; page <= 6; page++) {
        final batch = await api.fetchCategoryPage('S000', page: page, size: 5000);
        found.addAll(batch.where((v) {
          final y = int.tryParse(SermonFilters.yearOf(v) ?? '');
          return y != null && y < 2001;
        }));
        if (batch.length < 1000) break;
      }
      if (!mounted) return;
      setState(() {
        _mergeArchive(found);
        _legacyArchiveLoaded = true;
      });
    } catch (_) {
      // Leave the year list as is; the user can retry by reselecting.
    } finally {
      _legacyArchiveLoading = false;
    }
  }

  void _onYearSelected(String year) {
    setState(() => _selectedYear = year);
    final y = int.tryParse(year);
    if (y != null && y < 2001) unawaited(_loadLegacyArchive());
    if (year != '전체') _loadArchive();
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loaded.clear();
      _nextPage = 1;
      _hasMore = true;
      _error = null;
    });
    await _loadNextPage();
    if (!mounted) return;
    // 5.26.199: load the whole archive right away (disk cache first) so topic,
    // year and language categories are complete without extra taps.
    unawaited(_loadArchive());
  }

  Future<void> _loadNextPage() async {
    if (_loading || !_hasMore) return;
    final state = AppStateScope.of(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final batch = await state.api.fetchCategoryPage(
        'B139',
        page: _nextPage,
        size: 50,
      );
      if (!mounted) return;
      final seen = _loaded.map((e) => e.url).toSet();
      final fresh = batch.where((v) => !seen.contains(v.url)).toList();
      setState(() {
        _loaded.addAll(fresh);
        _nextPage++;
        _hasMore = batch.length >= 25 && fresh.isNotEmpty;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '설교 목록을 불러오지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요.';
      });
    }
  }

  List<String> get _years {
    // 5.26.193: offer every archive year (down to 2001) up front, plus any
    // year seen in loaded items, newest first.
    final now = DateTime.now().year;
    var oldest = int.parse(SermonFilters.earliestArchiveYear);
    var newest = now;
    for (final v in _loaded) {
      final y = int.tryParse(SermonFilters.yearOf(v) ?? '');
      if (y == null) continue;
      if (y < oldest) oldest = y;
      if (y > newest) newest = y;
    }
    return [
      '전체',
      for (var y = newest; y >= oldest; y--) '$y',
    ];
  }

  Future<void> _searchServer() async {
    final query = _queryCtrl.text.trim();
    if (query.isEmpty) return;
    final state = AppStateScope.of(context);
    setState(() {
      _filterQuery = query;
      _loading = true;
      _error = null;
    });
    try {
      final found = await state.api.searchVideos(query, categoryKey: 'SERMON');
      if (!mounted) return;
      final seen = _loaded.map((e) => e.url).toSet();
      final fresh = found.where((v) => seen.add(v.url)).toList();
      setState(() {
        _loaded.insertAll(0, fresh);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '서버 검색에 실패했어요. 잠시 후 다시 시도해 주세요.';
      });
    }
  }


  Future<void> _refreshCacheStats() async {
    final stats = await SermonArchiveDiskCache.stats();
    if (!mounted) return;
    setState(() => _cacheStats = stats);
  }

  Future<void> _recacheArchive() async {
    final api = AppStateScope.of(context).api;
    _archiveToken++;
    api.sermonArchiveCache.clear();
    api.sermonArchiveCachedPages.clear();
    api.sermonArchiveCacheComplete = false;
    _archiveComplete = false;
    _archiveLoading = false;
    await _loadArchive();
  }

  Future<void> _clearArchiveCache() async {
    await SermonArchiveDiskCache.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('저장한 설교 목록 캐시를 지웠어요.')));
  }

  Widget _buildCacheStatus(LogosColors c) {
    final stats = _cacheStats;
    final cached = stats != null && stats.complete && stats.count > 0;
    final count = CatalogCacheStats.formatCount(_loaded.length);
    final Widget content;
    if (_archiveLoading) {
      content = Row(
        key: const ValueKey('sermon-cache-progress'),
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '설교 목록 자동 캐싱 중… $count편 / 약 1~2 MB',
              style: TextStyle(fontSize: 12.5, color: c.secondary),
            ),
          ),
        ],
      );
    } else if (cached) {
      content = Row(
        key: const ValueKey('sermon-cache-done'),
        children: [
          Icon(Icons.offline_pin_rounded, size: 16, color: c.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '전체 목록 캐시됨 · ${CatalogCacheStats.formatCount(stats.count)}편 (${stats.megabytes} MB)',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.secondary),
            ),
          ),
          IconButton(
            key: const ValueKey('sermon-cache-refresh'),
            tooltip: '전체 목록 새로 받기',
            visualDensity: VisualDensity.compact,
            onPressed: _recacheArchive,
            icon: Icon(Icons.refresh_rounded, size: 18, color: c.tertiary),
          ),
          IconButton(
            key: const ValueKey('sermon-cache-clear'),
            tooltip: '캐시 지우기',
            visualDensity: VisualDensity.compact,
            onPressed: _clearArchiveCache,
            icon: Icon(Icons.delete_outline_rounded, size: 18, color: c.tertiary),
          ),
        ],
      );
    } else {
      content = Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('sermon-cache-start'),
          onPressed: _recacheArchive,
          icon: const Icon(Icons.download_for_offline_outlined, size: 18),
          label: const Text('전체 설교 목록 한 번에 저장하기 (약 1~2 MB)'),
        ),
      );
    }
    return Padding(padding: const EdgeInsets.only(top: 8), child: content);
  }

  /// Suggested new-playlist name from the active filters, e.g. `성령`, `2016 설교`.
  String get _playlistSuggestion {
    final parts = <String>[];
    if (_selectedTopic.isNotEmpty) parts.add(_selectedTopic);
    for (final f in _serviceFilters) {
      if (f.$1.isNotEmpty && f.$1 == _selectedService) parts.add(f.$2);
    }
    if (_selectedYear != '전체') parts.add('$_selectedYear 설교');
    if (_filterQuery.isNotEmpty) parts.add(_filterQuery);
    return parts.isEmpty ? '설교 다시보기' : parts.join(' ');
  }

  List<VideoItem> get _filtered {
    return _loaded.where((v) {
      final legacyYear = int.tryParse(SermonFilters.yearOf(v) ?? '') ?? 9999;
      if (SermonTopics.isPraise(v) && legacyYear >= 2001) return false;
      if (_selectedTopic.isNotEmpty && !_seriesOnly) {
        if (!SermonTopics.matches(_selectedTopic, v.title)) return false;
      }
      // 5.26.199: Chinese / sign-language sermons live only in their own
      // categories; every other view shows the general sermons only.
      if (_selectedService == _chineseService) {
        if (!SermonFilters.isChineseSermon(v)) return false;
      } else if (_selectedService == _signService) {
        if (!SermonFilters.isSignLanguageSermon(v)) return false;
      } else {
        if (SermonFilters.isSpecialAudienceSermon(v)) return false;
        if (_selectedService.isNotEmpty &&
            !SermonFilters.matchesService(_selectedService, v)) {
          return false;
        }
      }
      if (_selectedYear != '전체' && !v.date.startsWith(_selectedYear)) {
        return false;
      }
      if (_filterQuery.isNotEmpty &&
          !VideoSearchUtils.matches(v.title, _filterQuery)) {
        return false;
      }
      return true;
    }).toList(growable: false)
      ..sort(SermonFilters.compareNewestFirst);
  }

  /// 5.26.201: automatic infinite scroll — within ~300px of the bottom, reveal
  /// the next batch of already loaded sermons (and fetch the next page when
  /// the archive is not fully loaded yet).
  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels < pos.maxScrollExtent - 300) return;
    _loadMoreIfNeeded();
  }

  void _loadMoreIfNeeded() {
    final entries = _entries(_filtered);
    if (entries.length > _visibleLimit) {
      setState(() => _visibleLimit += _renderStep);
      return;
    }
    if (!_archiveComplete && !_archiveLoading) {
      unawaited(_loadArchive());
    } else if (_hasMore && !_loading && !_archiveLoading) {
      unawaited(_loadNextPage());
    }
  }

  /// 5.26.202: in `시리즈` view, keep loading while the list is too short to scroll.
  void _fillSeriesIfShort() {
    if (!_seriesOnly || !mounted || !_scrollCtrl.hasClients) return;
    if (_scrollCtrl.position.maxScrollExtent > 0) return;
    if (_entries(_filtered).length > _visibleLimit) {
      _loadMoreIfNeeded();
    } else if (!_archiveComplete && !_archiveLoading) {
      unawaited(_loadArchive());
    }
  }

  List<SermonListEntry> _entries(List<VideoItem> items) {
    if (!_seriesOnly) {
      return [for (final v in items) SermonListEntry.single(v)];
    }
    final series =
        groupSermonSeries(items).where((e) => e.isSeries).toList(growable: false);
    // 5.26.204: apply the selected series sort.
    return sortSermonSeries(series, _seriesSort);
  }

  int _entryVideoCount(SermonListEntry e) => e.group?.count ?? 1;

  Widget _filterRowLabel(LogosColors c, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4, left: 2),
      child: Text(
        label,
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c.secondary),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final state = AppStateScope.of(context);
    final items = _filtered;
    if (_seriesOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fillSeriesIfShort());
    }
    final entries = _entries(items);
    final visibleEntries = entries.take(_visibleLimit).toList(growable: false);
    final shownVideos = visibleEntries.fold<int>(0, (n, e) => n + _entryVideoCount(e));
    final remainingVideos = items.length - shownVideos;
    final moreToLoad = !_archiveComplete || _hasMore;
    final busy = _loading || _archiveLoading;
    // If the list is shorter than the screen there is nothing to scroll, so
    // reveal the next batch automatically.
    if (entries.length > _visibleLimit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollCtrl.hasClients) return;
        if (_scrollCtrl.position.maxScrollExtent <= 0 && entries.length > _visibleLimit) {
          setState(() => _visibleLimit += _renderStep);
        }
      });
    }

    return Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '설교 다시보기',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: ListView(
              key: const ValueKey('sermon-browser-list'),
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 880),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ModernSearchBar(
                          controller: _queryCtrl,
                          hintText: '설교 제목·주제로 찾기',
                          enabled: !_loading,
                          onSubmit: _searchServer,
                          onChanged: (val) =>
                              setState(() => _filterQuery = val.trim()),
                          onClear: () => setState(() => _filterQuery = ''),
                        ),
                        const SizedBox(height: 12),
                        _filterRowLabel(c, '분류'),
                        SizedBox(
                          height: 48,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: _serviceFilters
                                .map(
                                  (item) => Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: SanctuaryFilterChip(
                                      label: item.$2,
                                      selected: _selectedService == item.$1,
                                      onTap: () => _onServiceSelected(item.$1),
                                    ),
                                  ),
                                )
                                .toList(growable: false),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _filterRowLabel(c, '주제'),
                        SizedBox(
                          height: 48,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: SanctuaryFilterChip(
                                  label: '전체 주제',
                                  selected: _selectedTopic.isEmpty,
                                  onTap: () =>
                                      setState(() => _selectedTopic = ''),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: SanctuaryFilterChip(
                                  key: const ValueKey('sermon-series-chip'),
                                  label: _seriesTopic,
                                  selected: _seriesOnly,
                                  onTap: () => setState(() {
                                    _selectedTopic = _seriesOnly ? '' : _seriesTopic;
                                    _visibleLimit = _renderStep;
                                  }),
                                ),
                              ),
                              ...SermonTopics.labels.map(
                                (topic) => Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: SanctuaryFilterChip(
                                    label: topic,
                                    selected: _selectedTopic == topic,
                                    onTap: () => setState(
                                      () => _selectedTopic =
                                          _selectedTopic == topic ? '' : topic,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_years.length > 1) ...[
                          const SizedBox(height: 10),
                          _filterRowLabel(c, '연도'),
                          SizedBox(
                            height: 48,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: _years
                                  .map(
                                    (year) => Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: SanctuaryFilterChip(
                                        label: year,
                                        selected: _selectedYear == year,
                                        onTap: () => _onYearSelected(year),
                                      ),
                                    ),
                                  )
                                  .toList(growable: false),
                            ),
                          ),
                        ],
                        _buildCacheStatus(c),
                        if (items.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              key: const ValueKey('sermon-add-all-to-playlist'),
                              onPressed: () => showAddVideosToPlaylistSheet(
                                context,
                                items,
                                suggestedName: _playlistSuggestion,
                              ),
                              icon: const Icon(Icons.playlist_add_rounded, size: 18),
                              label: Text('재생목록에 모두 담기 (${items.length}개)'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 40),
                                visualDensity: VisualDensity.compact,
                                tapTargetSize: MaterialTapTargetSize.padded,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            // 5.26.204: series sort chips, only in `시리즈` view.
                            if (_seriesOnly)
                              Expanded(
                                child: Wrap(
                                  key: const ValueKey('sermon-series-sort'),
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final sort in SermonSeriesSort.values)
                                      SanctuaryFilterChip(
                                        key: ValueKey('sermon-series-sort-${sort.name}'),
                                        label: sort.label,
                                        selected: _seriesSort == sort,
                                        onTap: () => setState(() {
                                          _seriesSort = sort;
                                          _visibleLimit = _renderStep;
                                        }),
                                      ),
                                  ],
                                ),
                              )
                            else
                              const Spacer(),
                            if (_seriesOnly)
                              Text(
                                '시리즈 ${_entries(items).length}개',
                                key: const ValueKey('sermon-series-count'),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: c.secondary,
                                ),
                              )
                            else if (items.isNotEmpty)
                              Text(
                                '총 ${items.length}편',
                                key: const ValueKey('sermon-total-count'),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: c.secondary,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (_error != null && _loaded.isEmpty)
                          SanctuaryCard(
                            child: Column(
                              children: [
                                Text(
                                  _error!,
                                  style: TextStyle(color: c.secondary),
                                ),
                                const SizedBox(height: 12),
                                FilledButton(
                                  onPressed: _loadInitial,
                                  child: const Text('다시 불러오기'),
                                ),
                              ],
                            ),
                          )
                        else if (items.isEmpty && !_loading && _archiveLoading)
                          // 5.26.198: archive still loading — show progress, not "no videos".
                          SanctuaryCard(
                            key: const ValueKey('sermon-archive-loading'),
                            child: Column(
                              children: [
                                const CircularProgressIndicator(),
                                const SizedBox(height: 12),
                                Text(
                                  '이전 설교 영상을 불러오는 중…',
                                  style: TextStyle(color: c.secondary),
                                ),
                              ],
                            ),
                          )
                        else if (items.isEmpty && !_loading)
                          SanctuaryCard(
                            child: Column(
                              children: [
                                Text(
                                  '선택한 조건에 맞는 설교 영상이 아직 없어요.',
                                  style: TextStyle(color: c.secondary),
                                ),
                                if (_hasMore) ...[
                                  const SizedBox(height: 12),
                                  OutlinedButton(
                                    onPressed: _loadNextPage,
                                    child: const Text('이전 설교 더 불러오기'),
                                  ),
                                ],
                              ],
                            ),
                          )
                        else
                          ...visibleEntries.map(
                            (e) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: e.isSeries
                                  ? SermonSeriesCard(
                                      group: e.group!,
                                      onOpen: () => Navigator.of(context).push<void>(
                                        MaterialPageRoute<void>(
                                          builder: (_) => SermonSeriesScreen(group: e.group!),
                                        ),
                                      ),
                                    )
                                  : VideoPosterCard(
                                      video: e.video!,
                                      slimActions: true,
                                      onAddToPlaylist: () =>
                                          showAddToPlaylistSheet(context, e.video!),
                                      resume: state.resumeFor(e.video!),
                                      onPlay: () => openPlaybackScreen(
                                        context,
                                        e.video!,
                                        playlist: items,
                                      ),
                                      onListen: () => openPlaybackScreen(
                                        context,
                                        e.video!,
                                        audioOnly: true,
                                        playlist: items,
                                      ),
                                    ),
                            ),
                          ),
                        if (items.isNotEmpty &&
                            entries.isNotEmpty &&
                            !(_error != null && _loaded.isEmpty))
                          _buildListFooter(
                            c,
                            total: items.length,
                            remaining: remainingVideos < 0 ? 0 : remainingVideos,
                            moreToLoad: moreToLoad,
                            busy: busy,
                            hasHiddenEntries: entries.length > _visibleLimit,
                          ),
                        if (_loading && items.isEmpty && _error == null)
                          // 5.26.186: skeleton cards during the initial load.
                          const SanctuaryVideoListSkeleton(count: 4),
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


  /// 5.26.201: thin footer instead of the old `더 보기` button.
  Widget _buildListFooter(
    LogosColors c, {
    required int total,
    required int remaining,
    required bool moreToLoad,
    required bool busy,
    required bool hasHiddenEntries,
  }) {
    final pending = hasHiddenEntries || remaining > 0 || moreToLoad;
    final Widget child;
    if (pending) {
      final label = remaining > 0 ? '$remaining편 더 있음' : '더 있음';
      child = Row(
        key: const ValueKey('sermon-more-indicator'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy) ...[
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
          ],
          Text(
            busy ? '$label · 불러오는 중…' : label,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.secondary),
          ),
        ],
      );
    } else if (busy) {
      child = const Center(
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    } else {
      child = Text(
        '총 $total편 모두 확인했어요',
        key: const ValueKey('sermon-all-loaded'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.tertiary),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: child,
    );
  }
}
