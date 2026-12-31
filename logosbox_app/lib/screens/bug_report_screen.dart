import '../widgets/mini_player_dock.dart';
import '../widgets/logos_motion.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/bug_report_service.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';

/// 5.26.208: anonymous bug report screen (no personal email anywhere).
class BugReportScreen extends StatefulWidget {
  const BugReportScreen({super.key, this.openedByShake = false, this.service});

  final bool openedByShake;
  final BugReportService? service;

  @override
  State<BugReportScreen> createState() => _BugReportScreenState();
}

class _BugReportScreenState extends State<BugReportScreen> {
  late final BugReportService _service = widget.service ?? BugReportService();
  final TextEditingController _desc = TextEditingController();
  Map<String, dynamic>? _report;
  bool _shake = false;
  bool _sending = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    unawaited(BugReportService.shakeEnabled().then((v) {
      if (mounted) setState(() => _shake = v);
    }));
  }

  Future<void> _refresh() async {
    final report = await _service.buildReport(description: _desc.text);
    if (mounted) setState(() => _report = report);
  }

  @override
  void dispose() {
    _desc.dispose();
    super.dispose();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _copy() async {
    final report = await _service.buildReport(description: _desc.text);
    await Clipboard.setData(ClipboardData(text: _service.pretty(report)));
    _snack('제보 내용을 복사했어요. 개인정보와 키는 지워진 상태예요.');
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final report = await _service.buildReport(description: _desc.text);
    if (mounted) setState(() => _report = report);
    final sent = await _service.submit(report);
    if (sent) {
      if (mounted) setState(() => _status = '제보를 보냈어요. 감사합니다.');
    } else {
      var opened = false;
      try {
        opened = await launchUrl(_service.issueUrl(report), mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      }
      if (!opened) {
        await Clipboard.setData(ClipboardData(text: _service.pretty(report)));
      }
      if (mounted) {
        setState(() => _status = opened
            ? '제보 페이지를 열었어요. 내용을 확인하고 등록해 주세요.'
            : '제보 내용을 복사했어요. 붙여넣어 전달해 주세요.');
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final report = _report;
    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(title: '오류 제보', onBack: () => Navigator.of(context).maybePop()),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                if (widget.openedByShake)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text('흔들기로 제보 화면을 열었어요.',
                        style: TextStyle(color: c.secondary, fontSize: 13)),
                  ),
                Text(
                  '어떤 문제가 있었는지 적어 주세요. 아래 기기 정보가 함께 담기며, API 키와 이메일 주소는 자동으로 지워져요.',
                  style: TextStyle(color: c.ink, fontSize: 14, height: 1.4),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('bug-report-description'),
                  controller: _desc,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    hintText: '예: 설교 영상을 누르면 재생이 멈춰요',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                SanctuaryCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('함께 보내는 정보',
                          style: TextStyle(fontWeight: FontWeight.w700, color: c.ink)),
                      const SizedBox(height: 6),
                      SelectableText(
                        report == null ? '불러오는 중…' : _service.pretty(report),
                        key: const ValueKey('bug-report-preview'),
                        style: TextStyle(fontSize: 12, color: c.secondary, height: 1.35),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('bug-report-copy'),
                        onPressed: _copy,
                        icon: const Icon(Icons.copy_rounded),
                        label: const Text('복사'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('bug-report-send'),
                        onPressed: _sending ? null : _send,
                        icon: MorphingIcon(
                          busy: _sending,
                          icon: const Icon(Icons.send_rounded),
                        ),
                        label: Text(_sending ? '보내는 중…' : '제보 보내기'),
                      ),
                    ),
                  ],
                ),
                if (_status != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(_status!, style: TextStyle(color: c.ink)),
                  ),
                const SizedBox(height: 16),
                SwitchListTile.adaptive(
                  key: const ValueKey('bug-report-shake-toggle'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('휴대폰을 흔들어 제보 열기'),
                  subtitle: const Text('앱을 쓰는 중 휴대폰을 흔들면 이 화면이 열려요.'),
                  value: _shake,
                  onChanged: (v) async {
                    setState(() => _shake = v);
                    await BugReportService.setShakeEnabled(v);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}
