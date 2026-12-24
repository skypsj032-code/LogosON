import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../data/sermon_filters.dart';
import '../data/sermon_topics.dart';
import '../data/video_search_utils.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';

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
  final List<VideoItem> _loaded = [];
  int _nextPage = 1;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;
  String _selectedTopic = '';
  String _selectedService = '';
  String _selectedYear = '전체';
  String _filterQuery = '';
  bool _hideChinese = false;
  bool _archiveLoading = false;
  bool _archiveComplete = false;
  int _archiveToken = 0;

  static const _hideChineseKey = 'logoson.sermon_hide_chinese_v1';

  static const _serviceFilters = [
    ('', '전체 예배'),
    ('주일1부', '주일 1부'),
    ('주일2부', '주일 2부'),
    ('주일3부', '주일 3부'),
    ('주일4부', '주일 4부'),
    ('삼일', '삼일예배'),
    ('금요철야', '금요철야'),
    ('성회', '성회·세미나'),
    ('새벽', '새벽·특별'),
  ];

  @override
  void initState() {
    super.initState();
    _selectedTopic = widget.initialTopic;
    _restoreChinesePref();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInitial());
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _restoreChinesePref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final hide = prefs.getBool(_hideChineseKey) ?? false;
      if (!mounted || hide == _hideChinese) return;
      setState(() => _hideChinese = hide);
    } catch (_) {}
  }

  Future<void> _toggleChinese() async {
    setState(() => _hideChinese = !_hideChinese);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_hideChineseKey, _hideChinese);
    } catch (_) {}
  }

  /// 5.26.193: loads the rest of the B139 archive (server honors large
  /// list_qty: 1000 items per request, whole archive ~5300 items back to 2001).
  Future<void> _loadArchive() async {
    if (_archiveLoading || _archiveComplete) return;
    final state = AppStateScope.of(context);
    final token = ++_archiveToken;
    setState(() => _archiveLoading = true);
    try {
      for (var page = 1; page <= 8; page++) {
        final batch = await state.api.fetchCategoryPage('B139', page: page, size: 1000);
        if (!mounted || token != _archiveToken) return;
        final seen = _loaded.map((e) => e.url).toSet();
        final fresh = batch.where((v) => seen.add(v.url)).toList();
        setState(() => _loaded.addAll(fresh));
        if (batch.length < 1000) {
          _archiveComplete = true;
          break;
        }
      }
    } catch (_) {
      // Keep whatever was loaded; the manual load-more button stays available.
    }
    if (!mounted || token != _archiveToken) return;
    setState(() {
      _archiveLoading = false;
      if (_archiveComplete) _hasMore = false;
    });
  }

  void _onServiceSelected(String service) {
    setState(() => _selectedService = service);
    if (service.isNotEmpty) _loadArchive();
  }

  void _onYearSelected(String year) {
    setState(() => _selectedYear = year);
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
        _error = '예배 목록을 불러오지 못했어요. 연결을 확인한 뒤 다시 시도해 주세요.';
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

  List<VideoItem> get _filtered {
    return _loaded.where((v) {
      if (SermonTopics.isPraise(v)) return false;
      if (_selectedTopic.isNotEmpty) {
        if (!SermonTopics.matches(_selectedTopic, v.title)) return false;
      }
      if (_hideChinese && SermonFilters.isChineseSermon(v)) return false;
      if (_selectedService.isNotEmpty &&
          !SermonFilters.matchesService(_selectedService, v)) {
        return false;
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

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final state = AppStateScope.of(context);
    final items = _filtered;

    return Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '예배 다시보기',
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
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _queryCtrl,
                                textInputAction: TextInputAction.search,
                                onSubmitted: (_) => _searchServer(),
                                onChanged: (val) =>
                                    setState(() => _filterQuery = val.trim()),
                                decoration: InputDecoration(
                                  hintText: '설교 제목으로 검색·거르기',
                                  prefixIcon: Icon(
                                    Icons.search_rounded,
                                    color: c.tertiary,
                                  ),
                                  suffixIcon: _filterQuery.isEmpty
                                      ? null
                                      : IconButton(
                                          tooltip: '검색어 지우기',
                                          onPressed: () {
                                            _queryCtrl.clear();
                                            setState(() => _filterQuery = '');
                                          },
                                          icon: Icon(
                                            Icons.close_rounded,
                                            color: c.tertiary,
                                          ),
                                        ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: _loading ? null : _searchServer,
                              child: const Text('검색'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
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
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 48,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: SanctuaryFilterChip(
                                  key: const ValueKey('sermon-hide-chinese'),
                                  label: '중국어 설교 숨기기',
                                  selected: _hideChinese,
                                  onTap: _toggleChinese,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: SanctuaryFilterChip(
                                  label: '전체 주제',
                                  selected: _selectedTopic.isEmpty,
                                  onTap: () =>
                                      setState(() => _selectedTopic = ''),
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
                        if (_selectedTopic.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => launchUrl(
                                Uri.parse(SermonTopics.publisherUrl(_selectedTopic)),
                                mode: LaunchMode.externalApplication,
                              ),
                              icon: const Icon(Icons.menu_book_rounded, size: 18),
                              label: Text('연세말씀사에서 ‘$_selectedTopic’ 보기'),
                            ),
                          ),
                        ],
                        if (_years.length > 1) ...[
                          const SizedBox(height: 8),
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
                        else if (items.isEmpty && !_loading)
                          SanctuaryCard(
                            child: Column(
                              children: [
                                Text(
                                  '선택한 조건에 맞는 예배 영상이 아직 없어요.',
                                  style: TextStyle(color: c.secondary),
                                ),
                                if (_hasMore) ...[
                                  const SizedBox(height: 12),
                                  OutlinedButton(
                                    onPressed: _loadNextPage,
                                    child: const Text('이전 예배 더 불러오기'),
                                  ),
                                ],
                              ],
                            ),
                          )
                        else
                          ...items.map(
                            (v) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: VideoPosterCard(
                                video: v,
                                resume: state.resumeFor(v),
                                onPlay: () => openPlaybackScreen(context, v, playlist: items),
                                onListen: () => openPlaybackScreen(
                                  context,
                                  v,
                                  audioOnly: true,
                                  playlist: items,
                                ),
                              ),
                            ),
                          ),
                        if (_loading && items.isEmpty && _error == null)
                          // 5.26.186: skeleton cards during the initial load.
                          const SanctuaryVideoListSkeleton(count: 4)
                        else if (_loading || _archiveLoading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 18),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_hasMore && !(items.isEmpty && !_loading))
                          OutlinedButton(
                            onPressed: _loadNextPage,
                            child: const Text('예배 영상 더 불러오기'),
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
