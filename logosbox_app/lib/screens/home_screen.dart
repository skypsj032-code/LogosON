import '../widgets/mini_player_dock.dart';
import '../widgets/logos_motion.dart';
import '../widgets/church_youtube_section.dart';
import 'dart:async';

import 'package:url_launcher/url_launcher.dart';

import '../services/easy_mode.dart';
import '../services/universal_preferences.dart';
import '../services/notice_banner_service.dart';
import 'library_screen.dart';

import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';

import '../data/church_api.dart';
import '../data/church_guide_api.dart';
import '../data/models.dart';
import '../data/sermon_topics.dart';
import '../services/app_state.dart';
import '../services/church_update_alerts.dart';
import '../widgets/church_update_badge.dart';
import '../services/tab_scroll_to_top.dart';
import '../services/live_engine.dart';
import '../services/live_relay.dart';
import '../services/playback_controller.dart' show liveCaptureActiveForPlayback;
import '../theme/logos_tokens.dart';
import '../widgets/logos_brand.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/push_drawer_218.dart';
import 'bible_college_screen.dart';
import 'praise_hub_screen.dart';
import 'category_browser_screen.dart';
import 'live_screen.dart';
import 'church_guide_screen.dart';
import 'phone_features.dart';
import 'playback_launcher.dart';
import 'playlists_screen.dart';
import 'sermon_browser_screen.dart';
import 'video_search_screen.dart';

/// Compacts verbose server broadcast schedules (e.g.
/// "월,화,수,목,금,토 (09:00 ~ 13:30) 매일 오전기도모임 (오전 10시~낮 12시)")
/// into a concise single-line summary with the core time first.
String formatLiveWaitingSummary(String raw) {
  var text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty || text == '방송 대기' || text == '방송 시작 대기') {
    return '다음 예배 안내';
  }
  text = text
      .replaceAll('월,화,수,목,금,토,일', '매일')
      .replaceAll('월,화,수,목,금,토', '월~토')
      .replaceAll('월,화,수,목,금', '월~금');
  final pattern = RegExp(
    r'^(매일|월~토|월~금|[월화수목금토일,~]+)\s*\(?\s*(\d{1,2}:\d{2})\s*~\s*(\d{1,2}:\d{2})\s*\)?\s*(.+)$',
  );
  final match = pattern.firstMatch(text);
  if (match != null) {
    final days = match.group(1)!.trim();
    final time = '${match.group(2)!}~${match.group(3)!}';
    var name = match.group(4)!.trim();
    name = name
        .replaceFirst(RegExp(r'\s*\((?:오전|오후|낮|밤)?\s*\d{1,2}시[^)]*~[^)]*\)\s*$'), '')
        .trim();
    if (name.isEmpty) return '$time ($days)';
    return '$time $name ($days)';
  }
  return text.replaceAllMapped(
    RegExp(r'\(\s*(\d{1,2}:\d{2})\s*~\s*(\d{1,2}:\d{2})\s*\)'),
    (m) => '${m.group(1)}~${m.group(2)}',
  );
}

Future<void> showHomeLayoutEditor(BuildContext context) async {
  final state = AppStateScope.of(context);
  var draft = List<HomeCardSetting>.from(state.homeLayout);

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final c = ctx.logos;
          final compactReorder = MediaQuery.sizeOf(ctx).width < 360 &&
              MediaQuery.textScalerOf(ctx).scale(14) / 14 >= 1.4;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      overflowAlignment: OverflowBarAlignment.start,
                      spacing: 8,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            '홈 화면 카드 구성',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: c.ink,
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                              onPressed: () {
                                setSheetState(() {
                                  draft = HomeCardId.values
                                      .map(
                                        (id) => HomeCardSetting(id: id, visible: true),
                                      )
                                      .toList(growable: false);
                                });
                              },
                              child: const Text('초기화'),
                            ),
                            IconButton(
                              key: const ValueKey('home-layout-close'),
                              tooltip: '닫기',
                              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                              onPressed: () => Navigator.of(ctx).pop(),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                      ],
                    ),
                  Text(
                    '위·아래 버튼이나 손잡이를 끌어 카드 순서를 바꿀 수 있어요.',
                    style: TextStyle(
                      fontSize: 13,
                      color: c.secondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ReorderableListView.builder(
                      shrinkWrap: true,
                      buildDefaultDragHandles: false,
                      itemCount: draft.length,
                      onReorderItem: (oldIndex, newIndex) {
                        setSheetState(() {
                          final moved = draft.removeAt(oldIndex);
                          draft.insert(newIndex, moved);
                        });
                      },
                      itemBuilder: (_, idx) {
                        final item = draft[idx];
                        final upBtn = IconButton(
                          key: ValueKey('home-layout-up-${item.id.id}'),
                          tooltip: '${item.id.label} 위로 이동',
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          onPressed: idx > 0
                              ? () => setSheetState(() {
                                    final moved = draft.removeAt(idx);
                                    draft.insert(idx - 1, moved);
                                  })
                              : null,
                          icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                        );
                        final downBtn = IconButton(
                          key: ValueKey('home-layout-down-${item.id.id}'),
                          tooltip: '${item.id.label} 아래로 이동',
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          onPressed: idx < draft.length - 1
                              ? () => setSheetState(() {
                                    final moved = draft.removeAt(idx);
                                    draft.insert(idx + 1, moved);
                                  })
                              : null,
                          icon: const Icon(
                            Icons.arrow_downward_rounded,
                            size: 20,
                          ),
                        );
                        final toggleRow = Row(
                          children: [
                            ReorderableDragStartListener(
                              index: idx,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Icon(Icons.drag_handle_rounded, size: 20, color: c.tertiary),
                              ),
                            ),
                            Expanded(
                              child: SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  item.id.label,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: c.ink,
                                  ),
                                ),
                                value: item.visible,
                                onChanged: (val) => setSheetState(() {
                                  draft[idx] = item.copyWith(visible: val);
                                }),
                              ),
                            ),
                            if (!compactReorder) ...[upBtn, downBtn],
                          ],
                        );
                        return Container(
                          key: ValueKey(item.id.id),
                          decoration: BoxDecoration(
                            border: idx < draft.length - 1
                                ? Border(bottom: BorderSide(color: c.separator, width: 1))
                                : null,
                          ),
                          child: compactReorder
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    toggleRow,
                                    Padding(
                                      padding: const EdgeInsets.only(left: 20, bottom: 4),
                                      child: Wrap(
                                        spacing: 4,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            '순서 이동',
                                            style: TextStyle(fontSize: 12.5, color: c.secondary),
                                          ),
                                          upBtn,
                                          downBtn,
                                        ],
                                      ),
                                    ),
                                  ],
                                )
                              : toggleRow,
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () async {
                      await state.updateHomeLayout(draft);
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    child: const Text('적용하기'),
                  ),
                ],
              ),
              ),
            ),
          );
        },
      );
    },
  );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  bool _loadingFeed = true;
  bool _visible = true;
  String? _feedError;
  HomeFeedData _feed = const HomeFeedData(sections: []);
  LiveStatus? _liveStatus;
  bool _relayOpen = false;
  int _liveCheckSeq = 0;
  int _seenRelayGen = LiveRelay.generation;
  bool _relayReloadScheduled = false;
  AppState? _appState;
  bool _liveLoading = true;
  bool _liveError = false;
  Timer? _livePoll;
  GuideEntry? _latestBulletin;
  bool _bulletinError = false;
  List<GuideEntry> _recentNews = const [];
  String _newsExcerpt = '';
  bool _newsError = false;
  List<GuideEntry> _recentNewspaper = const [];
  String _newspaperExcerpt = '';
  bool _newspaperError = false;
  // 5.26.208: emergency 1-line notice banner (non-blocking fetch).
  NoticeBanner _notice = NoticeBanner.inactive;
  String? _noticeDismissedId;
  final NoticeBannerService _noticeService = NoticeBannerService();

  Future<void> _loadNotice() async {
    final dismissed = await _noticeService.dismissedId();
    final notice = await _noticeService.fetch();
    if (!mounted) return;
    setState(() {
      _noticeDismissedId = dismissed;
      _notice = notice;
    });
  }

  @override
  void initState() {
    super.initState();
    LiveRelay.lockChanges.addListener(_onRelayLocked);
    unawaited(_loadNotice());
    WidgetsBinding.instance.addObserver(this);
    final life = WidgetsBinding.instance.lifecycleState;
    _visible = life == null || life == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  // 5.26.202: automatic muted live preview inside the home `방송 중` card.
  bool _autoPreviewOwned = false;
  bool _autoPreviewDismissed = false;
  bool _autoPreviewScheduled = false;
  bool _tabVisible = true;

  bool _homePreviewVisible() {
    if (!mounted || !_visible || !_tabVisible) return false;
    if (UniversalPreferences.dataSaver.value) return false;
    return ModalRoute.of(context)?.isCurrent ?? true;
  }

  /// Another screen (full player, pushed page) covers the home route.
  bool _homeCoveredByRoute() =>
      mounted && !(ModalRoute.of(context)?.isCurrent ?? true);

  void _scheduleAutoPreview() {
    if (_autoPreviewScheduled) return;
    _autoPreviewScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _autoPreviewScheduled = false;
      if (mounted) unawaited(_syncAutoPreview());
    });
  }

  Future<void> _syncAutoPreview() async {
    final state = AppStateScope.of(context);
    final playback = state.playback;
    final visible = _homePreviewVisible();
    if (!visible) {
      // Another screen on top of home (e.g. the full player) took over: keep it.
      if (_homeCoveredByRoute() && _visible && _tabVisible) {
        _autoPreviewOwned = false;
        return;
      }
      // Left the home tab or went to the background: stop our preview.
      if (_autoPreviewOwned && playback.hasSession && playback.isLive) {
        _autoPreviewOwned = false;
        await playback.stop();
      }
      return;
    }
    final live = _liveStatus;
    if (_liveError || live == null || !live.open || live.url.isEmpty) return;
    if (_relayOpen) return;
    if (_autoPreviewDismissed || _autoPreviewOwned) return;
    // Another playback (sermon, listening mode, full live) is active.
    if (playback.hasSession) return;
    if (await liveCaptureActiveForPlayback()) return;
    if (!mounted || !_homePreviewVisible() || playback.hasSession ||
        _relayOpen || _liveError || !identical(_liveStatus, live)) {
      return;
    }
    _autoPreviewOwned = true;
    await playback.open(
      VideoItem(
        title: '연세중앙교회 실시간 방송',
        date: '',
        url: live.url,
        category: '생방송',
      ),
      isLive: true,
      liveAudioSource: LiveAudioSource.church,
      startMuted: true,
    );
    if (mounted && !_homePreviewVisible() && _autoPreviewOwned &&
        playback.hasSession && playback.isLive) {
      _autoPreviewOwned = false;
      await playback.stop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _scheduleAutoPreview();
    _livePoll?.cancel();
    if (!_visible) return;
    _scheduleLivePoll();
    final appState = _appState;
    if (appState != null) _scheduleRelayReload(appState);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _appState = AppStateScope.of(context);
    _syncTabScrollBus();
  }

  void _onRelayLocked() {
    if (!mounted) return;
    final playback = _appState?.playback;
    if (playback != null && LiveRelay.isHiddenVideo(playback.currentVideo)) {
      unawaited(playback.stop());
    }
    _seenRelayGen = LiveRelay.generation;
    if (!_relayOpen) return;
    ++_liveCheckSeq;
    setState(() {
      _relayOpen = false;
      _liveLoading = false;
      _liveError = false;
      _liveStatus = LiveStatus(
        open: false,
        url: '',
        message: _liveStatus?.message ?? '',
      );
    });
    _scheduleLivePoll();
  }

  void _scheduleRelayReload(AppState state) {
    if (!_visible || !_tabVisible || _homeCoveredByRoute() ||
        _seenRelayGen == LiveRelay.generation || _relayReloadScheduled) {
      return;
    }
    _relayReloadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _relayReloadScheduled = false;
      if (!mounted || !_visible || !_tabVisible || _homeCoveredByRoute() ||
          _seenRelayGen == LiveRelay.generation) {
        return;
      }
      unawaited(_loadLive(state));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  final ScrollController _tabScrollController = ScrollController();
  TabScrollToTop? _tabScrollBus;

  void _syncTabScrollBus() {
    final bus = TabScrollToTop.maybeOf(context);
    if (identical(bus, _tabScrollBus)) return;
    _tabScrollBus?.removeListener(_onTabRetap);
    _tabScrollBus = bus;
    _tabScrollBus?.addListener(_onTabRetap);
  }

  void _onTabRetap() {
    if (_tabScrollBus?.tab != 0) return;
    if (animateScrollToTop(_tabScrollController)) {
      unawaited(HapticFeedback.selectionClick());
    }
  }

  @override
  void dispose() {
    LiveRelay.lockChanges.removeListener(_onRelayLocked);
    _tabScrollBus?.removeListener(_onTabRetap);
    _tabScrollController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _livePoll?.cancel();
    super.dispose();
  }

  void _scheduleLivePoll() {
    _livePoll?.cancel();
    if (!mounted || !_visible) return;
    final state = AppStateScope.of(context);
    if (!state.playbackSettings.liveWait) return;
    final sec = state.playbackSettings.liveIntervalSec.clamp(10, 120);
    _livePoll = Timer(Duration(seconds: sec), () {
      if (mounted && _visible) unawaited(_loadLive(state));
    });
  }

  Future<void> _loadAll() async {
    final state = AppStateScope.of(context);
    setState(() {
      _loadingFeed = true;
      _feedError = null;
    });

    await Future.wait([
      _loadLive(state),
      _loadFeed(state),
      _loadGuides(state),
    ]);
  }

  Future<void> _loadLive(AppState state) async {
    final seq = ++_liveCheckSeq;
    _seenRelayGen = LiveRelay.generation;
    if (mounted) {
      setState(() => _liveLoading = true);
    }
    try {
      final official = await state.api.fetchLiveStatus();
      if (!mounted || seq != _liveCheckSeq) return;
      LiveStatus? relay;
      if (!official.open) {
        try {
          relay = await state.api.fetchUnlockedLive(official);
        } catch (_) {
          relay = null;
        }
        if (!mounted || seq != _liveCheckSeq) return;
      }
      final result = relay ?? official;
      setState(() {
        _liveStatus = result;
        _relayOpen = relay != null;
        _liveError = false;
        _liveLoading = false;
      });
      if (!official.open) _scheduleLivePoll();
    } catch (_) {
      if (!mounted || seq != _liveCheckSeq) return;
      setState(() {
        _relayOpen = false;
        _liveError = true;
        _liveLoading = false;
      });
      _scheduleLivePoll();
    }
  }

  Future<void> _loadFeed(AppState state) async {
    try {
      final feed = await state.api.fetchHomeFeed();
      if (!mounted) return;
      setState(() {
        _feed = feed;
        _loadingFeed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingFeed = false;
        _feedError = '최신 영상을 불러오지 못했어요. 인터넷 연결을 확인한 뒤 다시 시도해 주세요.';
      });
    }
  }

  Future<void> _loadGuides(AppState state) async {
    await Future.wait([
      _loadBulletins(state),
      _loadNews(state),
      _loadNewspaper(state),
    ]);
  }

  Future<void> _loadBulletins(AppState state) async {
    try {
      final bulletins = await state.guideApi.bulletins(1);
      if (!mounted) return;
      setState(() {
        _latestBulletin = bulletins.entries.isNotEmpty ? bulletins.entries.first : null;
        _bulletinError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _bulletinError = true);
    }
  }

  Future<void> _loadNews(AppState state) async {
    try {
      final news = await state.guideApi.news(1);
      if (!mounted) return;
      if (news.entries.isEmpty) {
        setState(() {
          _recentNews = const [];
          _newsExcerpt = '';
          _newsError = false;
        });
        return;
      }
      final first = news.entries.first;
      var excerpt = '';
      try {
        final body = await state.guideApi.newsBody(first.id);
        final topic = ChurchGuideApi.newsTopic(first.title, body);
        excerpt = ChurchGuideApi.homeNewsExcerpt(first.title, body, topic);
      } catch (_) {
        excerpt = '';
      }
      if (!mounted) return;
      setState(() {
        _recentNews = news.entries.take(3).toList();
        _newsExcerpt = excerpt;
        _newsError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _newsError = true);
    }
  }

  Future<void> _loadNewspaper(AppState state) async {
    try {
      final papers = await state.guideApi.recentNewspaper(2);
      if (!mounted) return;
      if (papers.isEmpty) {
        setState(() {
          _recentNewspaper = const [];
          _newspaperExcerpt = '';
          _newspaperError = false;
        });
        return;
      }
      var excerpt = '';
      try {
        excerpt = await state.guideApi.newspaperExcerpt(papers.first);
      } catch (_) {
        excerpt = '';
      }
      if (!mounted) return;
      setState(() {
        _recentNewspaper = papers;
        _newspaperExcerpt = excerpt;
        _newspaperError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _newspaperError = true);
    }
  }

  void _push(Widget page) {
    Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;
    _tabVisible = Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    if (ModalRoute.isCurrentOf(context) ?? true) {
      _scheduleRelayReload(state);
    }
    _scheduleAutoPreview();
    final visibleCards = state.homeLayout.where((e) => e.visible).toList();
    final liveOpen = !_liveError && (_liveStatus?.open ?? false);
    final promoteLiveTop = liveOpen && visibleCards.any((e) => e.id == HomeCardId.live);

    return Column(
      children: [
        _buildTopBar(state, c),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: RefreshIndicator(
              onRefresh: _loadAll,
              color: c.accent,
              child: ListView(
                controller: _tabScrollController,
                padding: EdgeInsets.fromLTRB(16, 14, 16, 28 + MiniPlayerClearance.of(context)),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1200),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_notice.visibleWith(_noticeDismissedId)) ...[
                            _buildNoticeBanner(c),
                            const SizedBox(height: 14),
                          ],
                          ValueListenableBuilder<bool>(
                            valueListenable: EasyModeSettings.enabled,
                            builder: (context, easy, _) => easy
                                ? _buildEasyHome(c)
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      if (promoteLiveTop) ...[
                                        _buildLiveCard(context, state, c),
                                        const SizedBox(height: 14),
                                      ],
                                      // 5.26.201: prominent 1-tap entry cards for 설교 다시보기, 성경대학, 찬양.
                                      _buildFeaturedEntries(c),
                                      const SizedBox(height: 14),
                                      if (state.sortedResumeList.isNotEmpty) ...[
                                        _buildResumeShortcutCard(context, state.sortedResumeList.first, c, featured: !promoteLiveTop),
                                        const SizedBox(height: 14),
                                      ],
                                      for (final setting in visibleCards)
                                        if (!(promoteLiveTop && setting.id == HomeCardId.live)) ...[
                                          _buildCardModule(context, state, c, setting.id),
                                          const SizedBox(height: 14),
                                        ],
                                      Center(
                                        child: TextButton.icon(
                                          key: const ValueKey('home-edit-layout'),
                                          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                                          onPressed: () => showHomeLayoutEditor(context),
                                          icon: const Icon(Icons.tune_rounded, size: 18),
                                          label: const Text('홈 편집'),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(AppState state, LogosColors c) {
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.separator, width: 1)),
      ),
      child: SafeArea(
        bottom: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Row(
              children: [
                if (MediaQuery.sizeOf(context).width < 600)
                  IconButton(
                    key: const ValueKey('home-menu-button'),
                    tooltip: '메뉴 열기',
                    onPressed: () => PushDrawer218.instance.open?.call(),
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: Icon(Icons.menu_rounded, color: c.ink),
                  ),
                const Expanded(child: LogosWordmark()),
                IconButton(
                  onPressed: state.cycleThemeMode,
                  tooltip: '테마 전환 (${state.themeMode.label})',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: Icon(
                    switch (state.themeMode) {
                      AppThemePreference.system => Icons.contrast_rounded,
                      AppThemePreference.light => Icons.light_mode_rounded,
                      AppThemePreference.dark => Icons.dark_mode_rounded,
                    },
                    color: c.ink,
                  ),
                ),
                IconButton(
                  key: const ValueKey('home-topbar-search'),
                  onPressed: () => _push(const VideoSearchScreen()),
                  tooltip: '영상 검색',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: Icon(Icons.search_rounded, color: c.ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatResumeMs(int ms) {
    final total = (ms / 1000).floor().clamp(0, 864000);
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  Widget _buildResumeShortcutCard(
    BuildContext context,
    ResumeRecord record,
    LogosColors c, {
    bool featured = true,
  }) {
    final completed = record.progress >= 0.9;
    final audio = record.audioOnly;
    final headerLabel = audio
        ? (completed ? '최근 완청한 설교' : '최근 이어듣기')
        : (completed ? '최근 다 본 설교' : '최근 이어보기');
    final actionLabel = audio
        ? (completed ? '다시 듣기' : '이어서 듣기')
        : (completed ? '다시 보기' : '이어서 보기');
    final timeLabel = record.durationMs > 0
        ? '${_formatResumeMs(record.positionMs)} / ${_formatResumeMs(record.durationMs)}'
        : _formatResumeMs(record.positionMs);
    return SanctuaryCard(
      key: const ValueKey('home-resume-shortcut-card'),
      // 5.26.218: only the most important card is featured (live first).
      tone: featured ? SanctuaryCardTone.featured : SanctuaryCardTone.standard,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              SanctuaryStatusBadge(
                label: headerLabel,
                highlighted: completed,
                icon: completed ? Icons.check_circle_rounded : Icons.history_rounded,
              ),
              Text(
                timeLabel,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.secondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            record.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: c.ink,
              height: 1.3,
            ),
          ),
          if (record.durationMs > 0) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: record.progress,
                minHeight: 5,
                backgroundColor: c.separator,
                valueColor: AlwaysStoppedAnimation<Color>(c.accent),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                key: const ValueKey('home-resume-continue'),
                onPressed: () => openPlaybackScreen(
                  context,
                  record.toVideoItem(),
                  audioOnly: record.audioOnly,
                  startAtMs: completed ? null : (record.positionMs > 0 ? record.positionMs : null),
                ),
                icon: Icon(completed ? Icons.replay_rounded : Icons.play_arrow_rounded, size: 19),
                label: Text(actionLabel),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
              ),
              if (!completed)
                OutlinedButton.icon(
                  key: const ValueKey('home-resume-restart'),
                  onPressed: () => openPlaybackScreen(
                    context,
                    record.toVideoItem(),
                    audioOnly: record.audioOnly,
                    startAtMs: 0,
                  ),
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('처음부터'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    foregroundColor: c.ink,
                    side: BorderSide(color: c.controlBorder, width: 1.25),
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCardModule(
    BuildContext context,
    AppState state,
    LogosColors c,
    HomeCardId id,
  ) {
    switch (id) {
      case HomeCardId.live:
        return _buildLiveCard(context, state, c);
      case HomeCardId.search:
        return _buildSearchCard(c);
      case HomeCardId.guide:
        return _buildGuideRow(state, c);
      case HomeCardId.news:
        return _buildNewsCard(state, c);
      case HomeCardId.newspaper:
        return _buildNewspaperCard(state, c);
      case HomeCardId.topics:
        return _buildTopicsBlock(c);
      case HomeCardId.feed:
        return _buildFeedBlock(context, state, c);
    }
  }

  VideoItem _homeLiveVideo() {
    final video = VideoItem(
      title: '연세중앙교회 실시간 방송',
      date: '',
      url: _liveStatus!.url,
      category: '생방송',
    );
    if (_relayOpen) LiveRelay.markVideo(video);
    return video;
  }

  Widget _buildLiveCard(BuildContext context, AppState state, LogosColors c) {
    final isChecking = _liveLoading && _liveStatus == null && !_liveError;
    final open = !_liveError && (_liveStatus?.open ?? false);
    final statusMsg = _liveStatus?.message ?? '';

    if (!open) {
      // Full-width waiting/checking/error card so schedules wrap cleanly without ellipsis.
      final hint = formatLiveWaitingSummary(statusMsg);
      final primaryText = isChecking
          ? '방송 상태 확인 중 · 잠시만 기다려 주세요'
          : (_liveError
              ? '방송 확인 실패 · 연결을 확인해 주세요'
              : '방송 대기 · $hint');
      final staleHint = _liveError && _liveStatus != null
          ? '직전 확인 상태: ${_liveStatus!.open ? "방송 중" : "방송 대기"}${_liveStatus!.open ? "" : " · $hint"}'
          : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SanctuaryCard(
            key: const ValueKey('home-live-waiting-bar'),
            tone: state.sortedResumeList.isEmpty
                ? SanctuaryCardTone.featured
                : SanctuaryCardTone.standard,
            borderColor: _liveError ? c.softAccentBorder : null,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SanctuaryStatusBadge(
                  label: isChecking
                      ? '확인 중'
                      : (_liveError ? '확인 실패' : '다음 방송 안내'),
                  highlighted: _liveError,
                  icon: isChecking
                      ? Icons.sync_rounded
                      : (_liveError
                          ? Icons.error_outline_rounded
                          : Icons.schedule_rounded),
                ),
                const SizedBox(height: 8),
                Text(
                  primaryText,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
                if (staleHint != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    staleHint,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: c.accent,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Tooltip(
                      message: '방송 상태 새로고침',
                      child: OutlinedButton.icon(
                        key: const ValueKey('home-live-refresh-button'),
                        onPressed: _liveLoading ? null : () => _loadLive(state),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('새로고침'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          foregroundColor: c.ink,
                          side: BorderSide(color: c.controlBorder, width: 1.15),
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(LogosButton.radius),
                          ),
                          textStyle: const TextStyle(
                            fontFamily: 'Pretendard',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    Tooltip(
                      message: '라이브 화면으로 이동',
                      child: FilledButton.tonalIcon(
                        key: const ValueKey('home-live-tab-button'),
                        onPressed: () => _push(const LiveScreen()),
                        icon: const Icon(Icons.sensors_rounded, size: 18),
                        label: const Text('방송 확인'),
                        style: FilledButton.styleFrom(
                          backgroundColor: c.buttonFill,
                          foregroundColor: c.ink,
                          side: c.buttonSide(),
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(LogosButton.radius),
                          ),
                          textStyle: const TextStyle(
                            fontFamily: 'Pretendard',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }

    return SanctuaryCard(
      tone: SanctuaryCardTone.featured,
      borderColor: open ? c.softAccentBorder : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SanctuaryStatusBadge(
                label: open ? '방송 중' : '방송 대기',
                highlighted: open,
                showDot: true,
                icon: open ? Icons.sensors_rounded : Icons.schedule_rounded,
                dotColor: open ? c.liveDot : c.tertiary,
              ),
              const Spacer(),
              IconButton(
                onPressed: () => _loadLive(state),
                tooltip: '방송 상태 새로고침',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                padding: EdgeInsets.zero,
                icon: Icon(Icons.refresh_rounded, size: 20, color: c.secondary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            open ? '지금 실시간 예배가 방송 중이에요' : statusMsg,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: c.ink,
            ),
          ),
          const SizedBox(height: 12),
          if (open) ...[
            if (state.playback.isLive && state.playback.hasSession)
              InkWell(
                onTap: () => openPlaybackScreen(
                  context,
                  _homeLiveVideo(),
                  isLive: true,
                  liveAudioSource: LiveAudioSource.church,
                ),
                borderRadius: BorderRadius.circular(LogosGeometry.subCardRadius),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(LogosGeometry.subCardRadius),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [c.posterFallbackStart, c.overlay],
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (!state.playback.audioOnly &&
                              state.playback.controller != null &&
                              state.playback.controller!.value.isInitialized)
                            FittedBox(
                              fit: BoxFit.cover,
                              clipBehavior: Clip.hardEdge,
                              child: SizedBox(
                                width: state.playback.controller!.value.size.width > 0
                                    ? state.playback.controller!.value.size.width
                                    : 1280,
                                height: state.playback.controller!.value.size.height > 0
                                    ? state.playback.controller!.value.size.height
                                    : 720,
                                child: playbackSurface(state.playback.controller!),
                              ),
                            ),
                          Positioned(
                            left: 12,
                            top: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                // 5.26.184 (L7): dark liveDot #FF5A75 + white is only 3.01:1.
                                color: Theme.of(context).brightness == Brightness.dark
                                    ? const Color(0xFFD92643)
                                    : c.liveDot,
                                borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.sensors_rounded, size: 13, color: Colors.white),
                                  SizedBox(width: 4),
                                  Text(
                                    'LIVE · 연세중앙교회',
                                    key: ValueKey('home-live-badge-text'),
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (!(!state.playback.audioOnly &&
                              state.playback.controller != null &&
                              state.playback.controller!.value.isInitialized))
                            Center(
                              child: Container(
                                width: 54,
                                height: 54,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.8),
                                    width: 1.5,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 32,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          Positioned(
                            left: 12,
                            right: 12,
                            bottom: 10,
                            child: Text(
                              _liveStatus!.message.isNotEmpty
                                  ? formatLiveWaitingSummary(_liveStatus!.message)
                                  : '탭하여 실시간 예배 시청',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                height: 1.25,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else if (_liveStatus!.message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  formatLiveWaitingSummary(_liveStatus!.message),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: c.secondary,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Tooltip(
                  message: state.playback.isLive && state.playback.hasSession
                      ? '홈 미리보기 접기'
                      : '홈에서 소리 없이 미리보기 열기',
                  child: Material(
                    color: c.surfaceMuted,
                    borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
                      onTap: () {
                        if (state.playback.isLive && state.playback.hasSession) {
                          _autoPreviewOwned = false;
                          _autoPreviewDismissed = true;
                          unawaited(state.playback.stop());
                        } else {
                          _autoPreviewDismissed = false;
                          unawaited(
                            state.playback.open(
                              _homeLiveVideo(),
                              isLive: true,
                              liveAudioSource: LiveAudioSource.church,
                              // Preview always starts muted; sound only
                              // plays after tapping '소리 켜기'.
                              startMuted: true,
                            ),
                          );
                        }
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            child: Text(
                              state.playback.isLive && state.playback.hasSession
                                  ? '미리보기 끄기'
                                  : '미리보기',
                              style: TextStyle(
                                color: c.ink,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (state.playback.isLive && state.playback.hasSession)
                  _PreviewSoundButton(
                    muted: state.playback.isMuted,
                    onTap: () => unawaited(state.playback.toggleMuted()),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final em = MediaQuery.textScalerOf(context).scale(15);
                final stack = constraints.maxWidth < 130 + 11 * em;
                final watchBtn = Tooltip(
                  message: '전체 플레이어로 실시간 방송 열기',
                  child: FilledButton.icon(
                    onPressed: () => openPlaybackScreen(
                      context,
                      _homeLiveVideo(),
                      isLive: true,
                      liveAudioSource: LiveAudioSource.church,
                    ),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('생방송 보기'),
                  ),
                );
                final listenBtn = Tooltip(
                  message: '소리만 듣기 모드로 실시간 방송 열기',
                  child: OutlinedButton.icon(
                    onPressed: () => openPlaybackScreen(
                      context,
                      _homeLiveVideo(),
                      isLive: true,
                      audioOnly: true,
                      liveAudioSource: LiveAudioSource.church,
                    ),
                    icon: const Icon(Icons.headphones_rounded, size: 18),
                    label: const Text('듣기 모드'),
                  ),
                );
                if (stack) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      watchBtn,
                      const SizedBox(height: 8),
                      listenBtn,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: watchBtn),
                    const SizedBox(width: 8),
                    listenBtn,
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
          ] else ...[
            OutlinedButton.icon(
              onPressed: () => openPlaybackScreen(
                context,
                const VideoItem(
                  title: ChurchApi.ctsLiveTitle,
                  date: '',
                  url: ChurchApi.ctsLiveUrl,
                  category: '생방송',
                ),
                isLive: true,
                liveAudioSource: LiveAudioSource.cts,
              ),
              icon: const Icon(Icons.live_tv_rounded, size: 18),
              label: const Text('CTS 기독교TV 실시간 보기'),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _buildNoticeBanner(LogosColors c) {
    final notice = _notice;
    final hasLink = notice.url.startsWith('https://');
    return Material(
      key: const ValueKey('home-notice-banner'),
      color: c.softRed,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.accent.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: hasLink
            ? () async {
                try {
                  final opened = await launchUrl(
                    Uri.parse(notice.url),
                    mode: LaunchMode.externalApplication,
                  );
                  if (!opened && mounted) {
                    ScaffoldMessenger.of(context)
                      ..clearSnackBars()
                      ..showSnackBar(
                        const SnackBar(
                          content: Text('안내 링크를 열지 못했어요. 기본 브라우저 앱을 확인해 주세요.'),
                        ),
                      );
                  }
                } catch (_) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context)
                    ..clearSnackBars()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text('안내 링크를 열지 못했어요. 기본 브라우저 앱을 확인해 주세요.'),
                      ),
                    );
                }
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              Icon(Icons.campaign_rounded, size: 20, color: c.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  notice.text,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('home-notice-dismiss'),
                tooltip: '공지 닫기',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(Icons.close_rounded, size: 20, color: c.ink),
                onPressed: () async {
                  await _noticeService.dismiss(notice.id);
                  if (mounted) {
                    setState(() => _noticeDismissedId = notice.id.isEmpty ? '__dismissed__' : notice.id);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 5.26.208: 쉬운 화면 모드 home — four large high-contrast core cards.
  Widget _buildEasyHome(LogosColors c) {
    final cards = <(Key, IconData, String, VoidCallback)>[
      (const ValueKey('easy-home-live'), Icons.sensors_rounded, '생방송', () => _push(const LiveScreen())),
      (const ValueKey('easy-home-sermons'), Icons.play_circle_fill_rounded, '설교 다시보기',
          () => _push(const SermonBrowserScreen())),
      (const ValueKey('easy-home-bible-college'), Icons.menu_book_rounded, '성경대학',
          () => _push(const BibleCollegeScreen())),
      (const ValueKey('easy-home-library'), Icons.video_library_rounded, '보관함',
          () => _push(const LibraryScreen())),
    ];
    return Column(
      key: const ValueKey('home-easy-mode'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (key, icon, label, onTap) in cards) ...[
          Material(
            key: key,
            color: c.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(LogosGeometry.cardRadius),
              side: BorderSide(color: c.ink, width: 2),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 92),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Row(
                    children: [
                      Icon(icon, size: 40, color: c.accent),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 32, color: c.ink),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }

  Widget _buildFeaturedEntries(LogosColors c) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final twoPlusOne = scale >= 1.3 || constraints.maxWidth <= 300;
        final sermons = _featuredCard(
          c,
          key: const ValueKey('home-featured-sermons'),
          icon: Icons.play_circle_fill_rounded,
          title: '설교 다시보기',
          onTap: () => _push(const SermonBrowserScreen()),
        );
        final college = _featuredCard(
          c,
          key: const ValueKey('home-featured-bible-college'),
          icon: Icons.menu_book_rounded,
          title: '성경대학',
          onTap: () => _push(const BibleCollegeScreen()),
        );
        final praise = _featuredCard(
          c,
          key: const ValueKey('home-featured-praise'),
          icon: Icons.music_note_rounded,
          title: '찬양',
          onTap: () => _push(const PraiseHubScreen()),
        );
        if (twoPlusOne) {
          return Column(
            key: const ValueKey('home-featured-2plus1'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: sermons),
                    const SizedBox(width: 8),
                    Expanded(child: college),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              praise,
            ],
          );
        }
        return IntrinsicHeight(
          key: const ValueKey('home-featured-3col'),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: sermons),
              const SizedBox(width: 8),
              Expanded(child: college),
              const SizedBox(width: 8),
              Expanded(child: praise),
            ],
          ),
        );
      },
    );
  }

  Widget _featuredCard(
    LogosColors c, {
    required Key key,
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: title,
      child: SanctuaryCard(
        key: key,
        tone: SanctuaryCardTone.tonal,
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              SanctuaryIconTile(icon: icon, size: 40),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: c.ink,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchCard(LogosColors c) {
    // Pill-shaped search entry with clear search icon, prompt, and visible label.
    return Semantics(
      button: true,
      label: '영상 검색, 설교나 찬양, 키워드로 영상 찾기',
      child: SanctuaryCard(
        key: const ValueKey('home-search-entry'),
        tone: SanctuaryCardTone.tonal,
        radius: 26,
        backgroundColor: c.surfaceMuted,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        onTap: () => _push(const VideoSearchScreen()),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: c.accent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '설교나 찬양, 키워드로 영상 찾기',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    color: c.secondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
                ),
                child: Text(
                  '검색',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.accent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGuideRow(AppState state, LogosColors c) {
    final bulletinSubtitle = _bulletinError
        ? '주보를 불러오지 못했어요. 다시 시도해 주세요.'
        : (_latestBulletin == null
            ? '최근 주보 보기'
            : ChurchGuideApi.bulletinHeading(_latestBulletin!.title));
    final bulletinCard = SanctuaryCard(
      tone: SanctuaryCardTone.tonal,
      onTap: () => _push(
        const ChurchGuideScreen(section: ChurchGuideSection.bulletins),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SanctuaryIconTile(icon: Icons.menu_book_rounded, size: 34),
          const SizedBox(height: 10),
          Row(
            children: [
              Flexible(
                child: Text(
                  '교회 주보',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                  ),
                ),
              ),
              const ChurchUpdateBadge(kind: ChurchUpdateKind.bulletin),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            bulletinSubtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: _bulletinError ? c.accent : c.secondary,
              fontWeight: _bulletinError ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          if (_bulletinError) ...[
            const SizedBox(height: 4),
            TextButton(
              key: const ValueKey('home-bulletin-retry'),
              onPressed: () => unawaited(_loadBulletins(state)),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                alignment: Alignment.centerLeft,
              ),
              child: const Text('다시 시도'),
            ),
          ],
        ],
      ),
    );
    final worshipCard = SanctuaryCard(
      tone: SanctuaryCardTone.tonal,
      onTap: () => _push(
        const ChurchGuideScreen(section: ChurchGuideSection.worship),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SanctuaryIconTile(icon: Icons.schedule_rounded, size: 34),
          const SizedBox(height: 10),
          Text(
            '예배안내',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: c.ink,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '예배 시간·장소 안내',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: c.secondary,
            ),
          ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (constraints.maxWidth < 360 && scale >= 1.5) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              bulletinCard,
              const SizedBox(height: 10),
              worshipCard,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: bulletinCard),
            const SizedBox(width: 10),
            Expanded(child: worshipCard),
          ],
        );
      },
    );
  }

  Widget _buildNewsCard(AppState state, LogosColors c) {
    final first = _recentNews.isEmpty ? null : _recentNews.first;
    return SanctuaryCard(
      tone: SanctuaryCardTone.tonal,
      onTap: () => _push(
        ChurchGuideScreen(
          section: ChurchGuideSection.news,
          initialEntry: first,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.start,
            spacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SanctuaryIconTile(icon: Icons.campaign_rounded, size: 32),
                  const SizedBox(width: 10),
                  Text(
                    '교우소식',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                  const ChurchUpdateBadge(kind: ChurchUpdateKind.news),
                ],
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => _push(
                  const ChurchGuideScreen(section: ChurchGuideSection.news),
                ),
                child: const Text('전체 보기'),
              ),
            ],
          ),
          if (_newsError) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '교우소식을 불러오지 못했어요. 다시 시도해 주세요.',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.accent,
                  ),
                ),
                TextButton(
                  key: const ValueKey('home-news-retry'),
                  onPressed: () => unawaited(_loadNews(state)),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('다시 시도'),
                ),
              ],
            ),
          ],
          if (first != null) ...[
            const SizedBox(height: 6),
            Text(
              ChurchGuideApi.newsDisplayTitle(first.title),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: c.ink,
              ),
            ),
            if (_newsExcerpt.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _newsExcerpt,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, height: 1.4, color: c.secondary),
              ),
            ],
            if (first.date.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                first.date,
                style: TextStyle(fontSize: 12, color: c.tertiary),
              ),
            ],
            if (_recentNews.length > 1) ...[
              for (final extra in _recentNews.skip(1)) ...[
                Divider(height: 16, color: c.separator),
                InkWell(
                  onTap: () => _push(
                    ChurchGuideScreen(
                      section: ChurchGuideSection.news,
                      initialEntry: extra,
                    ),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        SanctuaryStatusBadge(
                          label: switch (ChurchGuideApi.newsListTopic(extra.title)) {
                            NewsTopic.condolence => '조의',
                            NewsTopic.wedding => '결혼',
                            NewsTopic.birth => '출산',
                            NewsTopic.business => '개업',
                            NewsTopic.other => '소식',
                          },
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ChurchGuideApi.newsDisplayTitle(extra.title),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                      ),
                        Icon(Icons.chevron_right_rounded, size: 18, color: c.tertiary),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '최신 교우소식을 확인해 보세요.',
                style: TextStyle(fontSize: 13, color: c.secondary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildNewspaperCard(AppState state, LogosColors c) {
    final first = _recentNewspaper.isEmpty ? null : _recentNewspaper.first;
    final second = _recentNewspaper.length > 1 ? _recentNewspaper[1] : null;
    return SanctuaryCard(
      tone: SanctuaryCardTone.tonal,
      onTap: () => _push(
        ChurchGuideScreen(
          section: ChurchGuideSection.newspaper,
          initialEntry: first,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.start,
            spacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SanctuaryIconTile(icon: Icons.newspaper_rounded, size: 32),
                  const SizedBox(width: 10),
                  Text(
                    '연세뉴스',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                ],
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => _push(
                  const ChurchGuideScreen(
                    section: ChurchGuideSection.newspaper,
                  ),
                ),
                child: const Text('전체 보기'),
              ),
            ],
          ),
          if (_newspaperError) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '연세뉴스를 불러오지 못했어요. 다시 시도해 주세요.',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.accent,
                  ),
                ),
                TextButton(
                  key: const ValueKey('home-newspaper-retry'),
                  onPressed: () => unawaited(_loadNewspaper(state)),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('다시 시도'),
                ),
              ],
            ),
          ],
          if (first != null) ...[
            const SizedBox(height: 6),
            Text(
              ChurchGuideApi.newsDisplayTitle(first.title),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: c.ink,
              ),
            ),
            if (_newspaperExcerpt.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _newspaperExcerpt,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, height: 1.4, color: c.secondary),
              ),
            ],
            if (second != null) ...[
              Divider(height: 18, color: c.separator),
              InkWell(
                onTap: () => _push(
                  ChurchGuideScreen(
                    section: ChurchGuideSection.newspaper,
                    initialEntry: second,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        ChurchGuideApi.newsDisplayTitle(second.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: c.tertiary,
                    ),
                  ],
                ),
              ),
            ],
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '교회 행사·간증·설교 기사를 모아 봅니다.',
                style: TextStyle(fontSize: 13, color: c.secondary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTopicsBlock(LogosColors c) {
    final previewTopics = SermonTopics.labels.take(10).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SanctuarySectionHeader(
          title: '주제별 말씀',
          compact: true,
          actionLabel: '전체 보기',
          onAction: () => _push(const SermonBrowserScreen()),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: SnapChipRow(
          builder: (context, snapController, snapPhysics) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            controller: snapController,
            physics: snapPhysics,
            child: Row(
              children: [
                for (var idx = 0; idx < previewTopics.length; idx++) ...[
                  if (idx > 0) const SizedBox(width: 8),
                  SanctuaryFilterChip(
                    label: previewTopics[idx],
                    selected: false,
                    onTap: () => _push(
                      SermonBrowserScreen(initialTopic: previewTopics[idx]),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        ),
      ],
    );
  }

  Widget _buildFeedBlock(BuildContext context, AppState state, LogosColors c) {
    if (_loadingFeed && _feed.sections.isEmpty) {
      // 5.26.186: skeleton cards while the first feed load is in flight.
      return const SanctuaryVideoListSkeleton(count: 3);
    }
    if (_loadingFeed) {
      return const SanctuaryCard(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 22),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (_feedError != null && _feed.sections.isEmpty) {
      return SanctuaryCard(
        child: Column(
          children: [
            Text(_feedError!, style: TextStyle(color: c.secondary)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => _loadFeed(state),
              child: const Text('영상 목록 다시 불러오기'),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final wide = constraints.maxWidth >= 600;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_feedError != null) ...[
              SanctuaryCard(
                key: const ValueKey('home-feed-stale-error'),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _feedError!,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.accent),
                    ),
                    TextButton(
                      onPressed: () => _loadFeed(state),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('다시 불러오기'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_feed.bannerImageUrl.isNotEmpty) ...[
              SanctuaryCard(
                padding: EdgeInsets.zero,
                onTap: _feed.bannerStreamUrl.isEmpty
                    ? null
                    : () => openPlaybackScreen(
                          context,
                          VideoItem(
                            title: _feed.bannerTitle.isEmpty ? '추천 예배' : _feed.bannerTitle,
                            date: '',
                            url: _feed.bannerStreamUrl,
                            thumbnail: _feed.bannerImageUrl,
                          ),
                        ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(LogosGeometry.cardRadius),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 150, maxHeight: 260),
                        child: ColoredBox(
                          color: c.surfaceMuted,
                          child: Image.network(
                            _feed.bannerImageUrl,
                            width: double.infinity,
                            cacheWidth: 960,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => ColoredBox(color: c.surfaceMuted),
                          ),
                        ),
                      ),
                    ),
                    if (_feed.bannerTitle.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          _feed.bannerTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            for (final section in _feed.sections) ...[
              SanctuarySectionHeader(
                // Keep terminology unified with featured card & browser header.
                title: section.key == 'B139' && section.title.trim() == '예배'
                    ? '설교 다시보기'
                    : section.title,
                actionLabel: '더보기',
                onAction: () {
                  if (section.key == 'B139') {
                    _push(const SermonBrowserScreen());
                  } else if (section.key == 'R000') {
                    _push(
                      CategoryBrowserScreen(
                        title: section.title,
                        categoryKey: 'R000',
                        isReplay: true,
                      ),
                    );
                  } else {
                    _push(
                      CategoryBrowserScreen(
                        title: section.title,
                        categoryKey: section.key,
                      ),
                    );
                  }
                },
              ),
              if (wide)
                Builder(
                  builder: (_) {
                    final cols = constraints.maxWidth >= 1000 ? 3 : 2;
                    final shown = cols == 3
                        ? section.videos.take(6).length
                        : section.videos.take(4).length;
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: shown,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        mainAxisExtent: () {
                          final textScale =
                              (MediaQuery.textScalerOf(ctx).scale(14) / 14).clamp(1.0, 2.0);
                          final cardWidth = (constraints.maxWidth - 12 * (cols - 1)) / cols;
                          final infoHeight = (28 + 52 * textScale).ceilToDouble();
                          return cardWidth * 9 / 16 + infoHeight;
                        }(),
                      ),
                      itemBuilder: (_, i) {
                        final video = section.videos[i];
                        return StaggerIn(group: 'home-feed', index: i, child: VideoPosterCard(
                          video: video,
                          compact: true,
                          actionsOnThumbnail: true,
                          thumbnailActionsAtBottom: true,
                          resume: state.resumeFor(video),
                          onPlay: () => openPlaybackScreen(context, video, playlist: section.videos),
                          // 5.26.184 (L8): wide grid cards get the same 듣기 모드 + 저장 as list cards.
                          onListen: () => openPlaybackScreen(
                            context,
                            video,
                            audioOnly: true,
                            playlist: section.videos,
                          ),
                          onDownloadVideo: () => queueDirectDownload(context, video, audio: false),
                          onDownloadAudio: () => queueDirectDownload(context, video, audio: true),
                          onAddToPlaylist: () => showAddToPlaylistSheet(context, video),
                        ));
                      },
                    );
                  },
                )
              else
                ...section.videos.take(5).map(
                      (video) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: VideoPosterCard(
                          video: video,
                          actionsOnThumbnail: true,
                          thumbnailActionsAtBottom: true,
                          resume: state.resumeFor(video),
                          onPlay: () => openPlaybackScreen(context, video, playlist: section.videos),
                          onListen: () => openPlaybackScreen(
                            context,
                            video,
                            audioOnly: true,
                            playlist: section.videos,
                          ),
                          onDownloadVideo: () => queueDirectDownload(context, video, audio: false),
                          onDownloadAudio: () => queueDirectDownload(context, video, audio: true),
                          onAddToPlaylist: () => showAddToPlaylistSheet(context, video),
                        ),
                      ),
                    ),
            ],
            ChurchYoutubeSection(
              churchVideos: [
                for (final section in _feed.sections) ...section.videos,
              ],
            ),
          ],
        );
      },
    );
  }
}


/// Bottom-right sound toggle shown on the home live preview card.
class _PreviewSoundButton extends StatelessWidget {
  const _PreviewSoundButton({required this.muted, required this.onTap});

  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = muted ? '소리 켜기' : '음소거';
    final radius = BorderRadius.circular(LogosGeometry.pillRadius);
    final c = context.logos;
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Material(
          color: c.surfaceMuted,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                      size: 18,
                      color: c.ink,
                    ),
                    const SizedBox(width: 4),
                    ExcludeSemantics(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: c.ink,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
