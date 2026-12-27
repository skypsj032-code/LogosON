import 'capture_history.dart';
import 'live_alarm.dart';
import 'notebook_lm_screen.dart';
import 'playlists_screen.dart';
import '../services/catalog_cache_service.dart';
import '../widgets/whats_new_dialog.dart';
import 'settings_screen.dart';
import 'api_key_wizard_screen.dart';
import 'bible_college_quiz_screen.dart';
import 'stt_settings_screen.dart';
import 'transcript_search_screen.dart';
import 'dart:async';

import 'app_update_screen.dart';
import 'bug_report_screen.dart';
import 'local_short_stt_sheet.dart';
import '../services/app_updater.dart';
import '../services/easy_mode.dart';
import '../services/network_guard.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/tab_scroll_to_top.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import '../services/church_update_alerts.dart';
import '../widgets/church_update_badge.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/confirm_dialog.dart';
import 'bible_college_screen.dart';
import 'category_browser_screen.dart';
import 'church_guide_screen.dart';
import 'home_screen.dart';
import 'sermon_browser_screen.dart';
import 'bible_sermon_finder_screen.dart';
import 'timestamp_notes_screen.dart';
import 'video_search_screen.dart';
import 'ybs_browser_screen.dart';

class MoreScreen extends StatefulWidget {
  const MoreScreen({super.key});

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends State<MoreScreen> {
  final ScrollController _tabScrollController = ScrollController();
  TabScrollToTop? _tabScrollBus;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bus = TabScrollToTop.maybeOf(context);
    if (identical(bus, _tabScrollBus)) return;
    _tabScrollBus?.removeListener(_onTabRetap);
    _tabScrollBus = bus;
    _tabScrollBus?.addListener(_onTabRetap);
  }

  void _onTabRetap() {
    if (_tabScrollBus?.tab != 3) return;
    if (animateScrollToTop(_tabScrollController)) {
      unawaited(HapticFeedback.selectionClick());
    }
  }

  @override
  void dispose() {
    _tabScrollBus?.removeListener(_onTabRetap);
    _tabScrollController.dispose();
    super.dispose();
  }

  void _push(BuildContext context, Widget page) {
    Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;

    return Column(
      children: [
        const SanctuaryHeader(title: '더보기'),
        Expanded(
          child: ListView(
            controller: _tabScrollController,
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SanctuarySectionHeader(title: '재생 및 저장', compact: true),
                      SanctuaryMenuGroup(children: [
                        if (state.capabilities.sdkInt >= 24) ...[
                          SanctuaryMenuRow(
                            icon: Icons.settings_rounded,
                            title: '플레이어·녹음·다운로드 설정',
                            onTap: () => _push(context, const SettingsScreen()),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.history_rounded,
                            title: '녹음·녹화 기록',
                            onTap: () => _push(context, const CaptureHistory()),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.alarm_rounded,
                            title: '녹화·재생 예약 관리',
                            onTap: () => _push(
                              context,
                              ScheduleList(live: state.capabilities.sdkInt >= 29),
                            ),
                          ),
                        ],
                        SanctuaryMenuRow(
                          icon: Icons.playlist_play_rounded,
                          title: '재생목록',
                          subtitle: '${state.userPlaylists.length}개',
                          onTap: () => _push(context, const PlaylistsScreen()),
                        ),
                        SanctuaryMenuRow(
                          icon: Icons.record_voice_over_rounded,
                          title: '음성 받아쓰기 · 설교 요약',
                          subtitle: '한국어 받아쓰기 · 키 설정',
                          onTap: () => _push(context, const SttSettingsScreen()),
                        ),
                        SanctuaryMenuRow(
                          icon: Icons.auto_stories_rounded,
                          title: 'NotebookLM으로 보내기',
                          onTap: () => _push(context, const NotebookLmScreen()),
                        ),
                      ]),
                      const SizedBox(height: 16),
                      const SanctuarySectionHeader(title: '교회 안내', compact: true),
                      SanctuaryMenuGroup(
                        children: [
                          SanctuaryMenuRow(
                            icon: Icons.menu_book_rounded,
                            title: '교회 주보',
                            trailing: const ChurchUpdateMenuTrailing(
                              kind: ChurchUpdateKind.bulletin,
                            ),
                            onTap: () => _push(
                              context,
                              const ChurchGuideScreen(
                                section: ChurchGuideSection.bulletins,
                              ),
                            ),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.campaign_rounded,
                            title: '교우소식',
                            trailing: const ChurchUpdateMenuTrailing(
                              kind: ChurchUpdateKind.news,
                            ),
                            onTap: () => _push(
                              context,
                              const ChurchGuideScreen(
                                section: ChurchGuideSection.news,
                              ),
                            ),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.schedule_rounded,
                            title: '예배안내',
                            onTap: () => _push(
                              context,
                              const ChurchGuideScreen(
                                section: ChurchGuideSection.worship,
                              ),
                            ),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.newspaper_rounded,
                            title: '연세뉴스',
                            onTap: () => _push(
                              context,
                              const ChurchGuideScreen(
                                section: ChurchGuideSection.newspaper,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SanctuarySectionHeader(title: '영상', compact: true),
                      SanctuaryMenuGroup(
                        children: [
                          SanctuaryMenuRow(
                            icon: Icons.search_rounded,
                            title: '영상 검색',
                            onTap: () => _push(context, const VideoSearchScreen()),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.play_circle_outline_rounded,
                            title: '설교 다시보기',
                            onTap: () => _push(context, const SermonBrowserScreen()),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.menu_book_rounded,
                            title: '성경대학',
                            subtitle: '성경 공부 · 강좌',
                            onTap: () => _push(context, const BibleCollegeScreen()),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.music_note_rounded,
                            title: '찬양',
                            onTap: () => _push(
                              context,
                              const CategoryBrowserScreen(
                                title: '찬양',
                                categoryKey: 'B140',
                              ),
                            ),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.headphones_rounded,
                            title: '기도음악',
                            onTap: () => _push(
                              context,
                              const CategoryBrowserScreen(
                                title: '기도음악',
                                categoryKey: 'P000',
                              ),
                            ),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.replay_rounded,
                            title: '다시보기',
                            onTap: () => _push(
                              context,
                              const CategoryBrowserScreen(
                                title: '다시보기',
                                categoryKey: 'R000',
                                isReplay: true,
                              ),
                            ),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.video_library_rounded,
                            title: 'YBSTV 세부 분류',
                            onTap: () => _push(context, const YbsBrowserScreen()),
                          ),
                        ],
                      ),
                      const SanctuarySectionHeader(title: '화면 · 설정', compact: true),
                      SanctuaryCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '화면 테마',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: c.ink,
                              ),
                            ),
                            const SizedBox(height: 10),
                            SanctuarySegmentBar<AppThemePreference>(
                              options: AppThemePreference.values
                                  .map(
                                    (m) => SanctuarySegmentOption(
                                      value: m,
                                      label: m.label,
                                    ),
                                  )
                                  .toList(growable: false),
                              selected: state.themeMode,
                              onChanged: state.setThemeMode,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      SanctuaryMenuGroup(
                        children: [
                          SanctuaryMenuRow(
                            icon: Icons.tune_rounded,
                            title: '홈 화면 카드 구성',
                            onTap: () => showHomeLayoutEditor(context),
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.history_toggle_off_rounded,
                            title: '최근 검색어 지우기',
                            subtitle: '${state.recentSearches.length}개 저장됨',
                            onTap: () async {
                              final ok = await confirmDelete(
                                context,
                                title: '최근 검색어를 모두 지울까요?',
                                confirmLabel: '지우기',
                                confirmKey: const ValueKey('clear-searches-confirm'),
                              );
                              if (!ok || !context.mounted) return;
                              await state.clearSearches();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
                                  const SnackBar(
                                    content: Text('최근 검색어를 모두 지웠어요.'),
                                  ),
                                );
                              }
                            },
                          ),
                          SanctuaryMenuRow(
                            icon: Icons.delete_sweep_outlined,
                            title: '기록 지우기',
                            subtitle: '${state.sortedResumeList.length}개 저장됨',
                            onTap: () async {
                              final ok = await confirmDelete(
                                context,
                                title: '이어보기 기록을 모두 지울까요?',
                                confirmLabel: '지우기',
                                confirmKey: const ValueKey('clear-resume-confirm'),
                              );
                              if (!ok || !context.mounted) return;
                              await state.clearResumeHistory();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
                                  const SnackBar(
                                    content: Text('이어보기 기록을 모두 지웠어요.'),
                                  ),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                      const SanctuarySectionHeader(title: '설교 복습 · AI', compact: true),
                      SanctuaryMenuGroup(children: [
                          SanctuaryMenuRow(
                          key: const ValueKey('more-bible-66'),
                          icon: Icons.auto_stories_rounded,
                          title: '성경 66권 설교 찾기',
                          subtitle: '구약 39권 · 신약 27권에서 책별로 찾기',
                          onTap: () => _push(context, const BibleSermonFinderScreen()),
                        ),
                        SanctuaryMenuRow(
                          key: const ValueKey('more-timestamp-notes'),
                          icon: Icons.add_location_alt_outlined,
                          title: '타임스탬프 메모',
                          subtitle: '재생 시점에 남긴 메모 모아 보기',
                          onTap: () => _push(context, const TimestampNotesScreen()),
                        ),
                        SanctuaryMenuRow(
                          key: const ValueKey('more-transcript-search'),
                          icon: Icons.manage_search_rounded,
                          title: '설교 원고 통합 검색',
                          subtitle: '저장된 받아쓰기 · 복습 노트 찾기',
                          onTap: () => _push(context, const TranscriptSearchScreen()),
                        ),
                        SanctuaryMenuRow(
                          key: const ValueKey('more-bible-quiz'),
                          icon: Icons.quiz_rounded,
                          title: '성경대학 요약 · 복습 퀴즈',
                          subtitle: '강의 필기로 요약과 5문항 퀴즈',
                          onTap: () => _push(context, const BibleCollegeQuizPickerScreen()),
                        ),
                        SanctuaryMenuRow(
                          key: const ValueKey('more-api-key-wizard'),
                          icon: Icons.key_rounded,
                          title: '30초 API 키 연동',
                          subtitle: '무료 키 받기 · 자동 감지 · 연결 테스트',
                          onTap: () => _push(context, const ApiKeyWizardScreen()),
                        ),
                      ]),
                      const SanctuarySectionHeader(title: '화면 · 편의', compact: true),
                      const _ConvenienceSettings208(),
                      const SizedBox(height: 16),
                      const SanctuarySectionHeader(title: '앱 정보', compact: true),
                      SanctuaryMenuGroup(
                        children: [
                          SanctuaryMenuRow(
                          key: const ValueKey('more-whats-new'),
                          icon: Icons.new_releases_outlined,
                          title: '업데이트 사항 보기',
                          subtitle: '로고스온 $kCurrentReleaseVersion 변경 내용',
                          onTap: () => showWhatsNewDialog(context),
                        ),
                          SanctuaryMenuRow(
                            key: const ValueKey('more-update-history'),
                            icon: Icons.history_edu_outlined,
                            title: '업데이트 기록(버전별 달라진 점)',
                            subtitle: '버전마다 무엇이 달라졌는지 다시 볼 수 있어요',
                            onTap: () => showUpdateHistoryDialog(context),
                          ),
                          const _ArchiveCacheRow(),
                          const _UpdateCheckRow208(),
                          SanctuaryMenuRow(
                            icon: Icons.verified_outlined,
                            title: '로고스온 통합 앱',
                            subtitle: state.appVersion.isNotEmpty
                                ? '버전 ${state.appVersion}'
                                : '로고스온',
                          ),
                          const SanctuaryMenuRow(
                            key: ValueKey('unofficial-app-notice'),
                            icon: Icons.info_outline_rounded,
                            title: '비공식 편의 앱 안내',
                            subtitle:
                                '본 앱은 개인이 제작한 비공식 편의 앱이며, 연세중앙교회 공식 앱이 아닙니다.',
                          ),
                          SanctuaryMenuRow(
                            key: const ValueKey('privacy-policy-row'),
                            icon: Icons.privacy_tip_outlined,
                            title: '개인정보처리방침',
                            subtitle: '앱이 다루는 정보와 권한 안내 보기',
                            onTap: () async {
                              final uri = Uri.parse(
                                'https://skypsj032-code.github.io/LogosON/privacy-policy.html',
                              );
                              var opened = false;
                              try {
                                opened = await launchUrl(
                                  uri,
                                  mode: LaunchMode.externalApplication,
                                );
                              } on Exception {
                                opened = false;
                              }
                              if (!opened && context.mounted) {
                                ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
                                  const SnackBar(
                                    content: Text('개인정보처리방침 페이지를 열 수 없어요.'),
                                  ),
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 5.26.199: 더보기 status for the automatically cached 예배 다시보기 archive.
class _ArchiveCacheRow extends StatefulWidget {
  const _ArchiveCacheRow();

  @override
  State<_ArchiveCacheRow> createState() => _ArchiveCacheRowState();
}

class _ArchiveCacheRowState extends State<_ArchiveCacheRow> {
  CatalogCacheStats? _stats;

  @override
  void initState() {
    super.initState();
    SermonArchiveDiskCache.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    SermonArchiveDiskCache.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final stats = await SermonArchiveDiskCache.stats();
    if (mounted) setState(() => _stats = stats);
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    final cached = stats != null && stats.count > 0;
    return SanctuaryMenuRow(
      key: const ValueKey('more-archive-cache'),
      icon: Icons.offline_pin_outlined,
      title: '설교 목록 캐시',
      subtitle: cached
          ? '전체 목록 캐시됨 · ${CatalogCacheStats.formatCount(stats.count)}편 (${stats.megabytes} MB)'
          : '설교 다시보기를 열면 전체 목록을 자동으로 저장해요',
      onTap: cached
          ? () async {
              await SermonArchiveDiskCache.clear();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context)
                ..clearSnackBars()
                ..showSnackBar(const SnackBar(content: Text('저장한 설교 목록 캐시를 지웠어요.')));
            }
          : null,
    );
  }
}


/// 5.26.208: 쉬운 화면 모드 · 모바일 데이터 안내 · 짧은 받아쓰기 · 오류 제보.
class _ConvenienceSettings208 extends StatefulWidget {
  const _ConvenienceSettings208();

  @override
  State<_ConvenienceSettings208> createState() => _ConvenienceSettings208State();
}

class _ConvenienceSettings208State extends State<_ConvenienceSettings208> {
  bool _warnCellular = true;

  @override
  void initState() {
    super.initState();
    unawaited(NetworkGuard.instance.warnOnCellular().then((v) {
      if (mounted) setState(() => _warnCellular = v);
    }));
  }

  void _push(Widget page) {
    Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return SanctuaryMenuGroup(children: [
      ValueListenableBuilder<bool>(
        valueListenable: EasyModeSettings.enabled,
        builder: (context, easy, _) => SwitchListTile.adaptive(
          key: const ValueKey('more-easy-mode'),
          secondary: const Icon(Icons.accessibility_new_rounded),
          title: const Text('쉬운 화면 모드'),
          subtitle: const Text('글자를 크게, 홈은 큰 버튼 4개로 보여 줘요.'),
          value: easy,
          onChanged: (v) => unawaited(EasyModeSettings.set(v)),
        ),
      ),
      SwitchListTile.adaptive(
        key: const ValueKey('more-warn-cellular'),
        secondary: const Icon(Icons.signal_cellular_alt_rounded),
        title: const Text('모바일 데이터 사용 전 확인'),
        subtitle: const Text('Wi-Fi가 아닐 때 재생·저장 전에 한 번 물어봐요.'),
        value: _warnCellular,
        onChanged: (v) async {
          setState(() => _warnCellular = v);
          await NetworkGuard.instance.setWarnOnCellular(v);
        },
      ),
      SanctuaryMenuRow(
        key: const ValueKey('more-local-short-stt'),
        icon: Icons.mic_none_rounded,
        title: '짧은 기도·메모 받아쓰기 (무료·기기 내장)',
        subtitle: 'API 키 없이 1~3분 받아쓰기',
        onTap: () => showLocalShortSttSheet(context),
      ),
      SanctuaryMenuRow(
        key: const ValueKey('more-bug-report'),
        icon: Icons.feedback_outlined,
        title: '오류 제보',
        subtitle: '흔들어 제보 설정 · 익명 기기 정보만 담겨요',
        onTap: () => _push(const BugReportScreen()),
      ),
    ]);
  }
}

/// 5.26.208: in-app update check, Direct flavor only (hidden on Play Store).
class _UpdateCheckRow208 extends StatefulWidget {
  const _UpdateCheckRow208();

  @override
  State<_UpdateCheckRow208> createState() => _UpdateCheckRow208State();
}

class _UpdateCheckRow208State extends State<_UpdateCheckRow208> {
  bool _direct = false;

  @override
  void initState() {
    super.initState();
    unawaited(const UpdaterNative().distribution().then((d) {
      if (mounted) setState(() => _direct = updaterAllowedForDistribution(d));
    }));
  }

  @override
  Widget build(BuildContext context) {
    if (!_direct) return const SizedBox.shrink();
    return SanctuaryMenuRow(
      key: const ValueKey('more-update-check'),
      icon: Icons.system_update_alt_rounded,
      title: '업데이트 확인',
      subtitle: '새 버전이 있으면 앱 안에서 바로 설치해요',
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const AppUpdateScreen()),
      ),
    );
  }
}
