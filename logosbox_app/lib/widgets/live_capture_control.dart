import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

class LiveCaptureControl extends StatelessWidget {
  const LiveCaptureControl({super.key, required this.source});
  final LiveAudioSource source;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final kind in ['audio', 'video']) ...[
        if (kind == 'video') const SizedBox(width: 10),
        Expanded(child: _CaptureButton(
          key: ValueKey((source, kind)), source: source, kind: kind,
        )),
      ],
    ],
  );
}

class _CaptureButton extends StatefulWidget {
  const _CaptureButton({super.key, required this.source, required this.kind});
  final LiveAudioSource source;
  final String kind;

  @override
  State<_CaptureButton> createState() => _LiveCaptureControlState();
}

class _LiveCaptureControlState extends State<_CaptureButton> {
  static const _channel = MethodChannel('com.church.logosbox/native_engine');
  String _state = 'idle';
  bool _recover = false;
  int _elapsed = 0;
  bool _busy = false;
  Timer? _timer;
  int _request = 0;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_busy) unawaited(_read());
    });
  }

  Future<void> _read() async {
    if (_reading || _busy) return;
    _reading = true;
    final request = ++_request;
    try {
      final next = await _channel.invokeMapMethod<String, dynamic>(
        'liveCaptureStatus',
        {'source': widget.source.name, 'kind': widget.kind},
      );
      if (!mounted || request != _request || next == null) return;
      final state = next['state'] as String? ?? 'idle';
      final recovery = next['canRecover'] == true;
      final elapsed = next['elapsed'] as int? ?? 0;
      if (state != _state || recovery != _recover || elapsed != _elapsed) {
        _elapsed = elapsed;
        setState(() {
          _state = state;
          _recover = recovery;
        });
      }
    } on PlatformException {
      // A failed poll cannot turn a recording into a successful one.
    } on MissingPluginException {
      // Android only.
    } finally {
      _reading = false;
    }
  }

  Future<void> _command(String command) async {
    if (_busy) return;
    ++_request;
    setState(() => _busy = true);
    var state = 'failed';
    try {
      state =
          await _channel.invokeMethod<String>('liveCaptureCommand', {
            'source': widget.source.name,
            'command': command,
            'kind': widget.kind,
          }) ??
          'failed';
    } on PlatformException {
      // The visible status remains failed.
    } on MissingPluginException {
      // The visible status remains failed.
    }
    if (!mounted) return;
    setState(() {
      _state = state;
      _busy = false;
      if (command == 'start') _elapsed = 0;
    });
    if (const {'disabled', 'wifiOnly', 'failed'}.contains(state)) {
      final message = switch (state) {
        'disabled' => '설정에서 녹음·녹화 기능을 켜 주세요.',
        'wifiOnly' => 'Wi-Fi에 연결한 뒤 다시 시도해 주세요.',
        _ => '요청을 처리하지 못했어요. 다시 시도해 주세요.',
      };
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audio = widget.kind == 'audio';
    final title = audio ? '녹음' : '녹화';
    final active = {'starting', 'reconnecting', 'audio', 'video'}.contains(_state);
    final available = !_busy && !{'busyOther', 'saving'}.contains(_state);
    final clock = Duration(seconds: _elapsed).toString().split('.').first;
    final status = switch (_state) {
      'starting' => '라이브 연결 중…',
      'reconnecting' => '방송 재연결 중 · 수신이 끊긴 구간은 빠질 수 있어요.',
      'audio' => '라이브 녹음 중 · $clock',
      'video' => '라이브 녹화 중 · $clock',
      'saving' => '파일 확인 및 저장 중…',
      'discarded' => '저장하지 않고 취소했어요.',
      'saved' => '저장 완료 · 보관함에서 확인',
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
          onPressed: available ? () => _command(active ? 'stop' : 'start') : null,
          icon: Icon(active ? Icons.stop : audio ? Icons.mic_none : Icons.videocam_outlined, size: 18),
          label: Text(active ? '$title 중지·저장' : '라이브 $title'),
          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
        ),
        if (_recover && !active)
          OutlinedButton(
            onPressed: available ? () => _command('recover') : null,
            child: Text('중단된 $title 복구'),
          ),
        if (status != null) Semantics(
          liveRegion: !active,
          child: Text(status, textAlign: TextAlign.center),
        ),
      ],
    );
  }
}
