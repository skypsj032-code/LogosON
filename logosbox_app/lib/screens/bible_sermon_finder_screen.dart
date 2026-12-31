import '../widgets/mini_player_dock.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/sermon_classifier.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';

/// 5.26.210: one of the 66 Bible books with its Korean abbreviation.
@immutable
class BibleBook {
  const BibleBook(this.name, this.abbr, this.oldTestament);
  final String name;
  final String abbr;
  final bool oldTestament;
}

const List<BibleBook> kBibleBooks = [
  BibleBook('창세기', '창', true),
  BibleBook('출애굽기', '출', true),
  BibleBook('레위기', '레', true),
  BibleBook('민수기', '민', true),
  BibleBook('신명기', '신', true),
  BibleBook('여호수아', '수', true),
  BibleBook('사사기', '삿', true),
  BibleBook('룻기', '룻', true),
  BibleBook('사무엘상', '삼상', true),
  BibleBook('사무엘하', '삼하', true),
  BibleBook('열왕기상', '왕상', true),
  BibleBook('열왕기하', '왕하', true),
  BibleBook('역대상', '대상', true),
  BibleBook('역대하', '대하', true),
  BibleBook('에스라', '스', true),
  BibleBook('느헤미야', '느', true),
  BibleBook('에스더', '에', true),
  BibleBook('욥기', '욥', true),
  BibleBook('시편', '시', true),
  BibleBook('잠언', '잠', true),
  BibleBook('전도서', '전', true),
  BibleBook('아가', '아', true),
  BibleBook('이사야', '사', true),
  BibleBook('예레미야', '렘', true),
  BibleBook('예레미야애가', '애', true),
  BibleBook('에스겔', '겔', true),
  BibleBook('다니엘', '단', true),
  BibleBook('호세아', '호', true),
  BibleBook('요엘', '욜', true),
  BibleBook('아모스', '암', true),
  BibleBook('오바댜', '옵', true),
  BibleBook('요나', '욘', true),
  BibleBook('미가', '미', true),
  BibleBook('나훔', '나', true),
  BibleBook('하박국', '합', true),
  BibleBook('스바냐', '습', true),
  BibleBook('학개', '학', true),
  BibleBook('스가랴', '슥', true),
  BibleBook('말라기', '말', true),
  BibleBook('마태복음', '마', false),
  BibleBook('마가복음', '막', false),
  BibleBook('누가복음', '눅', false),
  BibleBook('요한복음', '요', false),
  BibleBook('사도행전', '행', false),
  BibleBook('로마서', '롬', false),
  BibleBook('고린도전서', '고전', false),
  BibleBook('고린도후서', '고후', false),
  BibleBook('갈라디아서', '갈', false),
  BibleBook('에베소서', '엡', false),
  BibleBook('빌립보서', '빌', false),
  BibleBook('골로새서', '골', false),
  BibleBook('데살로니가전서', '살전', false),
  BibleBook('데살로니가후서', '살후', false),
  BibleBook('디모데전서', '딤전', false),
  BibleBook('디모데후서', '딤후', false),
  BibleBook('디도서', '딛', false),
  BibleBook('빌레몬서', '몬', false),
  BibleBook('히브리서', '히', false),
  BibleBook('야고보서', '약', false),
  BibleBook('베드로전서', '벧전', false),
  BibleBook('베드로후서', '벧후', false),
  BibleBook('요한일서', '요일', false),
  BibleBook('요한이서', '요이', false),
  BibleBook('요한삼서', '요삼', false),
  BibleBook('유다서', '유', false),
  BibleBook('요한계시록', '계', false),
];

/// Whether [title] mentions [book] by full name, or by abbreviation directly
/// followed by a chapter number (e.g. "롬 8:28", "롬8장"). Single-syllable
/// abbreviations only count when a chapter number follows, to avoid matching
/// ordinary words.
bool titleMentionsBibleBook(String title, BibleBook book, {int? chapter}) {
  final t = title.replaceAll(' ', '');
  final chapterPart = chapter == null ? r'\d{1,3}' : '$chapter(?!' r'\d' ')';
  final name = RegExp.escape(book.name);
  if (t.contains(book.name)) {
    if (chapter == null) return true;
    return RegExp(name + r'\s*' + chapterPart).hasMatch(title) ||
        RegExp(name + chapterPart).hasMatch(t);
  }
  final abbr = RegExp.escape(book.abbr);
  // Abbreviation must start at a non-Hangul boundary and be followed by a chapter.
  final re = RegExp(r'(^|[^가-힣])' + abbr + r'\s*' + chapterPart + r'\s*(장|편|:|절|\s|$)');
  return re.hasMatch(title);
}

/// Chapters found in titles for [book] (e.g. "로마서 8장" → 8).
int? chapterInTitle(String title, BibleBook book) {
  for (var ch = 1; ch <= 150; ch++) {
    if (titleMentionsBibleBook(title, book, chapter: ch)) return ch;
  }
  return null;
}

typedef BibleSermonSearch = Future<List<VideoItem>> Function(String query);

/// 5.26.210: 성경 66권별 설교 찾기.
class BibleSermonFinderScreen extends StatefulWidget {
  const BibleSermonFinderScreen({super.key, this.search});

  /// Test hook; defaults to the church sermon search.
  final BibleSermonSearch? search;

  @override
  State<BibleSermonFinderScreen> createState() => _BibleSermonFinderScreenState();
}

class _BibleSermonFinderScreenState extends State<BibleSermonFinderScreen> {
  bool _oldTestament = true;
  String _filter = '';
  BibleBook? _selected;
  int? _chapter;
  bool _loading = false;
  String? _error;
  List<VideoItem> _results = const [];
  int _ticket = 0;
  final Map<String, List<VideoItem>> _cache = {};

  List<BibleBook> get _visibleBooks {
    final q = _filter.replaceAll(' ', '');
    return kBibleBooks.where((b) {
      if (q.isEmpty) return b.oldTestament == _oldTestament;
      return b.name.contains(q) || b.abbr == q;
    }).toList(growable: false);
  }

  Future<List<VideoItem>> _search(String query) {
    final hook = widget.search;
    if (hook != null) return hook(query);
    return AppStateScope.of(context).api.searchVideos(query, categoryKey: 'SERMON');
  }

  Future<void> _selectBook(BibleBook book) async {
    final ticket = ++_ticket;
    setState(() {
      _selected = book;
      _chapter = null;
      _error = null;
    });
    final cached = _cache[book.name];
    if (cached != null) {
      setState(() {
        _results = cached;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _results = const [];
    });
    try {
      final found = <VideoItem>[];
      final seen = <String>{};
      // Full name first, then abbreviation search; keep titles that mention the book.
      for (final q in [book.name, book.abbr]) {
        List<VideoItem> rows;
        try {
          rows = await _search(q);
        } catch (_) {
          if (q == book.name) rethrow;
          rows = const [];
        }
        if (!mounted || ticket != _ticket) return;
        for (final v in rows) {
          if (SermonClassifier.isGeneralSermon(v) && seen.add(v.url)) {
            found.add(v);
          }
        }
      }
      final matched = found.where((v) => titleMentionsBibleBook(v.title, book)).toList();
      // If titles never spell the book (server matched descriptions), keep server hits.
      final result = matched.isNotEmpty ? matched : found;
      _cache[book.name] = result;
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _results = result;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _loading = false;
        _error = '설교를 불러오지 못했어요. 연결을 확인해 주세요.';
      });
    }
  }

  List<VideoItem> get _shownResults {
    final book = _selected;
    final ch = _chapter;
    if (book == null || ch == null) return _results;
    return _results.where((v) => titleMentionsBibleBook(v.title, book, chapter: ch)).toList();
  }

  Set<int> get _chapters {
    final book = _selected;
    if (book == null) return const {};
    final out = <int>{};
    for (final v in _results) {
      final ch = chapterInTitle(v.title, book);
      if (ch != null) out.add(ch);
    }
    return out;
  }

  Widget _bookList(LogosColors c) {
    final books = _visibleBooks;
    return SwipeBackRegion(
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            key: const ValueKey('bible-book-search'),
            decoration: const InputDecoration(
              hintText: '책 이름·약어로 찾기 (예: 로마서, 롬)',
              prefixIcon: Icon(Icons.search_rounded),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _filter = v.trim()),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: SanctuaryFilterChip(
                  key: const ValueKey('bible-tab-old'),
                  label: '구약 39권',
                  selected: _oldTestament,
                  onTap: () => setState(() => _oldTestament = true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SanctuaryFilterChip(
                  key: const ValueKey('bible-tab-new'),
                  label: '신약 27권',
                  selected: !_oldTestament,
                  onTap: () => setState(() => _oldTestament = false),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: books.isEmpty
              ? Center(child: Text('찾는 책이 없어요.', style: TextStyle(color: c.secondary)))
              : GridView.builder(
                  key: const ValueKey('bible-book-grid'),
                  padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + MiniPlayerClearance.of(context)),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 156,
                    mainAxisExtent: (60 * (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 1.65)).ceilToDouble(),
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: books.length,
                  itemBuilder: (context, i) {
                    final b = books[i];
                    final selected = _selected?.name == b.name;
                    return Material(
                      color: selected ? c.accent.withValues(alpha: 0.16) : c.surfaceMuted,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        key: ValueKey('bible-book-${b.name}'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => unawaited(_selectBook(b)),
                        child: Center(
                          child: Text(
                            '${b.name} (${b.abbr})',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    ),
    );
  }

  Widget _detail(LogosColors c, {required bool wide}) {
    final book = _selected;
    if (book == null) {
      return Center(
        child: Text('성경 책을 고르면 관련 설교가 여기에 보여요.', style: TextStyle(color: c.secondary)),
      );
    }
    final results = _shownResults;
    final chapters = _chapters.toList()..sort();
    return SwipeBackRegion(
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
          child: Row(
            children: [
              if (!wide)
                IconButton(
                  key: const ValueKey('bible-back-to-books'),
                  tooltip: '책 목록',
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => setState(() {
                    _selected = null;
                    _chapter = null;
                  }),
                ),
              Expanded(
                child: Text(
                  '${book.name} 설교 (${results.length})',
                  key: const ValueKey('bible-result-title'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.ink),
                ),
              ),
            ],
          ),
        ),
        if (chapters.isNotEmpty)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    key: const ValueKey('bible-chapter-all'),
                    label: const Text('전체 장'),
                    selected: _chapter == null,
                    onSelected: (_) => setState(() => _chapter = null),
                  ),
                ),
                for (final ch in chapters)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: ValueKey('bible-chapter-$ch'),
                      label: Text('$ch장'),
                      selected: _chapter == ch,
                      onSelected: (_) => setState(() => _chapter = ch),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: _loading
              ? const SanctuaryVideoListSkeleton(count: 3)
              : _error != null
                  ? Center(child: Text(_error!))
                  : results.isEmpty
                      ? Center(
                          child: Text(
                            _chapter == null ? '이 책으로 찾은 설교가 없어요.' : '이 장으로 찾은 설교가 없어요.',
                            style: TextStyle(color: c.secondary),
                          ),
                        )
                      : ListView.builder(
                          key: const ValueKey('bible-result-list'),
                          padding: EdgeInsets.only(bottom: MiniPlayerClearance.of(context)),
                          itemCount: results.length,
                          itemBuilder: (context, i) {
                            final v = results[i];
                            return ListTile(
                              key: ValueKey('bible-result-$i'),
                              minTileHeight: 56,
                              leading: const Icon(Icons.play_circle_outline_rounded),
                              title: Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                              subtitle: v.date.isEmpty ? null : Text(v.date),
                              onTap: () => unawaited(openPlaybackScreen(context, v, playlist: results)),
                              trailing: IconButton(
                                tooltip: '듣기 모드로 재생',
                                icon: const Icon(Icons.headphones_rounded),
                                onPressed: () => unawaited(
                                  openPlaybackScreen(context, v, audioOnly: true, playlist: results),
                                ),
                              ),
                            );
                          },
                        ),
        ),
      ],
    ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(title: '성경 66권 설교 찾기', onBack: () => Navigator.of(context).maybePop()),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                // 5.26.210: foldables / tablets show books and sermons side by side.
                if (box.maxWidth >= 900) {
                  return Row(
                    key: const ValueKey('bible-two-pane'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: box.maxWidth * 0.42, child: _bookList(c)),
                      const VerticalDivider(width: 1),
                      Expanded(child: _detail(c, wide: true)),
                    ],
                  );
                }
                return _selected == null ? _bookList(c) : _detail(c, wide: false);
              },
            ),
          ),
        ],
      ),
    ),
    );
  }
}
