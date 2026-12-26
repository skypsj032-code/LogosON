import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import 'sanctuary_widgets.dart';

/// 5.26.202: first-launch notification choice, shown once after the
/// `업데이트 안내` dialog has closed.
Future<void> maybeShowNotificationChoice(
  BuildContext context, {
  bool force = false,
}) async {
  final state = AppStateScope.maybeOf(context);
  if (state == null) return;
  final alerts = state.updates;
  if (!force && !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
    return;
  }
  await alerts.load();
  if (alerts.state.onboardingDone) return;
  if (!context.mounted) return;
  await showNotificationChoiceSheet(context, state);
}

Future<void> showNotificationChoiceSheet(BuildContext context, AppState state) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    useRootNavigator: true,
    builder: (_) => NotificationChoiceSheet(state: state),
  );
}

class NotificationChoiceSheet extends StatefulWidget {
  const NotificationChoiceSheet({super.key, required this.state});

  final AppState state;

  @override
  State<NotificationChoiceSheet> createState() => _NotificationChoiceSheetState();
}

class _NotificationChoiceSheetState extends State<NotificationChoiceSheet> {
  bool _news = true;
  bool _bulletin = true;
  bool _saving = false;

  Future<void> _start() async {
    if (_saving) return;
    setState(() => _saving = true);
    if (_news || _bulletin) {
      await widget.state.nativeBridge.requestNotificationPermission();
    }
    await widget.state.updates.completeOnboarding(news: _news, bulletin: _bulletin);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _later() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.state.updates.completeOnboarding(news: false, bulletin: false);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return SafeArea(
      child: Padding(
        key: const ValueKey('notification-choice-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const LogosSheetDragHandle(),
            Text(
              '새 소식 알림을 받아볼까요?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.ink),
            ),
            const SizedBox(height: 6),
            Text(
              '설정에서 언제든 바꿀 수 있어요.',
              style: TextStyle(fontSize: 13.5, color: c.secondary),
            ),
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              key: const ValueKey('notification-choice-news'),
              contentPadding: EdgeInsets.zero,
              title: const Text('교우소식 새 글 알림'),
              value: _news,
              onChanged: (v) => setState(() => _news = v),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('notification-choice-bulletin'),
              contentPadding: EdgeInsets.zero,
              title: const Text('교회주보 새 호 알림'),
              value: _bulletin,
              onChanged: (v) => setState(() => _bulletin = v),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('notification-choice-start'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _saving ? null : _start,
              child: const Text('이대로 시작'),
            ),
            TextButton(
              key: const ValueKey('notification-choice-later'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _saving ? null : _later,
              child: const Text('나중에 설정'),
            ),
          ],
        ),
      ),
    );
  }
}
