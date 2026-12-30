import 'dart:async';
import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/auto_download_service.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';

enum FeatureSettingsGroup { player }

Future<void> showFeatureSettingsSheet(BuildContext context, FeatureSettingsGroup group) {
  final state = AppStateScope.of(context);
  unawaited(state.refreshPlaybackSettings());
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Builder(builder: (context) {
            final s = AppStateScope.of(context);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '플레이어 기본 화면 방향',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: context.logos.ink),
                ),
                const SizedBox(height: 8),
                SanctuarySegmentBar<String>(
                  options: const [
                    SanctuarySegmentOption(value: 'auto', label: '자동'),
                    SanctuarySegmentOption(value: 'portrait', label: '세로'),
                    SanctuarySegmentOption(value: 'landscape', label: '가로'),
                  ],
                  selected: s.playbackSettings.orientation,
                  onChanged: (v) => s.updatePlaybackSetting('orientation', v),
                ),
              ],
            );
          }),
        ),
      );
    },
  );
}

/// Builder for the single auto-download switch in 보관함 ⋯.
class AutoDownloadMenuSwitch222 extends StatelessWidget {
  const AutoDownloadMenuSwitch222({super.key});

  @override
  Widget build(BuildContext context) {
    final svc = AutoDownloadService.instance;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.download_for_offline_outlined, size: 20),
      title: const Text('Wi-Fi 전용 자동 다운로드'),
      trailing: IgnorePointer(
        child: Switch.adaptive(value: svc.enabled, onChanged: (_) {}),
      ),
    );
  }
}
