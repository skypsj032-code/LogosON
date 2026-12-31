import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/app_update_screen.dart';
import '../services/app_updater.dart';
import '../theme/logos_tokens.dart';
import 'sanctuary_widgets.dart';

bool _startupUpdateCheckedThisSession = false;

@visibleForTesting
void resetStartupUpdateCheckForTest() {
  _startupUpdateCheckedThisSession = false;
}

enum _StartupUpdateAction { updateNow, openBrowser, later, disableAutoCheck }

/// 5.26.226: 1st-priority startup update check (Direct APK only).
/// Returns `true` when the user chose to proceed with updating so callers can
/// avoid chaining lower-priority startup dialogs (app guide / what's new).
/// Silently returns `false` on tests (unless [forceInTest]), Play Store builds,
/// disabled preference, up-to-date installs, or any network/timeout error.
Future<bool> maybeShowStartupUpdatePrompt(
  BuildContext context, {
  AppUpdater? updater,
  bool forceInTest = false,
  Duration timeout = const Duration(seconds: 6),
  Future<bool> Function(Uri uri)? openExternalUrl,
}) async {
  if (!forceInTest && !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
    return false;
  }
  if (_startupUpdateCheckedThisSession) return false;
  _startupUpdateCheckedThisSession = true;

  try {
    final activeUpdater = updater ?? AppUpdater();
    final distribution = await activeUpdater.native.distribution();
    if (!updaterAllowedForDistribution(distribution)) return false;

    final autoCheckEnabled = await UpdateCheckSettings.load();
    if (!autoCheckEnabled) return false;

    final info = await activeUpdater.native.buildInfo();
    final packageName = info['packageName']?.toString();
    final infoDistribution = info['distribution']?.toString();
    if (!updaterAllowedForPackage(packageName) ||
        (infoDistribution != null &&
            infoDistribution.isNotEmpty &&
            !updaterAllowedForDistribution(infoDistribution))) {
      return false;
    }

    final currentCode = (info['versionCode'] as num?)?.toInt() ?? 0;
    final currentName = (info['versionName'] ?? '').toString().trim();
    if (currentCode <= 0) return false;

    final manifest = await activeUpdater.fetchLatestManifest(timeout: timeout);
    if (manifest == null || !manifest.isNewerThan(currentCode)) return false;
    if (!context.mounted) return false;

    final action = await _showStartupUpdateDialog(
      context,
      manifest: manifest,
      currentCode: currentCode,
      currentName: currentName,
    );

    if (action == _StartupUpdateAction.updateNow) {
      if (!context.mounted) return true;
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => AppUpdateScreen(
              updater: activeUpdater,
              initialManifest: manifest,
              initialCurrentCode: currentCode,
              initialCurrentName: currentName,
            ),
          ),
        ),
      );
      return true;
    }

    if (action == _StartupUpdateAction.openBrowser) {
      final url = manifest.browserUrl;
      if (url.isNotEmpty) {
        try {
          final uri = Uri.parse(url);
          final launcher = openExternalUrl ??
              (u) => launchUrl(u, mode: LaunchMode.externalApplication);
          await launcher(uri);
        } catch (_) {}
      }
      return true;
    }

    if (action == _StartupUpdateAction.disableAutoCheck) {
      await UpdateCheckSettings.setAutoCheckOnStart(false);
      if (context.mounted) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger
          ?..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: const Text(
                '시작할 때 자동 확인을 껐어요. 설정에서 다시 켤 수 있어요.',
              ),
              action: SnackBarAction(
                label: '되돌리기',
                onPressed: () {
                  unawaited(UpdateCheckSettings.setAutoCheckOnStart(true));
                },
              ),
            ),
          );
      }
      return false;
    }

    return false;
  } catch (_) {
    return false;
  }
}

Future<_StartupUpdateAction?> _showStartupUpdateDialog(
  BuildContext context, {
  required UpdateManifest manifest,
  required int currentCode,
  required String currentName,
}) {
  return showDialog<_StartupUpdateAction>(
    context: context,
    builder: (dialogContext) => _StartupUpdateAlertDialog(
      manifest: manifest,
      currentCode: currentCode,
      currentName: currentName,
    ),
  );
}

class _StartupUpdateAlertDialog extends StatelessWidget {
  const _StartupUpdateAlertDialog({
    required this.manifest,
    required this.currentCode,
    required this.currentName,
  });

  final UpdateManifest manifest;
  final int currentCode;
  final String currentName;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxDialogHeight = (screenHeight * 0.8).clamp(240.0, 680.0);
    final behind = manifest.versionsBehind(
      currentVersionCode: currentCode,
      currentVersionName: currentName,
    );
    final currentLabel = currentName.trim().isEmpty ? '-' : currentName.trim();
    final latestLabel = manifest.versionName.trim().isEmpty
        ? '${manifest.versionCode}'
        : manifest.versionName.trim();
    final hasDirectApk = manifest.resolvedDownloadUrl.isNotEmpty;
    final canOpenBrowserOnly = !hasDirectApk && manifest.browserUrl.isNotEmpty;
    final badgeLabel = behind >= 1 ? '$behind개 버전 업데이트 있음' : '새 버전 있음';
    final summaryText = !hasDirectApk
        ? '새 버전이 안내되었지만 설치 파일은 아직 준비 중이에요.'
        : behind >= 2
            ? '지금 앱보다 $behind개 버전이 더 나왔어요. 한 번에 최신 버전으로 올릴 수 있어요.'
            : '바로 직전 버전을 쓰고 있어요. 새 기능과 개선 사항이 준비됐어요.';
    final changes = manifest.changesSince(currentName);

    final header = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            '새 업데이트가 있어요',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: c.ink,
              height: 1.3,
            ),
          ),
        ),
        const SizedBox(height: 8),
        SanctuaryStatusBadge(
          key: const ValueKey('startup-update-badge'),
          label: badgeLabel,
          highlighted: true,
          icon: Icons.system_update_alt_rounded,
        ),
        const SizedBox(height: 10),
        Text(
          '현재 $currentLabel → 최신 $latestLabel',
          key: const ValueKey('startup-update-version-compare'),
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: c.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
            height: 1.35,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          summaryText,
          key: const ValueKey('startup-update-summary'),
          style: TextStyle(
            fontSize: 13,
            color: c.secondary,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        Divider(height: 1, color: c.separator),
      ],
    );

    final changesContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(
          '업데이트 이후 달라지는 점',
          key: const ValueKey('startup-update-changes-title'),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: c.ink,
          ),
        ),
        const SizedBox(height: 8),
        if (changes.isEmpty)
          Text(
            '세부 변경 내용은 업데이트 화면에서 확인할 수 있어요.',
            style: TextStyle(fontSize: 13.5, color: c.secondary, height: 1.4),
          )
        else
          for (final entry in changes) ...[
            if (entry.version.isNotEmpty)
              Padding(
                key: ValueKey('startup-update-version-${entry.version}'),
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Text(
                  entry.version,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: c.accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            for (final line in entry.changes)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '·  ',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: c.accent,
                        height: 1.4,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        line,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: c.ink,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        const SizedBox(height: 8),
      ],
    );

    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: 1, color: c.separator),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('startup-update-now'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          onPressed: () => Navigator.of(context).pop(
            canOpenBrowserOnly
                ? _StartupUpdateAction.openBrowser
                : _StartupUpdateAction.updateNow,
          ),
          icon: Icon(
            canOpenBrowserOnly
                ? Icons.open_in_browser_rounded
                : Icons.system_update_alt_rounded,
          ),
          label: Text(
            canOpenBrowserOnly ? '브라우저로 받기' : '지금 업데이트',
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const ValueKey('startup-update-later'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          onPressed: () => Navigator.of(context).pop(_StartupUpdateAction.later),
          child: const Text('나중에', textAlign: TextAlign.center),
        ),
        const SizedBox(height: 4),
        TextButton(
          key: const ValueKey('startup-update-disable'),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          onPressed: () => Navigator.of(context).pop(_StartupUpdateAction.disableAutoCheck),
          child: const Text('시작할 때 자동 확인 끄기', textAlign: TextAlign.center),
        ),
      ],
    );

    return AlertDialog(
      key: const ValueKey('startup-update-dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      contentPadding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: maxDialogHeight,
        ),
        child: SizedBox(
          width: double.maxFinite,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              if (textScale > 1.35 || constraints.maxHeight < 480) {
                return SingleChildScrollView(
                  key: const ValueKey('startup-update-changes-scroll'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      changesContent,
                      actions,
                    ],
                  ),
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  Flexible(
                    child: SingleChildScrollView(
                      key: const ValueKey('startup-update-changes-scroll'),
                      child: changesContent,
                    ),
                  ),
                  actions,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
