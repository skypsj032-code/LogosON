import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_state.dart';
import '../services/native_bridge.dart';
import '../theme/logos_tokens.dart';

/// 5.26.202: full app guide shown once to every user on the first launch of
/// 5.26.202 (new installs and updates). Its last page holds the
/// 교우소식 · 교회주보 notification choice and battery optimization.
const String kAppGuideDismissedKey = 'app_guide_5_26_202_dismissed';

Future<bool> shouldShowAppGuide() async {
  if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) return false;
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kAppGuideDismissedKey) != true;
  } catch (_) {
    return false;
  }
}

Future<void> markAppGuideDismissed() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kAppGuideDismissedKey, true);
  } catch (_) {}
}

Future<void> showAppGuide(BuildContext context, AppState state) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      settings: const RouteSettings(name: 'logoson/app-guide'),
      builder: (_) => AppGuideScreen(state: state),
    ),
  );
}

class _GuidePage {
  const _GuidePage(this.icon, this.title, this.lines);
  final IconData icon;
  final String title;
  final List<String> lines;
}

const List<_GuidePage> _pages = [
  _GuidePage(Icons.home_rounded, '홈 · 실시간 방송 · 설교', [
    '홈에서 방송 중이면 실시간 예배 미리보기가 소리 꺼진 상태로 자동 재생돼요. 소리 켜기로 바로 들을 수 있어요.',
    "설교 다시보기에서 '시리즈'를 누르면 여러 편으로 이어지는 연작만 모아 볼 수 있어요.",
    '연도에서 1986년부터 올해까지 전체 영상을 찾아볼 수 있어요.',
  ]),
  _GuidePage(Icons.swipe_vertical_rounded, '영상 제스처 & 전체화면', [
    '재생 화면에서 아래로 쓸어내리면 닫히고 미니 플레이어로 이어져요.',
    '위로 쓸어올리면 전체화면, 전체화면에서 아래로 쓸어내리면 원래 화면으로 돌아와요.',
    '영상 카드를 길게 누르면 미리보기가 나와요.',
    '영상 왼쪽 · 오른쪽을 두 번 누르면 10초씩 이동해요.',
  ]),
  _GuidePage(Icons.school_rounded, '성경대학 & 필기 · 작은 창(PiP)', [
    '성경대학 강의를 앱 안에서 바로 볼 수 있어요.',
    "'내 필기'는 자동 저장되고 복사할 수 있어요.",
    '강의를 보다가 앱을 나가면 작은 창(PiP)으로 이어서 볼 수 있어요.',
  ]),
  _GuidePage(Icons.mic_rounded, '라이브 녹음·녹화 & AI 받아쓰기', [
    '라이브 녹음·녹화는 시간 제한 없이 저장할 수 있어요.',
    'AI 음성 받아쓰기로 녹음을 글로 바꿀 수 있어요.',
    '받아쓰기 진행 상황은 알림창에서 확인할 수 있어요.',
  ]),
  _GuidePage(Icons.video_library_rounded, '보관함 · 기록 · 재생목록 & 설정', [
    '보관함에서 기록(이어보기)과 재생목록을 따로 볼 수 있어요.',
    '재생목록은 6가지 정렬과 셔플을 지원해요.',
    '주보 · 교우소식 · 예배안내도 보관함 옆 메뉴에서 볼 수 있어요.',
    '설정 → 화면 방향에서 기기 설정 따르기 · 세로 고정 · 가로 고정을 고를 수 있어요.',
  ]),
];

class AppGuideScreen extends StatefulWidget {
  const AppGuideScreen({super.key, required this.state});

  final AppState state;

  @override
  State<AppGuideScreen> createState() => _AppGuideScreenState();
}

class _AppGuideScreenState extends State<AppGuideScreen> {
  static const int _pageCount = 6;
  final PageController _controller = PageController();
  int _page = 0;
  bool _news = true;
  bool _bulletin = true;
  bool _batteryIgnored = false;
  bool _notificationsAllowed = true;
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshBattery());
    unawaited(_refreshNotifications());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _refreshBattery() async {
    final ignored = await widget.state.nativeBridge.batteryOptimizationIgnored();
    if (mounted) setState(() => _batteryIgnored = ignored);
  }

  Future<void> _refreshNotifications() async {
    final allowed = await widget.state.updates.store.notificationsEnabled();
    if (mounted) setState(() => _notificationsAllowed = allowed);
  }

  Future<void> _allowNotifications() async {
    final granted =
        await widget.state.nativeBridge.requestNotificationPermission();
    if (!granted) {
      await widget.state.updates.store.openNotificationSettings();
    }
    await _refreshNotifications();
  }

  Future<void> _finish({required bool saveChoices}) async {
    if (_finishing) return;
    _finishing = true;
    if (saveChoices && (_news || _bulletin)) {
      await widget.state.nativeBridge.requestNotificationPermission();
    }
    await widget.state.updates.completeOnboarding(
      news: saveChoices ? _news : widget.state.updates.state.newsEnabled,
      bulletin: saveChoices ? _bulletin : widget.state.updates.state.bulletinEnabled,
    );
    await markAppGuideDismissed();
    if (mounted) Navigator.of(context).pop();
  }

  void _next() {
    if (_page >= _pageCount - 1) return;
    _controller.nextPage(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final last = _page == _pageCount - 1;
    return Scaffold(
      key: const ValueKey('app-guide-screen'),
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Text(
                    '앱 사용법',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c.ink),
                  ),
                  const Spacer(),
                  // 5.26.205: the last page offers 나중에 / 시작하기 instead.
                  if (!last)
                    TextButton(
                      key: const ValueKey('app-guide-dismiss'),
                      onPressed: () => _finish(saveChoices: false),
                      child: const Text('다시 안 보기'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: PageView(
                key: const ValueKey('app-guide-pages'),
                controller: _controller,
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  for (final p in _pages) _GuideCard(page: p),
                  _buildLastPage(c),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _pageCount; i++)
                  Container(
                    width: i == _page ? 18 : 7,
                    height: 7,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: i == _page ? c.accent : c.separator,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Row(
                children: [
                  if (last)
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('app-guide-dismiss-bottom'),
                        onPressed: () => _finish(saveChoices: false),
                        child: const Text('나중에'),
                      ),
                    ),
                  if (last) const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: ValueKey(last ? 'app-guide-start' : 'app-guide-next'),
                      onPressed: last ? () => _finish(saveChoices: true) : _next,
                      child: Text(last ? '시작하기' : '다음'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLastPage(LogosColors c) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.notifications_active_rounded, size: 56, color: c.accent),
          const SizedBox(height: 12),
          Text(
            '알림 허용 & 배터리 최적화 제외',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.ink),
          ),
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            key: const ValueKey('app-guide-notify-news'),
            contentPadding: EdgeInsets.zero,
            title: const Text('교우소식 새 글 알림'),
            value: _news,
            onChanged: (v) => setState(() => _news = v),
          ),
          SwitchListTile.adaptive(
            key: const ValueKey('app-guide-notify-bulletin'),
            contentPadding: EdgeInsets.zero,
            title: const Text('교회주보 새 호 알림'),
            value: _bulletin,
            onChanged: (v) => setState(() => _bulletin = v),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('app-guide-notify-permission'),
                  onPressed: _notificationsAllowed ? null : _allowNotifications,
                  icon: Icon(_notificationsAllowed
                      ? Icons.check_circle_rounded
                      : Icons.notifications_rounded),
                  label: const Text('알림 허용'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('app-guide-battery'),
                  onPressed: () async {
                    await widget.state.nativeBridge.openBatteryOptimizationSettings();
                    await _refreshBattery();
                  },
                  icon: Icon(_batteryIgnored
                      ? Icons.check_circle_rounded
                      : Icons.battery_saver_rounded),
                  label: Text(
                      '배터리 제외'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '배터리 최적화가 켜져 있으면 백그라운드 재생 · 녹음 · 새 소식 확인이 늦어질 수 있어요.',
            style: TextStyle(fontSize: 13, height: 1.4, color: c.secondary),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({required this.page});
  final _GuidePage page;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(page.icon, size: 56, color: c.accent),
          const SizedBox(height: 12),
          Text(
            page.title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.ink),
          ),
          const SizedBox(height: 16),
          for (final line in page.lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•  ', style: TextStyle(color: c.accent, fontWeight: FontWeight.w800)),
                  Expanded(
                    child: Text(line, style: TextStyle(fontSize: 14.5, height: 1.45, color: c.ink)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
