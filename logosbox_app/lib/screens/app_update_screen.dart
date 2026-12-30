import '../widgets/logos_motion.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_updater.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';

/// 5.26.208: "업데이트 확인" (Direct flavor only; never opened on Play Store).
class AppUpdateScreen extends StatefulWidget {
  const AppUpdateScreen({super.key, this.updater});

  final AppUpdater? updater;

  @override
  State<AppUpdateScreen> createState() => _AppUpdateScreenState();
}

class _AppUpdateScreenState extends State<AppUpdateScreen> {
  late final AppUpdater _updater = widget.updater ?? AppUpdater();
  bool _checking = true;
  bool _downloading = false;
  bool _cancel = false;
  UpdateManifest? _manifest;
  int _currentCode = 0;
  String _currentName = '';
  double? _progress;
  String? _status;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _status = null;
    });
    try {
      final info = await _updater.native.buildInfo();
      final manifest = await _updater.fetchManifest();
      if (!mounted) return;
      setState(() {
        _currentCode = (info['versionCode'] as num?)?.toInt() ?? 0;
        _currentName = (info['versionName'] ?? '').toString();
        _manifest = manifest;
        _checking = false;
        if (manifest == null) _status = '업데이트 정보를 불러오지 못했어요. 인터넷 연결을 확인해 주세요.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _status = '업데이트 정보를 불러오지 못했어요. 인터넷 연결과 앱 상태를 확인해 주세요.';
      });
    }
  }

  bool get _hasUpdate {
    final m = _manifest;
    return m != null && _currentCode > 0 && m.isNewerThan(_currentCode);
  }

  Future<void> _openBrowser() async {
    final url = _manifest?.browserUrl ?? '';
    if (url.isEmpty) return;
    try {
      final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        setState(() => _status = '브라우저를 열지 못했어요. 기본 브라우저 앱을 확인해 주세요.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _status = '브라우저를 열지 못했어요. 기본 브라우저 앱을 확인해 주세요.');
      }
    }
  }

  Future<void> _update() async {
    final m = _manifest;
    if (m == null) return;
    setState(() {
      _downloading = true;
      _cancel = false;
      _progress = null;
      _status = '새 버전을 받는 중…';
    });
    final outcome = await _updater.download(
      m,
      isCancelled: () => _cancel,
      onProgress: (received, total) {
        if (!mounted) return;
        setState(() => _progress = total != null && total > 0 ? received / total : null);
      },
    );
    if (!mounted) return;
    if (!outcome.ok) {
      setState(() {
        _downloading = false;
        _status = outcome.status == 'cancelled' ? '업데이트를 취소했어요.' : outcome.message;
      });
      return;
    }
    final result = await _updater.install(outcome.path!);
    if (!mounted) return;
    switch (result) {
      case UpdateInstallResult.started:
        setState(() {
          _downloading = false;
          _status = '설치 화면이 열렸어요. 설치를 눌러 주세요.';
        });
      case UpdateInstallResult.needsPermission:
        setState(() {
          _downloading = false;
          _status = '이 앱의 설치 허용을 켠 뒤 다시 업데이트를 눌러 주세요.';
        });
        await _updater.native.openInstallPermissionSettings();
      case UpdateInstallResult.fallbackBrowser:
      case UpdateInstallResult.unavailable:
        setState(() {
          _downloading = false;
          _status = '앱 안에서 설치하지 못해 브라우저로 받을게요.';
        });
        await _openBrowser();
      case UpdateInstallResult.blocked:
        setState(() {
          _downloading = false;
          _status = '이 버전에서는 앱 안 업데이트를 사용할 수 없어요.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final m = _manifest;
    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(title: '업데이트 확인', onBack: () => Navigator.of(context).maybePop()),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SanctuaryCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          _hasUpdate && m != null
                              ? '현재 버전 ${_currentName.isEmpty ? '-' : _currentName} → 새 버전 ${m.versionName}'
                              : '현재 버전 ${_currentName.isEmpty ? '' : _currentName}',
                          key: const ValueKey('update-version-compare'),
                          style: TextStyle(color: c.ink, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      if (_checking)
                        Text('업데이트 정보를 확인하는 중…', style: TextStyle(color: c.secondary))
                      else if (m != null)
                        Text(
                          _hasUpdate
                              ? '새 버전 ${m.versionName} 이 있어요.'
                              : (m.resolvedDownloadUrl.isEmpty && m.versionCode > _currentCode
                                  ? '새 버전 소식은 있지만 설치 파일은 아직 준비 중이에요.'
                                  : '최신 버전을 사용하고 있어요.'),
                          key: const ValueKey('update-status-text'),
                          style: TextStyle(color: c.ink),
                        ),
                      if (m != null && m.notes.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        for (final n in m.notes)
                          Text('· $n', style: TextStyle(color: c.secondary, height: 1.4)),
                      ],

                      // 5.26.208: version-by-version changelog from update.json.
                      if (m != null && m.changelog.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text('버전별 달라진 점',
                            key: const ValueKey('update-changelog-title'),
                            style: TextStyle(color: c.ink, fontWeight: FontWeight.w800)),
                        for (final entry in m.changelog) ...[
                          if (entry.version.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6, bottom: 2),
                              child: Text(entry.version,
                                  style: TextStyle(color: c.accent, fontWeight: FontWeight.w800)),
                            ),
                          for (final ch in entry.changes)
                            Text('· $ch', style: TextStyle(color: c.secondary, height: 1.4)),
                        ],
                      ],
                    ],
                  ),
                ),
                if (_downloading) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: _progress),
                ],
                if (_status != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(_status!, style: TextStyle(color: c.ink)),
                  ),
                const SizedBox(height: 14),
                if (_hasUpdate && m!.resolvedDownloadUrl.isNotEmpty)
                  FilledButton.icon(
                    key: const ValueKey('update-download-install'),
                    onPressed: _downloading ? null : _update,
                    icon: MorphingIcon(
                      busy: _downloading,
                      icon: const Icon(Icons.system_update_alt_rounded),
                    ),
                    label: Text(_downloading ? '받는 중…' : '업데이트'),
                  )
                else
                  OutlinedButton.icon(
                    key: const ValueKey('update-recheck'),
                    onPressed: _checking || _downloading ? null : _check,
                    icon: MorphingIcon(
                      busy: _checking,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    label: const Text('다시 확인'),
                  ),
                if (_downloading)
                  TextButton(
                    onPressed: () => setState(() => _cancel = true),
                    child: const Text('취소'),
                  ),
                if (m != null && m.browserUrl.isNotEmpty && (_hasUpdate || m.versionCode > _currentCode))
                  TextButton.icon(
                    key: const ValueKey('update-open-browser'),
                    onPressed: _openBrowser,
                    icon: const Icon(Icons.open_in_browser_rounded),
                    label: const Text('브라우저로 받기'),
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
