import '../widgets/mini_player_dock.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/sermon_classifier.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';
import 'playlists_screen.dart';

class CategoryBrowserScreen extends StatefulWidget {
  const CategoryBrowserScreen({
    super.key,
    required this.title,
    required this.categoryKey,
    this.isReplay = false,
  });

  final String title;
  final String categoryKey;
  final bool isReplay;

  @override
  State<CategoryBrowserScreen> createState() => _CategoryBrowserScreenState();
}

class _CategoryBrowserScreenState extends State<CategoryBrowserScreen> {
  final List<VideoItem> _items = [];
  final Set<String> _sermonRawUrls = {};
  int _page = 1;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    final state = AppStateScope.of(context);
    setState(() {
      if (reset) {
        _items.clear();
        _sermonRawUrls.clear();
        _page = 1;
        _hasMore = true;
      }
      _loading = true;
      _error = null;
    });
    try {
      final isSermons = !widget.isReplay && widget.categoryKey == 'B139';
      final isPraise = !widget.isReplay && widget.categoryKey == 'B140';
      final batch = widget.isReplay
          ? await state.api.fetchReplay(page: _page)
          : isSermons
          ? await state.api.fetchCategoryPage(
              widget.categoryKey,
              page: _page,
              size: 100,
            )
          : isPraise
          ? await state.api.fetchPraisePage(page: _page)
          : await state.api.fetchCategoryPage(widget.categoryKey, page: _page);
      if (!mounted) return;
      final seen = _items.map((e) => e.url).toSet();
      final seenSeqs = <String>{
        for (final e in _items)
          if (e.seq.isNotEmpty) e.seq,
      };
      final visible = isSermons ? SermonClassifier.sermons(batch) : batch;
      final fresh = visible
          .where((e) => !seen.contains(e.url) &&
                !(isPraise && e.seq.isNotEmpty && seenSeqs.contains(e.seq)),
          ).toList();
      setState(() {
        _items.addAll(fresh);
        _page++;
        final hasNewRaw = isSermons
            ? batch.any((e) => !_sermonRawUrls.contains(e.url))
            : fresh.isNotEmpty;
        if (isSermons) _sermonRawUrls.addAll(batch.map((e) => e.url));
        _hasMore = !widget.isReplay && batch.isNotEmpty && hasNewRaw;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '${widget.title} 영상을 불러오지 못했어요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final state = AppStateScope.of(context);

    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: widget.title,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _load(reset: true),
              color: c.accent,
              child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 880),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_error != null && _items.isEmpty)
                          SanctuaryCard(
                            child: Column(
                              children: [
                                Text(
                                  _error!,
                                  style: TextStyle(color: c.secondary),
                                ),
                                const SizedBox(height: 12),
                                FilledButton(
                                  onPressed: () => _load(reset: true),
                                  child: const Text('다시 시도'),
                                ),
                              ],
                            ),
                          )
                        else if (_items.isEmpty && !_loading)
                          SanctuaryCard(
                            child: Text(
                              '표시할 영상이 아직 없어요.',
                              style: TextStyle(color: c.secondary),
                            ),
                          )
                        else
                          ..._items.map(
                            (v) => Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: VideoPosterCard(
                                video: v,
                                resume: state.resumeFor(v),
                                onPlay: () => openPlaybackScreen(context, v, playlist: _items),
                                onListen: () => openPlaybackScreen(
                                  context,
                                  v,
                                  audioOnly: true,
                                  playlist: _items,
                                ),
                                onAddToPlaylist: () => showAddToPlaylistSheet(context, v),
                              ),
                            ),
                          ),
                        if (_loading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 18),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_hasMore && _items.isNotEmpty)
                          OutlinedButton(
                            onPressed: _load,
                            child: const Text('영상 더 불러오기'),
                          ),
                      ],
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
    );
  }
}
