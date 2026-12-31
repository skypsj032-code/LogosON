import 'saved_capture_222.dart';
import '../services/network_guard.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../screens/rename_recording_dialog.dart';
import '../services/app_state.dart';
import '../services/live_relay.dart';

/// 5.26.191: number of 수신 불안정 entries in the comma-separated gap list.
int gapCount(String gaps) =>
    gaps.split(',').where((part) => part.trim().isNotEmpty).length;

class LiveCaptureControl extends StatefulWidget {
  const LiveCaptureControl({super.key, required this.source, this.relayUrl, this.usePlaybackRelay = false});
  final LiveAudioSource source;
  final String? relayUrl;
  final bool usePlaybackRelay;

  @override
  State<LiveCaptureControl> createState() => _PanelState();
}

class _PanelState extends State<LiveCaptureControl> with WidgetsBindingObserver {
  static const _channel = MethodChannel('com.church.logosbox/native_engine');
  final _states = <String, Map<dynamic, dynamic>>{};
  final _busy = <String>{};
  Timer? _timer;
  int _revision = 0;
  int _minutes = 0;
  bool _visible = true;
  bool _reading = false;
  bool _askedNotifPermission = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _visible = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed ||
        WidgetsBinding.instance.lifecycleState == null;
    unawaited(_read());
  }

  @override
  void didUpdateWidget(LiveCaptureControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source != oldWidget.source) {
      _revision++;
      _states.clear();
      _busy.clear();
      unawaited(_read());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    _timer?.cancel();
    if (_visible) unawaited(_read());
  }

  void _schedule() {
    _timer?.cancel();
    if (!mounted || !_visible) return;
    final active = _states.values.any((row) =>
        const {'starting', 'audio', 'video', 'saving', 'busyOther', 'reconnecting'}.contains(row['state']));
    _timer = Timer(Duration(seconds: active ? 1 : 15), _read);
  }

  Future<void> _read() async {
    if (!mounted || !_visible || _reading) return;
    _timer?.cancel();
    _reading = true;
    final rev = _revision;
    try {
      final rows = await _channel.invokeMapMethod<String, dynamic>(
        'liveCaptureStatuses', {'source': widget.source.name},
      );
      if (!mounted || rev != _revision || rows == null) return;
      for (final kind in ['audio', 'video']) {
        final row = rows[kind];
        if (!_busy.contains(kind) && row is Map && !mapEquals(_states[kind], row)) {
          setState(() => _states[kind] = row);
        }
      }
    } on PlatformException {
      // Keep the last confirmed state on a transient error.
    } on MissingPluginException {
      // Android only.
    } finally {
      _reading = false;
      if (mounted && rev != _revision && _visible) {
        unawaited(_read());
      } else {
        _schedule();
      }
    }
  }

  Future<void> _command(String kind, String command, [int? extra]) async {
    if (_busy.contains(kind)) return;
    final source = widget.source;
    _revision++;
    setState(() => _busy.add(kind));
    if (command == 'start' && !_askedNotifPermission) {
      _askedNotifPermission = true;
      final bridge = AppStateScope.maybeOf(context)?.nativeBridge;
      if (bridge != null) {
        try {
          await bridge.requestNotificationPermission();
        } catch (_) {
          // Never block capture if notification permission prompt fails or is declined.
        }
      }
      if (!mounted || widget.source != source) return;
    }
    if (command == 'start' || command == 'recover') {
      final allowed = await NetworkGuard.instance.confirmIfCellular(
        action: '저장',
      );
      if (!mounted || widget.source != source) return;
      if (!allowed) {
        setState(() => _busy.remove(kind));
        _schedule();
        return;
      }
    }
    String? relayUrl;
    if (command == 'start' && source == LiveAudioSource.church) {
      if (widget.usePlaybackRelay) {
        final playback = AppStateScope.maybeOf(context)?.playback;
        if (playback != null && playback.isLive) {
          relayUrl = LiveRelay.captureUrl(playback.currentVideo, playback.currentVideo?.url);
        }
      } else {
        relayUrl = widget.relayUrl;
      }
    }
    var state = 'failed';
    try {
      state = await _channel.invokeMethod<String>('liveCaptureCommand', {
        'source': source.name, 'command': command, 'kind': kind, 'minutes': extra ?? _minutes,
        'relayUrl': ?relayUrl,
      }) ?? 'failed';
    } on PlatformException {
      // Surface the error below.
    } on MissingPluginException {
      // Surface the error below.
    }
    if (!mounted || widget.source != source) return;
    _revision++;
    setState(() {
      _busy.remove(kind);
      if (extra == null) _states[kind] = {'state': state};
    });
    _schedule();
    if (extra != null) {
      await _read();
      if (!mounted) return;
      final ok = {'audio','video','reconnecting'}.contains(state);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(ok ? '$extra분 연장했어요.' : '연장할 수 없어요.')));
      return;
    }
    if (const {'disabled', 'wifiOnly', 'failed'}.contains(state)) {
      final message = switch (state) {
        'disabled' => '설정에서 녹음·녹화 기능을 켜 주세요.',
        'wifiOnly' => 'Wi-Fi에 연결한 뒤 다시 시도해 주세요.',
        _ => '요청을 처리하지 못했어요. 다시 시도해 주세요.',
      };
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    if (command == 'stop' &&
        (state == 'saving' || state == 'saved' || state == 'stopped') &&
        mounted) {
      final stoppedAtSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      _offerQuickRename(kind, stoppedAtSec);
    }
  }

  void _offerQuickRename(String kind, int stoppedAtSec) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: InkWell(
            key: const ValueKey('saved-capture-snackbar'),
            onTap: () {
              if (!mounted) return;
              unawaited(openSavedCapture(
                context,
                source: widget.source,
                kind: kind,
                action: SavedCaptureAction.play,
              ));
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                child: Text(kind == 'video' ? '녹화를 저장했어요.' : '녹음을 저장했어요.'),
              ),
            ),
          ),
          action: SnackBarAction(
            label: '이름 변경',
            onPressed: () async {
              try {
                Map<Object?, Object?>? match;
                for (var attempt = 0; attempt < 4; attempt++) {
                  final rows = await _channel
                      .invokeListMethod<Map<Object?, Object?>>('listRecordings');
                  if (!mounted) return;
                  if (rows != null && rows.isNotEmpty) {
                    final candidates = rows.where((r) {
                      if (r['kind'] != kind || r['origin'] != 'recording') return false;
                      final dateSec = (r['dateSeconds'] as num?)?.toInt() ?? 0;
                      return dateSec >= stoppedAtSec - 20;
                    }).toList();
                    if (candidates.isNotEmpty) {
                      candidates.sort((a, b) =>
                          ((b['dateSeconds'] as num?)?.toInt() ?? 0)
                              .compareTo((a['dateSeconds'] as num?)?.toInt() ?? 0));
                      match = candidates.first;
                      break;
                    }
                  }
                  if (attempt < 3) {
                    await Future<void>.delayed(const Duration(milliseconds: 350));
                  }
                }
                if (!mounted) return;
                if (match == null) {
                  ScaffoldMessenger.maybeOf(context)
                    ?..clearSnackBars()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text('저장 마무리 중이에요. 잠시 후 보관함에서 이름을 변경해 주세요.'),
                      ),
                    );
                  return;
                }
                final uri = match['uri']?.toString() ?? '';
                final name = match['name']?.toString() ?? '';
                if (uri.isEmpty || !mounted) return;
                await showRenameRecordingDialog(
                  context,
                  uri: uri,
                  currentName: name,
                );
              } on PlatformException {
                if (!mounted) return;
                ScaffoldMessenger.maybeOf(context)
                  ?..clearSnackBars()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text('저장 마무리 중이에요. 잠시 후 보관함에서 이름을 변경해 주세요.'),
                    ),
                  );
              } on MissingPluginException {
                // Android only.
              }
            },
          ),
        ),
      );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: _button('audio')),
      const SizedBox(width: 10),
      Expanded(child: _button('video')),
    ]),
    for (final kind in const ['audio', 'video'])
      if (_states[kind]?['state'] == 'saved')
        SavedCaptureCard222(
          source: widget.source,
          kind: kind,
          savedUri: _states[kind]?['savedUri']?.toString() ?? '',
          showKind: _states['audio']?['state'] == 'saved' && _states['video']?['state'] == 'saved',
        ),
    DropdownButton<int>(
      value: _minutes,
      isExpanded: true,
      items: [
        const DropdownMenuItem(value: 0, child: Text('시간 제한 없음 (기본)')),
        if (_minutes > 0)
          DropdownMenuItem(value: _minutes, child: Text('직접 입력 · $_minutes분')),
        const DropdownMenuItem(value: -1, child: Text('직접 입력 (분)…')),
      ],
      onChanged: (value) async {
        if (value == null) return;
        if (value == -1) {
          // The dialog owns and disposes its TextEditingController, so the
          // controller lives until the exit animation has fully removed it.
          final chosen = await showDialog<int>(
            context: context,
            builder: (d) => _DirectMinutesDialog(
              initialText: _minutes > 0 ? _minutes.toString() : '60',
            ),
          );
          if (chosen != null && mounted) setState(() => _minutes = chosen);
          return;
        }
        setState(() => _minutes = value);
      },
    ),
  ]);

  Widget _button(String kind) {
    final row = _states[kind];
    final state = row?['state'] as String? ?? 'idle';
    final recover = row?['canRecover'] == true;
    final elapsed = row?['elapsed'] as int? ?? 0;
    final bytes = row?['bytes'] as int? ?? 0;
    final left = row?['remaining'] as int?;
    final unlimited = row?['unlimited'] == true || (left != null && left < 0);
    final extra = row?['extendable'] as int? ?? 0;
    final gaps = row?['gaps'] as String? ?? '';
    final free = row?['free'] as int?;
    final combined = row?['combined'] as int? ?? 0;
    final estimate = elapsed >= 30 && combined > 0 && free != null
        ? (free * elapsed / combined / 120).floor() : null;
    final received = bytes > 0 ? '\n수신 ${(bytes / 1048576).toStringAsFixed(1)} MB' : '';
    final saveStage = row?['saveStage'] as String? ?? '';
    final savePercent = (row?['savePercent'] as num?)?.toInt() ?? 0;
    final audio = kind == 'audio';
    final title = audio ? '녹음' : '녹화';
    final active = {'starting', 'reconnecting', 'audio', 'video'}.contains(state);
    final available = !_busy.contains(kind) && !{'busyOther', 'saving'}.contains(state);
    final clock = Duration(seconds: elapsed).toString().split('.').first;
    final status = switch (state) {
      'starting' => '라이브 연결 중…',
      'reconnecting' => '방송 재연결 중 · 수신이 끊긴 구간은 빠질 수 있어요.',
      'audio' => '라이브 녹음 중 · $clock$received',
      'video' => '라이브 녹화 중 · $clock$received',
      'saving' => '파일 확인 및 저장 중…',
      'discarded' => '저장하지 않고 취소했어요.',
      'saved' => null, // 5.26.222: shown in the full-width saved card below.
      'spaceSaved' => '공간 부족으로 받은 부분만 저장했어요.',
      'noSpace' => '저장 공간을 확보해 주세요.',
      'partial' => '수신한 부분만 저장했어요. 일부 구간이 빠졌을 수 있어요.',
      'recovered' => '중단된 파일 복구 완료',
      'recoverable' => '저장하지 못한 분량을 복구할 수 있어요.',
      'busyOther' => '다른 라이브를 저장 중이에요.',
      'unsupported' => '이 방송 형식은 저장할 수 없어요.',
      'empty' => '저장할 방송 데이터가 없어요.',
      'offline' => '현재 방송 중이 아니에요.',
      'disabled' => '설정에서 해당 녹음·녹화 기능을 켜 주세요.',
      'wifiOnly' => 'Wi-Fi 전용 설정이 켜져 있어요. Wi-Fi에 연결해 주세요.',
      'failed' => '저장하지 못했어요.',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: available
              ? () {
                  unawaited(HapticFeedback.selectionClick()); // 5.26.185
                  _command(kind, active ? 'stop' : 'start');
                }
              : null,
          icon: Icon(active ? Icons.stop : audio ? Icons.graphic_eq_rounded : Icons.videocam_outlined, size: 18),
          label: Text(active ? '$title 중지·저장' : '라이브 $title'),
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
        ),
        if (active && !unlimited && left != null && left >= 0)
          Text('남은 시간 ${Duration(seconds: left).toString().split('.').first}', textAlign: TextAlign.center),
        if (active && !unlimited && extra >= 30 && state != 'starting')
          Wrap(alignment: WrapAlignment.center, children: [
            for (final n in [30,60]) if (extra >= n)
              TextButton(onPressed: available ? () => _command(kind,'extend',n) : null, child: Text('+$n분')),
          ]),
        if (active && estimate != null)
          Text('저장 공간 약 $estimate분 분량', textAlign: TextAlign.center),
        // 5.26.191: compact summary in the narrow half-width column; the full
        // timestamps stay in the capture history (capture_history.dart).
        if (gaps.isNotEmpty)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            children: [
              // Kept as its own exact text (existing tests and wording).
              Text('수신 불안정 ${gapCount(gaps)}회', textAlign: TextAlign.center, maxLines: 2),
              const Text('(자동 이어받음)', textAlign: TextAlign.center),
            ],
          ),
        if (recover && !active)
          OutlinedButton(
            onPressed: available ? () => _command(kind, 'recover') : null,
            child: Text('중단된 $title 복구'),
          ),
        if (status != null) Semantics(
          liveRegion: !active,
          child: Text(status, textAlign: TextAlign.center),
        ),
        // 5.26.197: show that saving is still working (progress, stage, received MB).
        if (state == 'saving') ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: LinearProgressIndicator(
              value: savePercent > 0 ? savePercent.clamp(0, 100) / 100.0 : null,
              minHeight: 5,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          Text(
            [
              savePercent > 0
                  ? '${saveStage.isEmpty ? '저장 중' : saveStage} · $savePercent%'
                  : (saveStage.isEmpty ? '잠시만 기다려 주세요' : '$saveStage · 잠시만 기다려 주세요'),
              if (bytes > 0) '수신 ${(bytes / 1048576).toStringAsFixed(1)} MB',
            ].join(' · '),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

class _DirectMinutesDialog extends StatefulWidget {
  const _DirectMinutesDialog({required this.initialText});
  final String initialText;

  @override
  State<_DirectMinutesDialog> createState() => _DirectMinutesDialogState();
}

class _DirectMinutesDialogState extends State<_DirectMinutesDialog> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.initialText);
  String? _inputError;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _apply() {
    final raw = _ctrl.text.trim();
    final parsed = raw.isEmpty ? 0 : int.tryParse(raw);
    if (parsed != null && parsed >= 0) {
      Navigator.pop(context, parsed);
    } else {
      setState(() => _inputError = '1 이상의 숫자를 입력해 주세요.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('녹음·녹화 시간 제한 직접 입력'),
      content: TextField(textInputAction: TextInputAction.done, 
        controller: _ctrl,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: '저장 시간 (기본 제한 없음)',
          suffixText: '분',
          helperText: '원하는 분 입력 (비우면 제한 없음)',
          errorText: _inputError,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: _apply, child: const Text('적용')),
      ],
    );
  }
}
