import 'live_alarm.dart';
import 'package:material_ui/material_ui.dart';

import '../data/church_api.dart';
import '../data/models.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'playback_launcher.dart';

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  bool _loading = true;
  LiveStatus? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkLive());
  }

  Future<void> _checkLive() async {
    final state = AppStateScope.of(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await state.api.fetchLiveStatus();
      if (!mounted) return;
      setState(() {
        _status = result;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '방송 상태를 확인하지 못했어요. 잠시 후 다시 눌러 주세요.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;
    final open = _status?.open ?? false;

    return Column(
      children: [
        const SanctuaryHeader(title: '라이브'),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _checkLive,
            color: c.accent,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (state.capabilities.sdkInt >= 29)
                          OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
                              builder: (_) => const ScheduleList(live: true))),
                            icon: const Icon(Icons.alarm),
                            label: const Text('라이브 녹음·녹화 예약'),
                          ),
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  SanctuaryStatusBadge(
                                    label: _loading
                                        ? '확인 중'
                                        : (open ? '방송 중' : '방송 대기'),
                                    highlighted: open,
                                    showDot: true,
                                    dotColor: open ? c.liveDot : c.tertiary,
                                  ),
                                  const Spacer(),
                                  OutlinedButton.icon(
                                    onPressed: _checkLive,
                                    icon: const Icon(Icons.refresh_rounded, size: 17),
                                    label: const Text('지금 방송 확인'),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 38),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Text(
                                open
                                    ? '연세중앙교회 생방송 송출 중'
                                    : (_error ?? _status?.message ?? '현재 정규 생방송 시간이 아닙니다'),
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: c.ink,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                open
                                    ? '영상 시청 또는 듣기 모드로 실시간 예배에 참여할 수 있습니다.'
                                    : '방송이 시작되면 ‘지금 방송 확인’을 눌러 바로 입장할 수 있습니다.',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.45,
                                  color: c.secondary,
                                ),
                              ),
                              if (open) ...[
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    Expanded(
                                      child: FilledButton.icon(
                                        onPressed: () => openPlaybackScreen(
                                          context,
                                          VideoItem(
                                            title: '연세중앙교회 생방송',
                                            date: '',
                                            url: _status!.url,
                                            category: '생방송',
                                          ),
                                          isLive: true,
                                          liveAudioSource: LiveAudioSource.church,
                                        ),
                                        icon: const Icon(Icons.play_arrow_rounded),
                                        label: const Text('생방송 시청하기'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: () => openPlaybackScreen(
                                          context,
                                          VideoItem(
                                            title: '연세중앙교회 생방송',
                                            date: '',
                                            url: _status!.url,
                                            category: '생방송',
                                          ),
                                          isLive: true,
                                          liveAudioSource: LiveAudioSource.church,
                                          audioOnly: true,
                                        ),
                                        icon: const Icon(Icons.headphones_rounded),
                                        label: const Text('음성으로 듣기'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SanctuarySectionHeader(
                          title: '기독교 방송 채널',
                          compact: true,
                        ),
                        SanctuaryMenuGroup(
                          children: [
                            SanctuaryMenuRow(
                              icon: Icons.live_tv_rounded,
                              title: ChurchApi.ctsLiveTitle,
                              subtitle: '24시간 실시간 TV · 바로 재생',
                              onTap: () => openPlaybackScreen(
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
                            ),
                          ],
                        ),
                        const SanctuarySectionHeader(
                          title: '실시간 녹화 · 연동 상태',
                          compact: true,
                        ),
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SanctuaryStatusBadge(
                                label:
                                    '${state.nativeBridge.platformLabel} · ${state.capabilities.engineStage.toUpperCase()}',
                              ),
                              const SizedBox(height: 10),
                              Text(
                                '백그라운드 예약 녹화 · Wear OS 워치 연동은 다음 네이티브 브릿지 단계(2단계)에서 기존 안드로이드 녹화 엔진과 직접 연결됩니다.',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.45,
                                  color: c.secondary,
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
      ],
    );
  }
}
