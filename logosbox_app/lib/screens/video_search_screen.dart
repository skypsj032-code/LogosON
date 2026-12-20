import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';

class VideoSearchScreen extends StatefulWidget {
  const VideoSearchScreen({super.key});

  @override
  State<VideoSearchScreen> createState() => _VideoSearchScreenState();
}

class _VideoSearchScreenState extends State<VideoSearchScreen> {
  final TextEditingController _ctrl = TextEditingController();
  String _categoryKey = '';
  List<VideoItem> _results = const [];
  List<String> _trends = const [];
  bool _searching = false;
  bool _hasSearched = false;
  String? _error;

  static const _categories = [
    ('', '전체'),
    ('B139', '예배'),
    ('B140', '찬양'),
    ('B141', '뉴스'),
    ('B142', '문화·행사'),
    ('B143', '기획·특집'),
    ('B144', '어린이'),
  ];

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

  Future<void> _submit([String? overrideQuery]) async {
    final query = (overrideQuery ?? _ctrl.text).trim();
    if (overrideQuery != null) {
      _ctrl.text = overrideQuery;
      _ctrl.selection = TextSelection.collapsed(offset: overrideQuery.length);
    }
    if (query.isEmpty) return;

    final state = AppStateScope.of(context);
    await state.rememberSearch(query);
    setState(() {
      _searching = true;
      _hasSearched = true;
      _error = null;
    });
    try {
      final items = await state.api.searchVideos(
        query,
        categoryKey: _categoryKey,
      );
      if (!mounted) return;
      setState(() {
        _results = items;
        _searching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = '검색 결과를 불러오지 못했어요. 잠시 후 다시 시도해 주세요.';
      });
    }
  }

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
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _ctrl,
                                textInputAction: TextInputAction.search,
                                onSubmitted: (_) => _submit(),
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  hintText: '설교 제목 · 찬양 · 키워드 입력',
                                  prefixIcon: Icon(
                                    Icons.search_rounded,
                                    color: c.tertiary,
                                  ),
                                  suffixIcon: _ctrl.text.isEmpty
                                      ? null
                                      : IconButton(
                                          onPressed: () {
                                            _ctrl.clear();
                                            setState(() {
                                              _hasSearched = false;
                                              _results = const [];
                                              _error = null;
                                            });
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
                            FilledButton(
                              onPressed: () => _submit(),
                              style: FilledButton.styleFrom(
                                backgroundColor: c.softRed,
                                foregroundColor: c.accent,
                                side: BorderSide(color: c.softAccentBorder),
                              ),
                              child: const Text('검색'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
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
                        const SizedBox(height: 14),
                        if (!_hasSearched) ...[
                          if (state.recentSearches.isNotEmpty) ...[
                            SanctuarySectionHeader(
                              title: '최근 검색어',
                              compact: true,
                              actionLabel: '모두 지우기',
                              onAction: state.clearSearches,
                            ),
                            SanctuaryCard(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                children: state.recentSearches
                                    .map(
                                      (term) => ListTile(
                                        dense: true,
                                        leading: Icon(
                                          Icons.history_rounded,
                                          size: 19,
                                          color: c.tertiary,
                                        ),
                                        title: Text(
                                          term,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: c.ink,
                                          ),
                                        ),
                                        trailing: IconButton(
                                          onPressed: () =>
                                              state.removeSearch(term),
                                          icon: Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                            color: c.tertiary,
                                          ),
                                        ),
                                        onTap: () => _submit(term),
                                      ),
                                    )
                                    .toList(growable: false),
                              ),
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
                                        onTap: () => _submit(term),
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
                        else if (_results.isEmpty)
                          SanctuaryCard(
                            child: Text(
                              '‘${_ctrl.text.trim()}’ 검색 결과가 없습니다.',
                              style: TextStyle(color: c.secondary),
                            ),
                          )
                        else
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
    );
  }
}
