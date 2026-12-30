import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_state.dart';
import '../services/app_updater.dart';
import '../services/church_update_alerts.dart';
import '../services/tab_scroll_to_top.dart';
import '../theme/logos_tokens.dart';
import '../widgets/church_update_badge.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/tab_swipe_navigation.dart';
import '../widgets/whats_new_dialog.dart';
import 'app_update_screen.dart';
import 'bible_college_quiz_screen.dart';
import 'bible_college_screen.dart';
import 'bible_sermon_finder_screen.dart';
import 'bug_report_screen.dart';
import 'category_browser_screen.dart';
import 'church_guide_screen.dart';
import 'local_short_stt_sheet.dart';
import 'notebook_lm_screen.dart';
import 'praise_hub_screen.dart';
import 'sermon_browser_screen.dart';
import 'settings_screen.dart';
import 'stt_settings_screen.dart';
import 'timestamp_notes_screen.dart';
import 'transcript_search_screen.dart';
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

  void _showReviewHubSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('more-review-hub-sheet'),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LogosSheetDragHandle(),
              const SanctuarySectionHeader(title: '설교 받아쓰기 · 요약', compact: true),
              SanctuaryMenuGroup(
                children: [
                  SanctuaryMenuRow(
                    key: const ValueKey('more-stt-settings'),
                    icon: Icons.record_voice_over_rounded,
                    title: '음성 받아쓰기 · 설교 요약',
                    subtitle: '한국어 받아쓰기 · API 키 설정',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(context, const SttSettingsScreen());
                    },
                  ),
                  SanctuaryMenuRow(
                    key: const ValueKey('more-local-short-stt'),
                    icon: Icons.mic_none_rounded,
                    title: '짧은 기도·메모 받아쓰기',
                    subtitle: '무료 · 기기 내장 · API 키 없이 1~3분',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      showLocalShortSttSheet(context);
                    },
                  ),
                  SanctuaryMenuRow(
                    key: const ValueKey('more-notebook-lm'),
                    icon: Icons.auto_stories_rounded,
                    title: 'NotebookLM으로 보내기',
                    subtitle: '설교 원고를 학습 노트로 정리',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(context, const NotebookLmScreen());
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSermonFindSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('more-find-hub-sheet'),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LogosSheetDragHandle(),
              const SanctuarySectionHeader(title: '설교 찾기', compact: true),
              SanctuaryMenuGroup(
                children: [
                  SanctuaryMenuRow(
                    key: const ValueKey('more-bible-66'),
                    icon: Icons.auto_stories_rounded,
                    title: '성경 66권 설교 찾기',
                    subtitle: '구약 39권 · 신약 27권에서 책별로 찾기',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(context, const BibleSermonFinderScreen());
                    },
                  ),
                  SanctuaryMenuRow(
                    key: const ValueKey('more-transcript-search'),
                    icon: Icons.manage_search_rounded,
                    title: '설교 원고 통합 검색',
                    subtitle: '저장된 받아쓰기 · 복습 노트 찾기',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(context, const TranscriptSearchScreen());
                    },
                  ),
                  SanctuaryMenuRow(
                    key: const ValueKey('more-timestamp-notes'),
                    icon: Icons.add_location_alt_outlined,
                    title: '타임스탬프 메모',
                    subtitle: '재생 시점에 남긴 메모 모아 보기',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(context, const TimestampNotesScreen());
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showVideoCategoriesSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('more-video-categories-sheet'),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LogosSheetDragHandle(),
              const SanctuarySectionHeader(title: '전체 영상 분류', compact: true),
              SanctuaryMenuGroup(
                children: [
                  SanctuaryMenuRow(
                    icon: Icons.search_rounded,
                    title: '영상 검색',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(context, const VideoSearchScreen());
                    },
                  ),
                  SanctuaryMenuRow(
                    icon: Icons.play_circle_outline_rounded,
                    title: '설교 다시보기',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(context, const SermonBrowserScreen());
                    },
                  ),
                  SanctuaryMenuRow(
                    icon: Icons.menu_book_rounded,
                    title: '성경대학',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(context, const BibleCollegeScreen());
                    },
                  ),
                  SanctuaryMenuRow(
                    icon: Icons.music_note_rounded,
                    title: '찬양',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(context, const PraiseHubScreen());
                    },
                  ),
                  SanctuaryMenuRow(
                    icon: Icons.headphones_rounded,
                    title: '기도음악',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(
                        context,
                        const CategoryBrowserScreen(
                          title: '기도음악',
                          categoryKey: 'P000',
                        ),
                      );
                    },
                  ),
                  SanctuaryMenuRow(
                    icon: Icons.replay_rounded,
                    title: '다시보기',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(
                        context,
                        const CategoryBrowserScreen(
                          title: '다시보기',
                          categoryKey: 'R000',
                          isReplay: true,
                        ),
                      );
                    },
                  ),
                  SanctuaryMenuRow(
                    icon: Icons.video_library_rounded,
                    title: 'YBSTV 세부 분류',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      _push(context, const YbsBrowserScreen());
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAppInfoSheet(BuildContext context, AppState state) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('more-app-info-sheet'),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LogosSheetDragHandle(),
              const SanctuarySectionHeader(title: '앱 정보', compact: true),
              SanctuaryMenuGroup(
                children: [
                  SanctuaryMenuRow(
                    key: const ValueKey('more-whats-new'),
                    icon: Icons.new_releases_outlined,
                    title: '업데이트 사항 보기',
                    subtitle: '로고스온 $kCurrentReleaseVersion 변경 내용',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      showWhatsNewDialog(context);
                    },
                  ),
                  SanctuaryMenuRow(
                    key: const ValueKey('more-update-history'),
                    icon: Icons.history_edu_outlined,
                    title: '업데이트 기록',
                    subtitle: '버전별 달라진 점을 다시 볼 수 있어요',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      showUpdateHistoryDialog(context);
                    },
                  ),
                  const _UpdateCheckRow208(),
                  SanctuaryMenuRow(
                    icon: Icons.verified_outlined,
                    title: '로고스온 통합 앱',
                    subtitle: state.appVersion.isNotEmpty
                        ? '버전 ${state.appVersion}'
                        : '버전 $kCurrentReleaseVersion',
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
                      final ok = await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context)
                          ..clearSnackBars()
                          ..showSnackBar(
                            const SnackBar(
                              content: Text('브라우저에서 개인정보처리방침을 열지 못했어요.'),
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
    );
  }

  Widget _churchTile(
    BuildContext context,
    LogosColors c, {
    required IconData icon,
    required String title,
    required ChurchGuideSection section,
    ChurchUpdateKind? badgeKind,
  }) {
    return SanctuaryCard(
      tone: SanctuaryCardTone.tonal,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: () => _push(context, ChurchGuideScreen(section: section)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: [
            SanctuaryIconTile(icon: icon, size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: c.ink,
                ),
              ),
            ),
            if (badgeKind != null)
              ChurchUpdateMenuTrailing(kind: badgeKind)
            else
              Icon(Icons.chevron_right_rounded, size: 18, color: c.tertiary),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;

    return HeaderCollapse(
      child: Column(
      children: [
        const SanctuaryHeader(title: '더보기', collapsible: true),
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
                      // Block 1: 교회 안내 (2x2 tiles, stacks cleanly on narrow large-text screens)
                      const SanctuarySectionHeader(
                        key: ValueKey('more-block-church'),
                        title: '교회 안내',
                        compact: true,
                      ),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                          final bulletins = _churchTile(
                            context,
                            c,
                            icon: Icons.menu_book_rounded,
                            title: '교회 주보',
                            section: ChurchGuideSection.bulletins,
                            badgeKind: ChurchUpdateKind.bulletin,
                          );
                          final news = _churchTile(
                            context,
                            c,
                            icon: Icons.campaign_rounded,
                            title: '교우소식',
                            section: ChurchGuideSection.news,
                            badgeKind: ChurchUpdateKind.news,
                          );
                          final worship = _churchTile(
                            context,
                            c,
                            icon: Icons.schedule_rounded,
                            title: '예배안내',
                            section: ChurchGuideSection.worship,
                          );
                          final newspaper = _churchTile(
                            context,
                            c,
                            icon: Icons.article_rounded,
                            title: '연세뉴스',
                            section: ChurchGuideSection.newspaper,
                          );
                          if (constraints.maxWidth < 360 && scale >= 1.5) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                bulletins,
                                const SizedBox(height: 8),
                                news,
                                const SizedBox(height: 8),
                                worship,
                                const SizedBox(height: 8),
                                newspaper,
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: bulletins),
                                  const SizedBox(width: 8),
                                  Expanded(child: news),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(child: worship),
                                  const SizedBox(width: 8),
                                  Expanded(child: newspaper),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),

                      // Block 2: 설교 복습
                      const SanctuarySectionHeader(
                        key: ValueKey('more-block-review'),
                        title: '설교 복습',
                        compact: true,
                      ),
                      SanctuaryMenuGroup(
                        children: [
                          SanctuaryMenuRow(
                            key: const ValueKey('more-sermon-stt-hub'),
                            icon: Icons.record_voice_over_rounded,
                            title: '설교 받아쓰기 · 요약',
                            subtitle: '음성 받아쓰기 · 짧은 메모 · NotebookLM',
                            onTap: () => _showReviewHubSheet(context),
                          ),
                          SanctuaryMenuRow(
                            key: const ValueKey('more-sermon-find-hub'),
                            icon: Icons.manage_search_rounded,
                            title: '설교 찾기',
                            subtitle: '성경 66권 · 원고 통합 검색 · 타임스탬프 메모',
                            onTap: () => _showSermonFindSheet(context),
                          ),
                          SanctuaryMenuRow(
                            key: const ValueKey('more-bible-quiz'),
                            icon: Icons.quiz_rounded,
                            title: '성경대학 요약 · 복습 퀴즈',
                            subtitle: '강의 필기로 요약과 5문항 퀴즈',
                            onTap: () => _push(
                              context,
                              const BibleCollegeQuizPickerScreen(),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Block 3: 영상
                      const SanctuarySectionHeader(
                        key: ValueKey('more-block-video'),
                        title: '영상',
                        compact: true,
                      ),
                      SanctuaryMenuGroup(
                        children: [
                          SanctuaryMenuRow(
                            key: const ValueKey('more-video-categories'),
                            icon: Icons.video_library_rounded,
                            title: '전체 영상 분류',
                            subtitle: '설교 다시보기 · 성경대학 · 찬양 · 기도음악 · YBSTV',
                            onTap: () => _showVideoCategoriesSheet(context),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Block 4: 설정 · 안내
                      const SanctuarySectionHeader(
                        key: ValueKey('more-block-settings'),
                        title: '설정 · 안내',
                        compact: true,
                      ),
                      SanctuaryMenuGroup(
                        children: [
                          SanctuaryMenuRow(
                            key: const ValueKey('more-app-settings'),
                            icon: Icons.settings_rounded,
                            title: '앱 설정',
                            subtitle: '화면 테마 · 알림 · 재생 · 녹화 · 백업 및 복원',
                            onTap: () => _push(context, const SettingsScreen()),
                          ),
                          SanctuaryMenuRow(
                            key: const ValueKey('more-app-info'),
                            icon: Icons.info_outline_rounded,
                            title: '앱 정보',
                            subtitle: '업데이트 사항 · 버전 $kCurrentReleaseVersion · 개인정보처리방침',
                            onTap: () => _showAppInfoSheet(context, state),
                          ),
                          SanctuaryMenuRow(
                            key: const ValueKey('more-bug-report'),
                            icon: Icons.feedback_outlined,
                            title: '오류 제보',
                            subtitle: '흔들어 제보 설정 · 익명 기기 정보만 담겨요',
                            onTap: () => _push(context, const BugReportScreen()),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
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
