import '../services/worship_reminder_213.dart';
import '../widgets/logos_motion.dart';
import '../widgets/tab_swipe_navigation.dart';
import '../services/calendar_bridge_210.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/church_guide_api.dart';
import '../data/models.dart';
import '../services/app_state.dart';
import '../services/church_update_alerts.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';

/// Returns the adjacent index when moving by [delta] (-1 prev, +1 next)
/// inside [section]'s current entry list, or null if unsupported/out of bounds.
int? churchGuideAdjacentIndex({
  required ChurchGuideSection section,
  required int currentIndex,
  required int totalCount,
  required int delta,
}) {
  if (section == ChurchGuideSection.worship) return null;
  if (totalCount <= 1 || currentIndex < 0 || currentIndex >= totalCount) {
    return null;
  }
  final next = currentIndex + delta;
  if (next < 0 || next >= totalCount) return null;
  return next;
}

enum ChurchGuideSection {
  bulletins('교회 주보'),
  news('교우소식'),
  worship('예배안내'),
  newspaper('연세뉴스');

  const ChurchGuideSection(this.title);

  final String title;
}

class ChurchGuideScreen extends StatefulWidget {
  const ChurchGuideScreen({
    super.key,
    required this.section,
    this.initialEntry,
    this.initialEntries,
    this.returnToList = false,
  });

  final ChurchGuideSection section;
  final GuideEntry? initialEntry;
  final List<GuideEntry>? initialEntries;

  /// 5.26.205: opened from a notification for one post; back shows the list.
  final bool returnToList;

  @override
  State<ChurchGuideScreen> createState() => _ChurchGuideScreenState();
}

class _ChurchGuideScreenState extends State<ChurchGuideScreen> {
  NewspaperSection _newsSection = NewspaperSection.events;
  int _page = 1;
  bool _hasMore = false;
  bool _loading = true;
  String? _error;

  List<GuideEntry> _entries = const [];
  List<WorshipGroup> _worshipGroups = const [];
  int _selectedWorshipGroup = 0;
  // 5.26.206: 교우소식 filter — null means 전체.
  NewsTopic? _newsTopicFilter;

  GuideEntry? _openedEntry;
  bool _articleLoading = false;
  String? _articleError;
  List<ArticlePiece> _pieces = const [];
  double? _dragStartX;
  double _dragDx = 0;

  @override
  void initState() {
    super.initState();
    // 5.26.202: opening 교우소식 / 교회 주보 clears its `N` badge.
    final updateKind = switch (widget.section) {
      ChurchGuideSection.news => ChurchUpdateKind.news,
      ChurchGuideSection.bulletins => ChurchUpdateKind.bulletin,
      _ => null,
    };
    if (updateKind != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(AppStateScope.maybeOf(context)?.updates.markRead(updateKind));
      });
    }
    if (widget.initialEntries != null) {
      _entries = widget.initialEntries!;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.initialEntry != null) {
        _openEntry(widget.initialEntry!);
        if (_entries.isEmpty && widget.section != ChurchGuideSection.worship) {
          _loadEntriesSilently();
        }
      } else {
        _loadList();
      }
    });
  }

  Future<void> _loadEntriesSilently() async {
    final state = AppStateScope.of(context);
    try {
      final res = switch (widget.section) {
        ChurchGuideSection.bulletins => await state.guideApi.bulletins(1),
        ChurchGuideSection.news => await state.guideApi.news(1),
        ChurchGuideSection.newspaper =>
          await state.guideApi.newspaper(_newsSection, 1),
        ChurchGuideSection.worship => null,
      };
      if (!mounted || res == null) return;
      setState(() {
        _entries = res.entries;
        _hasMore = res.hasMore;
      });
    } catch (_) {
      // Keep current opened entry without disturbing reading.
    }
  }

  int _currentEntryIndex() {
    final opened = _openedEntry;
    if (opened == null || _entries.isEmpty) return -1;
    return _entries.indexWhere(
      (e) =>
          (opened.id.isNotEmpty && e.id == opened.id) ||
          (opened.url.isNotEmpty && e.url == opened.url),
    );
  }

  void _navigateArticle(int delta) {
    final target = churchGuideAdjacentIndex(
      section: widget.section,
      currentIndex: _currentEntryIndex(),
      totalCount: _entries.length,
      delta: delta,
    );
    if (target == null) return;
    HapticFeedback.selectionClick();
    _openEntry(_entries[target]);
  }

  Future<void> _loadList({int page = 1}) async {
    final state = AppStateScope.of(context);
    setState(() {
      _page = page;
      _loading = true;
      _error = null;
    });
    try {
      switch (widget.section) {
        case ChurchGuideSection.bulletins:
          final res = await state.guideApi.bulletins(page);
          if (!mounted) return;
          setState(() {
            _entries = res.entries;
            _hasMore = res.hasMore;
            _loading = false;
          });
        case ChurchGuideSection.news:
          final res = await state.guideApi.news(page);
          if (!mounted) return;
          setState(() {
            _entries = res.entries;
            _hasMore = res.hasMore;
            _loading = false;
          });
        case ChurchGuideSection.newspaper:
          final res = await state.guideApi.newspaper(_newsSection, page);
          if (!mounted) return;
          setState(() {
            _entries = res.entries;
            _hasMore = res.hasMore;
            _loading = false;
          });
        case ChurchGuideSection.worship:
          final groups = await state.guideApi.worship();
          if (!mounted) return;
          setState(() {
            _worshipGroups = groups;
            _selectedWorshipGroup = 0;
            _loading = false;
          });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '${widget.section.title} 내용을 불러오지 못했어요. 다시 시도해 주세요.';
      });
    }
  }

  Future<void> _openEntry(GuideEntry entry) async {
    final state = AppStateScope.of(context);
    setState(() {
      _openedEntry = entry;
      _articleLoading = true;
      _articleError = null;
      _pieces = const [];
    });
    try {
      late final List<ArticlePiece> loaded;
      switch (widget.section) {
        case ChurchGuideSection.bulletins:
          final text = await state.guideApi.issue(entry.id);
          loaded = text.isEmpty ? const [] : [ArticlePiece(text: text)];
        case ChurchGuideSection.news:
          loaded = await state.guideApi.newsPieces(entry.id);
        case ChurchGuideSection.newspaper:
          loaded = await state.guideApi.newspaperPieces(entry.url);
        case ChurchGuideSection.worship:
          loaded = const [];
      }
      if (!mounted) return;
      setState(() {
        _pieces = loaded;
        _articleLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _articleLoading = false;
        _articleError = '본문을 불러오지 못했어요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;

    return SwipeBackRegion(
      enabled: _openedEntry == null,
      child: PopScope(
      canPop: _openedEntry == null ||
          (widget.initialEntry != null && !widget.returnToList),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _openedEntry != null) {
          setState(() => _openedEntry = null);
          if (_entries.isEmpty && _worshipGroups.isEmpty) {
            _loadList();
          }
        }
      },
      child: Scaffold(
        backgroundColor: c.canvas,
        body: Column(
          children: [
            SanctuaryHeader(
              title: _openedEntry == null
                  ? widget.section.title
                  : (widget.section == ChurchGuideSection.bulletins
                      ? ChurchGuideApi.bulletinHeading(_openedEntry!.title)
                      : ChurchGuideApi.newsDisplayTitle(_openedEntry!.title)),
              onBack: () {
                if (_openedEntry != null &&
                    (widget.initialEntry == null || widget.returnToList)) {
                  setState(() => _openedEntry = null);
                  if (_entries.isEmpty) _loadList();
                } else {
                  Navigator.of(context).maybePop();
                }
              },
              trailing: _openedEntry != null
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          onPressed: () =>
                              state.setGuideFontSize(state.guideFontSize - 1.5),
                          tooltip: '글자 작게',
                          icon: Icon(Icons.text_decrease_rounded, color: c.ink),
                        ),
                        IconButton(
                          onPressed: () =>
                              state.setGuideFontSize(state.guideFontSize + 1.5),
                          tooltip: '글자 크게',
                          icon: Icon(Icons.text_increase_rounded, color: c.ink),
                        ),
                      ],
                    )
                  : (widget.section == ChurchGuideSection.worship
                          ? IconButton(
                              key: const ValueKey('worship-reminder-button'),
                              tooltip: '예배 10분 전 알림',
                              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                              icon: const Icon(Icons.notifications_none_rounded),
                              onPressed: () => showModalBottomSheet<void>(
                                context: context,
                                showDragHandle: true,
                                builder: (_) => SafeArea(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                                    child: WorshipReminderSettingsCard213(
                                      requestPermission: state.nativeBridge.requestNotificationPermission,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : null),
            ),
            Expanded(
              child: _openedEntry != null
                  ? _buildArticle(state, c)
                  : _buildBody(c),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildBody(LogosColors c) {
    return RefreshIndicator(
      onRefresh: () => _loadList(page: _page),
      color: c.accent,
      child: ListView(
      key: PageStorageKey<String>('church-guide-list-${widget.section.name}'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.section == ChurchGuideSection.news && _openedEntry == null) ...[
                  _buildNewsTopicChips(),
                  const SizedBox(height: 14),
                ],
                if (widget.section == ChurchGuideSection.newspaper) ...[
                  SanctuarySegmentBar<NewspaperSection>(
                    options: NewspaperSection.values
                        .map(
                          (s) => SanctuarySegmentOption(
                            value: s,
                            label: s.label,
                          ),
                        )
                        .toList(growable: false),
                    selected: _newsSection,
                    onChanged: (next) {
                      setState(() => _newsSection = next);
                      _loadList(page: 1);
                    },
                  ),
                  const SizedBox(height: 14),
                ],
                if (_loading)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: const SanctuaryVideoListSkeleton(count: 3),
                  )
                else if (_error != null)
                  SanctuaryCard(
                    child: Column(
                      children: [
                        Text(_error!, style: TextStyle(color: c.secondary)),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () => _loadList(page: _page),
                          child: const Text('다시 시도'),
                        ),
                      ],
                    ),
                  )
                else if (widget.section == ChurchGuideSection.worship)
                  ..._buildWorship(c)
                else
                  ..._buildEntries(c),
              ],
            ),
          ),
        ),
      ],
    ),
    );
  }

  List<Widget> _buildWorship(LogosColors c) {
    if (_worshipGroups.isEmpty) {
      return [
        SanctuaryCard(
          child: Text('예배 안내 정보가 없어요.', style: TextStyle(color: c.secondary)),
        ),
      ];
    }
    final active = _worshipGroups[_selectedWorshipGroup.clamp(
      0,
      _worshipGroups.length - 1,
    )];
    return [
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var idx = 0; idx < _worshipGroups.length; idx++) ...[
                if (idx > 0) const SizedBox(width: 8),
                SanctuaryFilterChip(
                  label: _worshipGroups[idx].title,
                  selected: idx == _selectedWorshipGroup,
                  onTap: () => setState(() => _selectedWorshipGroup = idx),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      SanctuaryCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (var i = 0; i < active.events.length; i++) ...[
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (active.events[i].name.isNotEmpty) ...[
                      Text(
                        active.events[i].name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    if (active.events[i].time.isNotEmpty)
                      Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 15,
                            color: c.accent,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              active.events[i].time,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: AddToCalendarButton(
                        key: ValueKey('worship-add-calendar-$i'),
                        title: active.events[i].name.isEmpty
                            ? active.title
                            : active.events[i].name,
                        beginMs: CalendarBridge210.nextOccurrence(
                          active.events[i].time,
                          weekday: CalendarBridge210.weekdayFromGroup(active.title),
                        )?.millisecondsSinceEpoch,
                        location: active.events[i].place,
                        description: active.events[i].time,
                      ),
                    ),
                    if (active.events[i].place.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.place_outlined,
                            size: 15,
                            color: c.secondary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              active.events[i].place,
                              style: TextStyle(
                                fontSize: 13,
                                color: c.secondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (i < active.events.length - 1)
                Divider(height: 1, color: c.separator),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _buildNewsTopicChips() {
    const options = <(NewsTopic?, String)>[
      (null, '전체'),
      (NewsTopic.condolence, '장례'),
      (NewsTopic.wedding, '결혼'),
      (NewsTopic.birth, '출산'),
      (NewsTopic.other, '기타'),
    ];
    return ConstrainedBox(
      key: const ValueKey('news-topic-filter'),
      constraints: const BoxConstraints(minHeight: 44),
      child: SnapChipRow(
          builder: (context, snapController, snapPhysics) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
            controller: snapController,
            physics: snapPhysics,
        child: Row(
          children: [
            for (var idx = 0; idx < options.length; idx++) ...[
              if (idx > 0) const SizedBox(width: 8),
              SanctuaryFilterChip(
                label: options[idx].$2,
                selected: _newsTopicFilter == options[idx].$1,
                onTap: () => setState(() => _newsTopicFilter = options[idx].$1),
              ),
            ],
          ],
        ),
      ),
        ),
    );
  }

  List<GuideEntry> get _visibleEntries {
    final filter = _newsTopicFilter;
    if (widget.section != ChurchGuideSection.news || filter == null) {
      return _entries;
    }
    return _entries.where((e) {
      final topic = ChurchGuideApi.newsListTopic(e.title);
      if (filter == NewsTopic.other) {
        return topic != NewsTopic.condolence &&
            topic != NewsTopic.wedding &&
            topic != NewsTopic.birth;
      }
      return topic == filter;
    }).toList(growable: false);
  }

  Widget _newsTopicIcon(NewsTopic topic) {
    final (icon, bg, fg) = switch (topic) {
      NewsTopic.condolence => (
          Icons.local_florist_outlined,
          const Color(0xFFE8ECF1),
          const Color(0xFF4A5568),
        ),
      NewsTopic.wedding => (
          Icons.favorite_outline_rounded,
          const Color(0xFFFBE4EA),
          const Color(0xFFB8325A),
        ),
      NewsTopic.birth => (
          Icons.child_friendly_outlined,
          const Color(0xFFFFF1D6),
          const Color(0xFFB7791F),
        ),
      _ => (
          Icons.campaign_outlined,
          const Color(0xFFF1EEE9),
          const Color(0xFF6B6258),
        ),
    };
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Icon(icon, size: 19, color: fg),
    );
  }

  List<Widget> _buildEntries(LogosColors c) {
    final entries = _visibleEntries;
    if (_entries.isNotEmpty && entries.isEmpty) {
      return [
        SanctuaryCard(
          child: Text('이 분류의 교우소식이 없어요.', style: TextStyle(color: c.secondary)),
        ),
      ];
    }
    if (_entries.isEmpty) {
      return [
        SanctuaryCard(
          child: Text('등록된 게시물이 없어요.', style: TextStyle(color: c.secondary)),
        ),
      ];
    }
    return [
      SanctuaryCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (var i = 0; i < entries.length; i++) ...[
              InkWell(
                onTap: () => _openEntry(entries[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 13,
                  ),
                  child: Row(
                    children: [
                      if (widget.section == ChurchGuideSection.news) ...[
                        _newsTopicIcon(
                          ChurchGuideApi.newsListTopic(entries[i].title),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.section == ChurchGuideSection.bulletins
                                  ? ChurchGuideApi.bulletinHeading(
                                      entries[i].title,
                                    )
                                  : ChurchGuideApi.newsDisplayTitle(
                                      entries[i].title,
                                    ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                height: 1.32,
                                color: c.ink,
                              ),
                            ),
                            if (entries[i].date.isNotEmpty ||
                                widget.section == ChurchGuideSection.news) ...[
                              const SizedBox(height: 4),
                              Text(
                                widget.section == ChurchGuideSection.news
                                    ? [
                                        if (entries[i].date.isNotEmpty) entries[i].date,
                                        ChurchGuideApi.newsTopicLabel(
                                          ChurchGuideApi.newsListTopic(entries[i].title),
                                        ),
                                      ].join(' · ')
                                    : entries[i].date,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: c.tertiary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(Icons.chevron_right_rounded, color: c.tertiary),
                    ],
                  ),
                ),
              ),
              if (i < entries.length - 1)
                Divider(height: 1, indent: 16, endIndent: 16, color: c.separator),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          OutlinedButton(
            onPressed: _page > 1 ? () => _loadList(page: _page - 1) : null,
            child: const Text('이전'),
          ),
          Text(
            '$_page 페이지',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: c.secondary,
            ),
          ),
          OutlinedButton(
            onPressed: _hasMore ? () => _loadList(page: _page + 1) : null,
            child: const Text('다음'),
          ),
        ],
      ),
    ];
  }

  Widget _buildArticle(AppState state, LogosColors c) {
    final entry = _openedEntry!;
    final currentIdx = _currentEntryIndex();
    final prevIdx = churchGuideAdjacentIndex(
      section: widget.section,
      currentIndex: currentIdx,
      totalCount: _entries.length,
      delta: -1,
    );
    final nextIdx = churchGuideAdjacentIndex(
      section: widget.section,
      currentIndex: currentIdx,
      totalCount: _entries.length,
      delta: 1,
    );
    final swipeEnabled =
        widget.section != ChurchGuideSection.worship && _entries.length > 1;
    final screenWidth = MediaQuery.sizeOf(context).width;

    final listView = ListView(
      key: ValueKey<String>('church-guide-article-${entry.id}-${entry.url}'),
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: SanctuaryCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.section == ChurchGuideSection.bulletins
                        ? ChurchGuideApi.bulletinHeading(entry.title)
                        : ChurchGuideApi.newsDisplayTitle(entry.title),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      height: 1.35,
                      color: c.ink,
                    ),
                  ),
                  if (entry.date.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      widget.section == ChurchGuideSection.bulletins
                          ? ChurchGuideApi.bulletinUploadedLabel(entry.date)
                          : entry.date,
                      style: TextStyle(fontSize: 12.5, color: c.tertiary),
                    ),
                  ],
                  Divider(height: 24, color: c.separator),
                  if (_articleLoading)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 30),
                      child: const SanctuaryTextSkeleton(),
                    )
                  else if (_articleError != null)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_articleError!, style: TextStyle(color: c.secondary)),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              key: const ValueKey('guide-article-retry'),
                              onPressed: () => _openEntry(entry),
                              icon: const Icon(Icons.refresh_rounded, size: 17),
                              label: const Text('다시 시도'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () {
                                final uri = Uri.tryParse(entry.url);
                                if (uri != null) {
                                  launchUrl(uri, mode: LaunchMode.externalApplication);
                                }
                              },
                              icon: const Icon(Icons.open_in_new_rounded, size: 17),
                              label: const Text('웹에서 원문 보기'),
                            ),
                          ],
                        ),
                      ],
                    )
                  else if (_pieces.isEmpty)
                    Text('본문 내용이 없어요.', style: TextStyle(color: c.secondary))
                  else
                    ..._pieces.map(
                      (p) => Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: p.isImage
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  LogosGeometry.subCardRadius,
                                ),
                                child: Image.network(
                                  p.imageUrl,
                                  cacheWidth: 1080,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      const SizedBox.shrink(),
                                ),
                              )
                            : widget.section == ChurchGuideSection.bulletins
                                ? _BulletinTextPiece(
                                    text: p.text,
                                    fontSize: state.guideFontSize,
                                    color: c.ink,
                                  )
                                : SelectionArea(
                                    child: Text(
                                      p.text,
                                      style: TextStyle(
                                        fontSize: state.guideFontSize,
                                        height: 1.68,
                                        color: c.ink,
                                      ),
                                    ),
                                  ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (swipeEnabled && currentIdx >= 0) ...[
          const SizedBox(height: 14),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: prevIdx == null
                          ? null
                          : () => _navigateArticle(-1),
                      icon: const Icon(Icons.chevron_left_rounded, size: 20),
                      label: const Text('이전 글'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      '${currentIdx + 1} / ${_entries.length}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.secondary,
                      ),
                    ),
                  ),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: nextIdx == null
                          ? null
                          : () => _navigateArticle(1),
                      icon: const Icon(Icons.chevron_right_rounded, size: 20),
                      label: const Text('다음 글'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    if (!swipeEnabled) return listView;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (details) {
        _dragStartX = details.globalPosition.dx;
        _dragDx = 0;
      },
      onHorizontalDragUpdate: (details) {
        final startX = _dragStartX;
        if (startX == null || startX < 36 || startX > screenWidth - 36) return;
        _dragDx += details.delta.dx;
      },
      onHorizontalDragEnd: (details) {
        final startX = _dragStartX;
        final dx = _dragDx;
        _dragStartX = null;
        _dragDx = 0;
        if (startX == null || startX < 36 || startX > screenWidth - 36) return;
        final vx = details.primaryVelocity ?? 0;
        if (vx < -250 || dx < -64) {
          _navigateArticle(1);
        } else if (vx > 250 || dx > 64) {
          _navigateArticle(-1);
        }
      },
      onHorizontalDragCancel: () {
        _dragStartX = null;
        _dragDx = 0;
      },
      child: listView,
    );
  }
}


class _BulletinTextPiece extends StatefulWidget {
  const _BulletinTextPiece({
    required this.text,
    required this.fontSize,
    required this.color,
  });

  final String text;
  final double fontSize;
  final Color color;

  @override
  State<_BulletinTextPiece> createState() => _BulletinTextPieceState();
}

class _BulletinTextPieceState extends State<_BulletinTextPiece> {
  String _selectedText = '';

  @override
  Widget build(BuildContext context) {
    final paragraphs = ChurchGuideApi.bulletinParagraphs(widget.text);
    final gap = widget.fontSize * 0.8;
    return SelectionArea(
      onSelectionChanged: (content) {
        _selectedText = content?.plainText ?? '';
      },
      contextMenuBuilder: (context, selectableRegionState) {
        final items = selectableRegionState.contextMenuButtonItems.map((item) {
          if (item.type == ContextMenuButtonType.copy) {
            return ContextMenuButtonItem(
              type: item.type,
              label: item.label,
              onPressed: () {
                final clean = ChurchGuideApi.stripWordJoiners(_selectedText);
                if (clean.isNotEmpty) {
                  Clipboard.setData(ClipboardData(text: clean));
                }
                selectableRegionState.hideToolbar();
              },
            );
          }
          return item;
        }).toList(growable: false);
        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: selectableRegionState.contextMenuAnchors,
          buttonItems: items,
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < paragraphs.length; i++)
            Padding(
              padding: EdgeInsets.only(
                bottom: i == paragraphs.length - 1 ? 0 : gap,
              ),
              child: Text(
                ChurchGuideApi.insertWordJoiners(paragraphs[i]),
                style: TextStyle(
                  fontSize: widget.fontSize,
                  height: 1.7,
                  color: widget.color,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
