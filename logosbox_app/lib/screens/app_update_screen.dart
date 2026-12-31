import '../widgets/mini_player_dock.dart';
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
  const AppUpdateScreen({
    super.key,
    this.updater,
    this.initialManifest,
    this.initialCurrentCode,
    this.initialCurrentName,
  });

  final AppUpdater? updater;
  final UpdateManifest? initialManifest;
  final int? initialCurrentCode;
  final String? initialCurrentName;

  @override
  State<AppUpdateScreen> createState() => _AppUpdateScreenState();
}

class _AppUpdateScreenState extends State<AppUpdateScreen> {
  late final AppUpdater _updater = widget.updater ?? AppUpdater();
  bool _checking = true;
  bool _downloading = false;
  bool _cancel = false;
  bool _showOlderChanges = false;
  UpdateManifest? _manifest;
  int _currentCode = 0;
  String _currentName = '';
  double? _progress;
  String? _status;

  @override
  void initState() {
    super.initState();
    unawaited(UpdateCheckSettings.load());
    if (widget.initialManifest != null) {
      _manifest = widget.initialManifest;
      _currentCode = widget.initialCurrentCode ?? 0;
      _currentName = widget.initialCurrentName ?? '';
      _checking = false;
    } else {
      unawaited(_check());
    }
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _status = null;
      _showOlderChanges = false;
    });
    try {
      final info = await _updater.native.buildInfo();
      final manifest = await _updater.fetchLatestManifest();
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
    final behind = m != null && _hasUpdate
        ? m.versionsBehind(
            currentVersionCode: _currentCode,
            currentVersionName: _currentName,
          )
        : 0;
    final sinceEntries = m != null && _hasUpdate
        ? m.changesSince(_currentName)
        : const <UpdateChangelogEntry>[];
    final olderEntries = m != null && _hasUpdate
        ? m.olderChanges(_currentName)
        : const <UpdateChangelogEntry>[];

    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(title: '업데이트 확인', onBack: () => Navigator.of(context).maybePop()),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                SanctuaryCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!_checking && m != null) ...[
                        SanctuaryStatusBadge(
                          key: const ValueKey('update-status-badge'),
                          label: _hasUpdate
                              ? (behind >= 1 ? '$behind개 버전 업데이트 있음' : '새 버전 있음')
                              : '최신 버전',
                          highlighted: _hasUpdate,
                          icon: _hasUpdate
                              ? Icons.system_update_alt_rounded
                              : Icons.check_circle_outline_rounded,
                        ),
                        const SizedBox(height: 8),
                      ],
                      Text(
                        _hasUpdate && m != null
                            ? '현재 버전 ${_currentName.isEmpty ? '-' : _currentName} → 새 버전 ${m.versionName}'
                            : '현재 버전 ${_currentName.isEmpty ? '' : _currentName}',
                        key: const ValueKey('update-version-compare'),
                        style: TextStyle(
                          color: c.ink,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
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
                      if (!_checking && _hasUpdate && m != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          m.resolvedDownloadUrl.isEmpty
                              ? '설치 파일은 아직 준비 중이에요.'
                              : behind >= 2
                                  ? '지금 앱보다 $behind개 버전이 더 나왔어요. 한 번에 최신 버전으로 올릴 수 있어요.'
                                  : '바로 직전 버전을 쓰고 있어요. 새 기능과 개선 사항이 준비됐어요.',
                          key: const ValueKey('update-behind-summary'),
                          style: TextStyle(color: c.secondary, fontSize: 13, height: 1.4),
                        ),
                      ],

                      // 5.26.226: highlight cumulative changes since current version
                      // when an update is available, without duplicating `notes`.
                      if (!_checking && _hasUpdate && m != null) ...[
                        if (sinceEntries.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            '업데이트하면 달라지는 점',
                            key: const ValueKey('update-changelog-title'),
                            style: TextStyle(color: c.ink, fontWeight: FontWeight.w800),
                          ),
                          for (final entry in sinceEntries) ...[
                            if (entry.version.isNotEmpty)
                              Padding(
                                key: ValueKey('update-since-version-${entry.version}'),
                                padding: const EdgeInsets.only(top: 6, bottom: 2),
                                child: Text(
                                  entry.version,
                                  style: TextStyle(
                                    color: c.accent,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            for (final ch in entry.changes)
                              Text('· $ch', style: TextStyle(color: c.ink, height: 1.4)),
                          ],
                        ] else if (m.notes.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            '업데이트하면 달라지는 점',
                            key: const ValueKey('update-changelog-title'),
                            style: TextStyle(color: c.ink, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          for (final n in m.notes)
                            Text('· $n', style: TextStyle(color: c.ink, height: 1.4)),
                        ],
                        if (olderEntries.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              key: const ValueKey('update-older-toggle'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                              ),
                              onPressed: () =>
                                  setState(() => _showOlderChanges = !_showOlderChanges),
                              icon: Icon(
                                _showOlderChanges
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                              ),
                              label: Text(
                                _showOlderChanges
                                    ? '이전 버전 기록 접기 (${olderEntries.length}개)'
                                    : '이전 버전 기록 보기 (${olderEntries.length}개)',
                              ),
                            ),
                          ),
                          if (_showOlderChanges) ...[
                            for (final entry in olderEntries) ...[
                              if (entry.version.isNotEmpty)
                                Padding(
                                  key: ValueKey('update-older-version-${entry.version}'),
                                  padding: const EdgeInsets.only(top: 6, bottom: 2),
                                  child: Text(
                                    entry.version,
                                    style: TextStyle(
                                      color: c.secondary,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              for (final ch in entry.changes)
                                Text('· $ch', style: TextStyle(color: c.secondary, height: 1.4)),
                            ],
                          ],
                        ],
                      ] else if (m != null) ...[
                        // Up-to-date: show version changelog (avoid duplicating notes when changelog exists).
                        if (m.changelog.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            '버전별 달라진 점',
                            key: const ValueKey('update-changelog-title'),
                            style: TextStyle(color: c.ink, fontWeight: FontWeight.w800),
                          ),
                          for (final entry in m.changelog) ...[
                            if (entry.version.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6, bottom: 2),
                                child: Text(
                                  entry.version,
                                  style: TextStyle(
                                    color: c.accent,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            for (final ch in entry.changes)
                              Text('· $ch', style: TextStyle(color: c.secondary, height: 1.4)),
                          ],
                        ] else if (m.notes.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final n in m.notes)
                            Text('· $n', style: TextStyle(color: c.secondary, height: 1.4)),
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
                    style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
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
                    style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: _checking || _downloading ? null : _check,
                    icon: MorphingIcon(
                      busy: _checking,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    label: const Text('다시 확인'),
                  ),
                if (_downloading)
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: () => setState(() => _cancel = true),
                    child: const Text('취소'),
                  ),
                if (m != null && m.browserUrl.isNotEmpty && (_hasUpdate || m.versionCode > _currentCode))
                  TextButton.icon(
                    key: const ValueKey('update-open-browser'),
                    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: _openBrowser,
                    icon: const Icon(Icons.open_in_browser_rounded),
                    label: const Text('브라우저로 받기'),
                  ),
                ValueListenableBuilder<bool>(
                  valueListenable: UpdateCheckSettings.autoCheckOnStart,
                  builder: (context, autoCheckOn, _) {
                    if (autoCheckOn) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        '시작할 때 자동 확인이 꺼져 있어요 · 설정에서 다시 켤 수 있어요',
                        key: const ValueKey('update-auto-check-off-notice'),
                        style: TextStyle(fontSize: 12.5, color: c.secondary, height: 1.4),
                      ),
                    );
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
