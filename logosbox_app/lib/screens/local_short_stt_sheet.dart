import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/network_guard.dart';
import '../theme/logos_tokens.dart';

/// 5.26.208: 1–3 minute local dictation with the built-in Android speech recognizer.
/// No API key is used.
Future<void> showLocalShortSttSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const LocalShortSttPanel(),
  );
}

class LocalShortSttPanel extends StatefulWidget {
  const LocalShortSttPanel({super.key});

  @override
  State<LocalShortSttPanel> createState() => _LocalShortSttPanelState();
}

class _LocalShortSttPanelState extends State<LocalShortSttPanel> {
  static const _native = MethodChannel('com.church.logosbox/native_engine');
  final List<String> _segments = [];
  String _partial = '';
  bool _listening = false;
  String? _message;
  Timer? _limit;
  int _seconds = 0;
  Timer? _ticker;

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  String get _text => [..._segments, if (_partial.isNotEmpty) _partial].join(' ').trim();

  @override
  void initState() {
    super.initState();
    FeatureEvents.onLocalStt = _onEvent;
  }

  void _onEvent(String method, Object? args) {
    if (!mounted) return;
    final text = (args ?? '').toString().trim();
    setState(() {
      switch (method) {
        case 'localSttPartial':
          _partial = text;
        case 'localSttFinal':
          if (text.isNotEmpty) _segments.add(text);
          _partial = '';
        case 'localSttError':
          _listening = false;
          _message = text == 'permission'
              ? '마이크 권한이 필요해요.'
              : '받아쓰기가 멈췄어요. 다시 시작해 주세요.';
      }
    });
  }

  Future<void> _start() async {
    if (!_android) {
      setState(() => _message = 'Android 기기에서 이용할 수 있어요.');
      return;
    }
    try {
      final granted = await _native.invokeMethod<bool>('requestMicPermission') ?? false;
      if (!granted) {
        setState(() => _message = '마이크를 허용해야 받아쓸 수 있어요.');
        return;
      }
      NetworkGuard.instance.start();
      final status = await _native.invokeMethod<String>('startLocalShortStt');
      if (!mounted) return;
      if (status != 'started') {
        setState(() => _message = '이 기기에서는 내장 받아쓰기를 사용할 수 없어요.');
        return;
      }
      setState(() {
        _listening = true;
        _message = null;
        _seconds = 0;
      });
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _seconds++);
      });
      _limit?.cancel();
      // Short notes: stop automatically after 3 minutes.
      _limit = Timer(const Duration(minutes: 3), () {
        if (mounted && _listening) unawaited(_stop());
      });
    } catch (_) {
      if (mounted) setState(() => _message = '받아쓰기를 시작하지 못했어요.');
    }
  }

  Future<void> _stop() async {
    _limit?.cancel();
    _ticker?.cancel();
    try {
      await _native.invokeMethod<bool>('stopLocalShortStt');
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _listening = false;
      if (_partial.isNotEmpty) {
        _segments.add(_partial);
        _partial = '';
      }
    });
  }

  @override
  void dispose() {
    _limit?.cancel();
    _ticker?.cancel();
    if (FeatureEvents.onLocalStt == _onEvent) FeatureEvents.onLocalStt = null;
    if (_listening) {
      unawaited(_native.invokeMethod<bool>('stopLocalShortStt').catchError((_) => false));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final text = _text;
    final mm = (_seconds ~/ 60).toString().padLeft(2, '0');
    final ss = (_seconds % 60).toString().padLeft(2, '0');
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        key: const ValueKey('local-short-stt-panel'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '짧은 기도·메모 받아쓰기 (무료·기기 내장)',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                ),
              ),
              IconButton(
                key: const ValueKey('local-short-stt-close'),
                tooltip: '닫기',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('API 키 없이 1~3분 정도의 짧은 기도나 메모를 받아써요. 3분이 되면 자동으로 멈춰요.',
              style: TextStyle(fontSize: 13, color: c.secondary, height: 1.35)),
          const SizedBox(height: 12),
          Container(
            constraints: const BoxConstraints(minHeight: 120, maxHeight: 260),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                text.isEmpty ? (_listening ? '듣고 있어요…' : '시작을 누르고 말씀해 주세요.') : text,
                key: const ValueKey('local-short-stt-text'),
                style: TextStyle(fontSize: 16, color: text.isEmpty ? c.secondary : c.ink, height: 1.45),
              ),
            ),
          ),
          if (_listening)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('받아쓰는 중 $mm:$ss', style: TextStyle(color: c.secondary)),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_message!, style: TextStyle(color: c.accent)),
            ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackButtons = constraints.maxWidth < 340 &&
                  MediaQuery.textScalerOf(context).scale(14) / 14 >= 1.4;
              final toggleBtn = FilledButton.icon(
                key: const ValueKey('local-short-stt-toggle'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _listening ? _stop : _start,
                icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded),
                label: Text(_listening ? '멈추기' : '시작'),
              );
              final copyBtn = OutlinedButton.icon(
                key: const ValueKey('local-short-stt-copy'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: text.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: text));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context)
                            ..clearSnackBars()
                            ..showSnackBar(const SnackBar(content: Text('받아쓴 내용을 복사했어요.')));
                        }
                      },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('복사'),
              );
              if (stackButtons) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    toggleBtn,
                    const SizedBox(height: 8),
                    copyBtn,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: toggleBtn),
                  const SizedBox(width: 10),
                  Expanded(child: copyBtn),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
