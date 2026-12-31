import '../services/calendar_bridge_210.dart';
import 'dart:async';

import 'live_alarm.dart';
import 'package:material_ui/material_ui.dart';

import '../data/church_api.dart';
import '../data/models.dart';
import '../services/app_state.dart';
import '../services/live_relay.dart';
import '../services/native_bridge.dart';
import '../services/server_capture_service.dart';
import '../theme/logos_tokens.dart';
import '../widgets/mini_player_dock.dart';
import '../widgets/live_capture_control.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/server_capture_card.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'playback_launcher.dart';

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with WidgetsBindingObserver {
  bool _relayOpen = false;
  bool _officialWaiting = false;
  int _checkSequence = 0;
  static const _tapGap = Duration(milliseconds: 1000);
  int _tapCount = 0;
  DateTime? _lastTap;
  bool _entryOpen = false;
  AppState? _appState;

  void _resetTaps() {
    _tapCount = 0;
    _lastTap = null;
  }

  bool _loading = true;
  bool _visible = true;
  bool _showCtsCapture = false;
  bool _showDeviceStatus = false;
  bool _wasWaiting = false;
  String? _autoEnteredUrl;
  LiveStatus? _status;
  String? _error;
  Timer? _waitTimer;
  WatchStatus? _watchStatus;

  @override
  void initState() {
    super.initState();
    LiveRelay.tabChanges.addListener(_resetTaps);
    LiveRelay.lockChanges.addListener(_onRelayLocked);
    WidgetsBinding.instance.addObserver(this);
    final life = WidgetsBinding.instance.lifecycleState;
    _visible = life == null || life == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkLive());
      unawaited(_refreshWatchStatus());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _waitTimer?.cancel();
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _resetTaps();
    }
    if (_visible && (!(_status?.open ?? false) || _relayOpen)) {
      _scheduleWaitPoll();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _appState = AppStateScope.of(context);
    final active = TickerMode.valuesOf(context).enabled;
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    if (!active || !current) _resetTaps();
  }

  void _onRelayLocked() {
    if (!mounted) return;
    final playback = _appState?.playback;
    if (playback != null && LiveRelay.isHiddenVideo(playback.currentVideo)) {
      unawaited(playback.stop());
    }
    if (!_relayOpen) return;
    ++_checkSequence;
    setState(() {
      _relayOpen = false;
      _loading = false;
      _status = LiveStatus(
        open: false,
        url: '',
        message: _status?.message ?? '',
      );
      _wasWaiting = true;
    });
    _scheduleWaitPoll();
  }

  @override
  void dispose() {
    LiveRelay.tabChanges.removeListener(_resetTaps);
    LiveRelay.lockChanges.removeListener(_onRelayLocked);
    WidgetsBinding.instance.removeObserver(this);
    _waitTimer?.cancel();
    super.dispose();
  }

  void _scheduleWaitPoll() {
    _waitTimer?.cancel();
    if (!mounted || !_visible) return;
    final state = AppStateScope.of(context);
    final settings = state.playbackSettings;
    if (!settings.liveWait || ((_status?.open ?? false) && !_relayOpen)) return;
    final seconds = settings.liveIntervalSec.clamp(10, 120);
    _waitTimer = Timer(Duration(seconds: seconds), () {
      if (mounted && _visible) unawaited(_checkLive(fromTimer: true));
    });
  }

  Future<void> _refreshWatchStatus() async {
    final state = AppStateScope.of(context);
    final info = await state.nativeBridge.fetchWatchStatus();
    if (!mounted) return;
    setState(() => _watchStatus = info);
  }

  String _formatWatchTime(int epochMs) {
    if (epochMs <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(epochMs);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _checkLive({bool fromTimer = false}) async {
    _waitTimer?.cancel();
    final sequence = ++_checkSequence;
    final state = AppStateScope.of(context);
    if (!fromTimer) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final official = await state.api.fetchLiveStatus();
      if (!mounted) return;
      ServerCaptureService.instance.latestLiveBr = official.message;
      LiveStatus? relay;
      if (!official.open) {
        try {
          relay = await state.api.fetchUnlockedLive(official);
        } catch (_) {
          relay = null;
        }
        if (!mounted) return;
      } else if (!LiveRelay.roleChecked) {
        try {
          await state.api.refreshLiveRelayRole();
        } catch (_) {
          // Ignore transient role-check failures during official live.
        }
        if (!mounted) return;
      }
      if (sequence != _checkSequence && (relay != null || _relayOpen)) return;
      final result = relay ?? official;
      final enteredFromWait = fromTimer &&
          _wasWaiting &&
          official.open &&
          result.url.isNotEmpty &&
          !state.playback.hasSession &&
          _autoEnteredUrl != result.url;
      setState(() {
        _officialWaiting = state.api.isWaitingLive(official);
        if (!_officialWaiting || (result.open && relay == null)) _resetTaps();
        _status = result;
        _relayOpen = relay != null;
        _loading = false;
        _error = null;
        if (!official.open) _wasWaiting = true;
      });
      if (enteredFromWait) {
        _autoEnteredUrl = result.url;
        unawaited(
          openPlaybackScreen(
            context,
            VideoItem(
              title: '연세중앙교회 생방송',
              date: '',
              url: result.url,
              category: '생방송',
            ),
            isLive: true,
            liveAudioSource: LiveAudioSource.church,
          ),
        );
      } else if (!official.open) {
        _scheduleWaitPoll();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '방송 상태를 확인하지 못했어요. 잠시 후 다시 눌러 주세요.';
        _wasWaiting = true;
      });
      _scheduleWaitPoll();
    }
  }

  void _openChurchLive(AppState state, {bool audioOnly = false}) {
    final video = VideoItem(
      title: '연세중앙교회 생방송',
      date: '',
      url: _status!.url,
      category: '생방송',
    );
    if (_relayOpen) LiveRelay.markVideo(video);
    unawaited(openPlaybackScreen(
      context,
      video,
      isLive: true,
      liveAudioSource: LiveAudioSource.church,
      audioOnly: audioOnly,
    ));
  }

  bool get _canUseEntry =>
      _officialWaiting &&
      !_loading &&
      _error == null &&
      _status != null &&
      (!_status!.open || _relayOpen);

  void _onCardTap() {
    if (_entryOpen) return;
    if (!_canUseEntry) {
      _resetTaps();
      return;
    }
    final now = LiveRelay.clock();
    final last = _lastTap;
    if (last == null ||
        now.difference(last) > _tapGap ||
        now.isBefore(last)) {
      _tapCount = 1;
    } else {
      _tapCount++;
    }
    _lastTap = now;
    if (_tapCount < 10) return;
    _resetTaps();
    unawaited(_showUnlockEntry());
  }

  Future<void> _showUnlockEntry() async {
    _entryOpen = true;
    try {
      final state = AppStateScope.of(context);
      final password = await LiveRelay.loadPassword();
      await LiveRelay.loadLockout();
      if (!mounted) return;
      if (!_canUseEntry) return;
      if (password != null && password.isNotEmpty) {
        final lock = await showModalBottomSheet<bool>(
          context: context,
          useRootNavigator: true,
          builder: (sheet) => SafeArea(
            child: ListTile(
              key: const ValueKey('live-relay-lock'),
              leading: const Icon(Icons.lock_outline_rounded),
              title: const Text('잠금 다시 걸기'),
              onTap: () => Navigator.of(sheet).pop(true),
            ),
          ),
        );
        if (lock != true || !mounted) return;
        final ok = await LiveRelay.lock();
        if (!mounted) return;
        if (!ok) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('잠금을 다시 걸지 못했어요.')),
          );
        }
        return;
      }
      if (_relayOpen) return;
      if (LiveRelay.blocked && !LiveRelay.rateLimited) return;
      final unlocked = await showDialog<bool>(
        context: context,
        builder: (_) => _LiveUnlockDialog(verify: state.api.unlockLiveRelay),
      );
      if (unlocked == true && mounted) await _checkLive();
    } finally {
      _entryOpen = false;
      _resetTaps();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;
    final hasError = _error != null;
    final open = !hasError && (_status?.open ?? false);
    final isChecking = _loading && _status == null && !hasError;
    final settings = state.playbackSettings;
    final canCapture = state.capabilities.sdkInt >= 29;
    final autoRecordLabel = switch (settings.liveAutoRecord) {
      'video' => '자동 녹화',
      'audio' => '자동 녹음',
      _ => '사용 안 함',
    };

    return HeaderCollapse(
      child: Column(
      children: [
        const SanctuaryHeader(
          title: '라이브',
          collapsible: true,
          trailing: AddToCalendarButton(
            key: ValueKey('live-add-calendar'),
            title: '연세중앙교회 예배',
            description: '로고스온 라이브',
            compact: true,
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              await Future.wait([_checkLive(), _refreshWatchStatus()]);
            },
            color: c.accent,
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _onCardTap,
                          // 길게 누르기는 누른 횟수로 세지 않는다.
                          onLongPress: () {},
                          child: SanctuaryCard(
                          key: const ValueKey('live-status-card'),
                          tone: SanctuaryCardTone.featured,
                          borderColor: (open || hasError) ? c.softAccentBorder : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  SanctuaryStatusBadge(
                                    label: _loading
                                        ? '확인 중'
                                        : (open
                                            ? '방송 중'
                                            : (_error != null ? '확인 실패' : '방송 대기')),
                                    highlighted: open || hasError,
                                    showDot: true,
                                    icon: _loading
                                        ? Icons.sync_rounded
                                        : (open
                                            ? Icons.sensors_rounded
                                            : (_error != null
                                                ? Icons.error_outline_rounded
                                                : Icons.schedule_rounded)),
                                    dotColor: open
                                        ? c.liveDot
                                        : (_error != null ? c.accent : c.tertiary),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _loading ? null : _checkLive,
                                    icon: const Icon(Icons.refresh_rounded, size: 17),
                                    label: const Text('지금 방송 확인'),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(48, 48),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Text(
                                open
                                    ? '연세중앙교회 생방송 송출 중'
                                    : (_error ??
                                        (isChecking
                                            ? '실시간 방송 상태를 확인하고 있어요.'
                                            : (_status?.message ?? '현재 정규 생방송 시간이 아닙니다'))),
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  color: c.ink,
                                ),
                              ),
                              if (hasError && _status != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  '직전 확인 상태: ${_status!.open ? "방송 중" : "방송 대기"} · 현재 상태는 확인되지 않았어요.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: c.accent,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Text(
                                open
                                    ? '영상 시청 또는 듣기 모드로 실시간 예배에 참여할 수 있어요.'
                                    : (settings.liveWait
                                        ? '${settings.liveIntervalSec}초마다 자동 확인해 방송이 시작되면 바로 입장해요.'
                                        : '방송이 시작되면 ‘지금 방송 확인’을 눌러 바로 입장할 수 있어요.'),
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.4,
                                  color: c.secondary,
                                ),
                              ),
                              if (open) ...[
                                const SizedBox(height: 16),
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final em = MediaQuery.textScalerOf(context).scale(15);
                                    final stack = constraints.maxWidth < 130 + 11 * em;
                                    final watchBtn = FilledButton.icon(
                                      onPressed: () => _openChurchLive(state),
                                      icon: const Icon(Icons.play_arrow_rounded),
                                      label: const Text('생방송 보기'),
                                    );
                                    final listenBtn = OutlinedButton.icon(
                                      onPressed: () => _openChurchLive(state, audioOnly: true),
                                      icon: const Icon(Icons.headphones_rounded),
                                      label: const Text('듣기 모드'),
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
                                        const SizedBox(width: 10),
                                        Expanded(child: listenBtn),
                                      ],
                                    );
                                  },
                                ),
                                if (canCapture) ...[
                                  const SizedBox(height: 14),
                                  LiveCaptureControl(
                                    key: const ValueKey('live-tab-church'),
                                    source: LiveAudioSource.church,
                                    relayUrl: _relayOpen ? _status!.url : null,
                                  ),
                                ],
                              ],
                              if (canCapture) ...[
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    key: const ValueKey('live-schedule-link'),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(48, 48),
                                    ),
                                    onPressed: () => Navigator.of(context).push<void>(
                                      MaterialPageRoute(
                                        builder: (_) => const ScheduleList(live: true),
                                      ),
                                    ),
                                    icon: const Icon(Icons.alarm_rounded, size: 17),
                                    label: const Text('라이브 녹음·녹화 예약'),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        )),
                        const ServerCaptureCard(
                          key: ValueKey('live-server-capture-card'),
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
                              subtitle: '힐웨이즈 워십 · 화 21:00 본방 · 토 22:40 재방',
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
                            if (canCapture)
                              SanctuaryMenuRow(
                                icon: _showCtsCapture
                                    ? Icons.expand_less_rounded
                                    : Icons.fiber_manual_record_outlined,
                                title: _showCtsCapture
                                    ? 'CTS 녹음·녹화 패널 닫기'
                                    : 'CTS 녹음·녹화 바로 제어',
                                onTap: () => setState(() => _showCtsCapture = !_showCtsCapture),
                              ),
                          ],
                        ),
                        if (canCapture && _showCtsCapture) ...[
                          const SizedBox(height: 10),
                          const SanctuaryCard(
                            tone: SanctuaryCardTone.tonal,
                            child: LiveCaptureControl(
                              key: ValueKey('live-tab-cts'),
                              source: LiveAudioSource.cts,
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        if (_watchStatus != null && _watchStatus!.connected) ...[
                          SanctuaryCard(
                            key: const ValueKey('live-watch-connected-banner'),
                            tone: SanctuaryCardTone.tonal,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            child: Row(
                              children: [
                                Icon(Icons.watch_rounded, size: 18, color: c.accent),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '워치 연결됨 · ${_watchStatus!.nodeName.isNotEmpty ? _watchStatus!.nodeName : "${_watchStatus!.nodeCount}대"}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: c.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        SanctuaryCard(
                          tone: SanctuaryCardTone.tonal,
                          padding: EdgeInsets.zero,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SanctuaryMenuRow(
                                key: const ValueKey('live-device-status-toggle'),
                                icon: Icons.devices_other_rounded,
                                title: '기기 연동 상태',
                                subtitle: _showDeviceStatus ? '접기' : '실시간 녹화 · 워치 연동 정보 보기',
                                trailing: Icon(
                                  _showDeviceStatus
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  color: c.tertiary,
                                ),
                                onTap: () => setState(() => _showDeviceStatus = !_showDeviceStatus),
                              ),
                              if (_showDeviceStatus) ...[
                                Divider(height: 1, color: c.separator),
                                Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      SanctuaryStatusBadge(
                                        label:
                                            '${state.nativeBridge.platformLabel} · ${canCapture ? "녹음·녹화·워치 연동" : "기본 재생"}',
                                        highlighted: canCapture,
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        canCapture
                                            ? '동시 녹음·녹화, 중단 구간 복구, 잠금화면·블루투스 재생 제어, Wear OS 워치 연동을 지원해요.\n라이브 자동 확인: ${settings.liveWait ? "${settings.liveIntervalSec}초" : "꺼짐"} · 입장 시 자동 저장: $autoRecordLabel'
                                            : 'Android 10 이상에서 실시간 동시 녹음·녹화, 중단 복구, Wear OS 워치 연동을 지원해요.',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          height: 1.45,
                                          color: c.secondary,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      _watchStatusCard(c),
                                    ],
                                  ),
                                ),
                              ],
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
      ),
    );
  }

  Widget _watchStatusCard(LogosColors c) {
    final watch = _watchStatus;
    final String badgeLabel;
    final bool highlighted;
    if (watch == null || !watch.available) {
      badgeLabel = '워치 상태 · 확인 안 됨';
      highlighted = false;
    } else if (watch.connected) {
      final name = watch.nodeName.isNotEmpty ? watch.nodeName : '${watch.nodeCount}대';
      badgeLabel = '워치 연결됨 · $name';
      highlighted = true;
    } else {
      badgeLabel = '워치 연결 안 됨';
      highlighted = false;
    }
    final hasLast = watch != null && watch.lastAtMs > 0 && watch.lastResult.isNotEmpty;
    final subtitle = hasLast
        ? '최근 워치 녹음: ${watch.lastResult} (${_formatWatchTime(watch.lastAtMs)})'
        : (watch != null && watch.connected
            ? '워치에서 라이브 녹음 시작·저장과 재생 제어를 바로 할 수 있어요.'
            : 'Wear OS 워치가 연결되면 라이브 녹음·재생 제어 상태가 표시돼요.');
    return SanctuaryCard(
      key: const ValueKey('live-watch-status-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.watch_rounded,
                size: 18,
                color: highlighted ? c.accent : c.secondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SanctuaryStatusBadge(
                  label: badgeLabel,
                  highlighted: highlighted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: c.secondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveUnlockDialog extends StatefulWidget {
  const _LiveUnlockDialog({required this.verify});
  final Future<LiveRelayUnlockResult> Function(String password) verify;

  @override
  State<_LiveUnlockDialog> createState() => _LiveUnlockDialogState();
}

class _LiveUnlockDialogState extends State<_LiveUnlockDialog> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;
  Timer? _unblockTimer;
  Timer? _rateLimitTimer;

  @override
  void initState() {
    super.initState();
    if (LiveRelay.rateLimited) {
      _error = '잠시 후 다시 해 주세요';
      _startRateLimitTimer();
    }
  }

  @override
  void dispose() {
    _unblockTimer?.cancel();
    _rateLimitTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || LiveRelay.blocked || LiveRelay.rateLimited) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.verify(_controller.text);
    if (!mounted) return;
    if (result == LiveRelayUnlockResult.unlocked) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = switch (result) {
        LiveRelayUnlockResult.wrong => '비밀번호가 맞지 않아요',
        LiveRelayUnlockResult.rateLimited => '잠시 후 다시 해 주세요',
        _ => '확인하지 못했어요. 잠시 후 다시 시도해 주세요.',
      };
    });
    if (result == LiveRelayUnlockResult.rateLimited) _startRateLimitTimer();
    _startUnblockTimer();
  }

  void _startRateLimitTimer() {
    _rateLimitTimer?.cancel();
    _rateLimitTimer = Timer(LiveRelay.rateLimitRemaining, () {
      if (!mounted) return;
      if (LiveRelay.rateLimited) {
        _startRateLimitTimer();
        return;
      }
      setState(() {});
    });
  }

  void _startUnblockTimer() {
    if (LiveRelay.blocked) {
      _unblockTimer?.cancel();
      _unblockTimer = Timer(LiveRelay.blockRemaining, () {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_busy && !LiveRelay.blocked && !LiveRelay.rateLimited;
    return AlertDialog(
      content: TextField(
        key: const ValueKey('live-unlock-password'),
        controller: _controller,
        obscureText: true,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        enabled: enabled,
        decoration: InputDecoration(errorText: _error),
        onSubmitted: enabled ? (_) => _submit() : null,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('취소'),
        ),
        FilledButton(
          key: const ValueKey('live-unlock-confirm'),
          onPressed: enabled ? _submit : null,
          child: const Text('확인'),
        ),
      ],
    );
  }
}
