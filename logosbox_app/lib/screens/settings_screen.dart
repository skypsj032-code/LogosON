import '../widgets/mini_player_dock.dart';
import '../services/drive_backup_sync_214.dart';
import '../widgets/whats_new_dialog.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/backup_codec.dart';
import '../services/backup_service.dart';

import '../data/models.dart';
import 'dart:async';

import '../services/app_state.dart';
import '../services/app_updater.dart';
import '../services/drive_sync_settings_214.dart';
import '../services/audio_preferences_209.dart';
import '../services/easy_mode.dart';
import '../services/universal_preferences.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/app_guide_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _iconStyle = 'record';
  bool _directUpdateSupported = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppStateScope.of(context);
    await state.refreshPlaybackSettings();
    final icon = await state.nativeBridge.getLauncherIcon();
    await UpdateCheckSettings.load();
    const updaterNative = UpdaterNative();
    final dist = await updaterNative.distribution();
    final buildInfo = await updaterNative.buildInfo();
    final infoDist = buildInfo['distribution']?.toString();
    final directAllowed = updaterAllowedForDistribution(dist) &&
        updaterAllowedForPackage(buildInfo['packageName']?.toString()) &&
        (infoDist == null || infoDist.isEmpty || updaterAllowedForDistribution(infoDist));
    if (mounted) {
      setState(() {
        _iconStyle = icon;
        _directUpdateSupported = directAllowed;
      });
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }


  Future<void> _backupData() async {
    final state = AppStateScope.of(context);
    try {
      final json = await buildBackupJson(state);
      final result = await state.nativeBridge.saveBackupFile(backupFileName(), json);
      if (result == 'cancelled') return;
      if (result == 'saved') {
        _toast('백업 파일을 만들었어요.');
        return;
      }
      // No system file sheet on this device: keep a copy on the clipboard.
      await Clipboard.setData(ClipboardData(text: json));
      _toast('백업 내용을 클립보드에 복사했어요.');
    } catch (_) {
      _toast('백업 파일을 만들지 못했어요.');
    }
  }

  Future<String?> _pasteBackupText() async {
    final ctrl = TextEditingController();
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      if (clip?.text != null && clip!.text!.trim().startsWith('{')) ctrl.text = clip.text!;
    } catch (_) {}
    if (!mounted) {
      ctrl.dispose();
      return null;
    }
    final text = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('백업 내용 붙여넣기'),
        content: TextField(
          key: const ValueKey('backup-paste-field'),
          controller: ctrl,
          minLines: 4,
          maxLines: 10,
          decoration: const InputDecoration(hintText: '백업 내용을 붙여 넣어 주세요'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(d, ctrl.text), child: const Text('불러오기')),
        ],
      ),
    );
    ctrl.dispose();
    return text;
  }

  Future<void> _restoreData() async {
    final state = AppStateScope.of(context);
    final picked = await state.nativeBridge.pickBackupFile();
    if (picked.status == 'cancelled') return;
    if (picked.status == 'error') {
      _toast('백업 파일을 읽지 못했어요. 파일을 다시 선택해 주세요.');
      return;
    }
    String? text = picked.content;
    if (picked.status != 'picked') {
      text = await _pasteBackupText();
      if (text == null) return;
    }
    BackupData data;
    try {
      data = parseBackup(text ?? '');
    } on BackupFormatException {
      _toast('올바른 로고스온 백업 파일이 아니에요.');
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('백업 복원'),
        content: Text(restoreConfirmMessage(data)),
        actions: [
          TextButton(
            key: const ValueKey('backup-restore-cancel'),
            onPressed: () => Navigator.pop(d, false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('backup-restore-confirm'),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('복원하기'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    bool restored;
    try {
      restored = await restoreBackup(state, data);
    } catch (_) {
      _toast('복원 중 오류가 발생했어요. 데이터를 확인한 후 다시 시도해 주세요.');
      return;
    }
    if (restored) {
      final icon = await state.nativeBridge.getLauncherIcon();
      if (mounted) setState(() => _iconStyle = icon);
      _toast('백업 데이터를 복원했어요.');
    } else {
      final failed = lastBackupRollbackFailures;
      _toast(
        failed.isEmpty
            ? '백업 데이터를 복원하지 못했어요.'
            : '복원하지 못했고, 일부 항목을 되돌리지 못했어요: ${failed.join(', ')}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final c = context.logos;
    final isAndroid = state.capabilities.sdkInt >= 24;
    final showDarkDividers = c.canvas == const Color(0xFF000000) &&
        c.surface == c.canvas;

    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '설정',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SanctuarySectionHeader(
                          key: ValueKey('settings-section-display'),
                          title: '화면',
                          compact: true,
                        ),
                        SanctuaryCard(
                          tone: SanctuaryCardTone.tonal,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '화면 테마',
                                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.ink),
                              ),
                              const SizedBox(height: 10),
                              SanctuarySegmentBar<AppThemePreference>(
                                options: AppThemePreference.values
                                    .map((m) => SanctuarySegmentOption(value: m, label: m.label))
                                    .toList(growable: false),
                                selected: state.themeMode,
                                onChanged: state.setThemeMode,
                              ),
                              if (showDarkDividers) const Divider(height: 1),
                              AnimatedBuilder(
                                animation: AudioPreferences209.instance,
                                builder: (context, _) => SwitchListTile(
                                  key: const ValueKey('settings-oled-worship'),
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('검정 OLED 예배 모드'),
                                  
                                  value: AudioPreferences209.instance.oledWorship,
                                  onChanged: (v) => AudioPreferences209.instance.setOledWorship(v),
                                ),
                              ),
                              if (showDarkDividers) const Divider(height: 1),
                              ValueListenableBuilder<bool>(
                                valueListenable: EasyModeSettings.enabled,
                                builder: (context, easyOn, _) => SwitchListTile.adaptive(
                                  key: const ValueKey('settings-easy-mode'),
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('쉬운 화면 모드'),
                                  subtitle: const Text('글자와 버튼을 크게 보여 줘요'),
                                  value: easyOn,
                                  onChanged: (v) => unawaited(EasyModeSettings.set(v)),
                                ),
                              ),
                              if (showDarkDividers) const Divider(height: 1),
                              ValueListenableBuilder<bool>(
                                valueListenable: UniversalPreferences.highContrast,
                                builder: (context, hcOn, _) => SwitchListTile.adaptive(
                                  key: const ValueKey('settings-high-contrast'),
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('고대비 화면'),
                                  
                                  value: hcOn,
                                  onChanged: (v) => unawaited(UniversalPreferences.setHighContrast(v)),
                                ),
                              ),
                              if (showDarkDividers) const Divider(height: 1),
                              ValueListenableBuilder<bool>(
                                valueListenable: UniversalPreferences.reduceMotion,
                                builder: (context, rmOn, _) => SwitchListTile.adaptive(
                                  key: const ValueKey('settings-reduce-motion'),
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('움직임 줄이기'),
                                  
                                  value: rmOn,
                                  onChanged: (v) => unawaited(UniversalPreferences.setReduceMotion(v)),
                                ),
                              ),
                              if (isAndroid) ...[
                                if (showDarkDividers)
                                  const Divider(height: 1),
                                const SizedBox(height: 8),
                                Text(
                                  '앱 아이콘',
                                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.ink),
                                ),
                                const SizedBox(height: 8),
                                SanctuarySegmentBar<String>(
                                  options: const [
                                    SanctuarySegmentOption(value: 'record', label: '녹화 표시 (기본)'),
                                    SanctuarySegmentOption(value: 'original', label: '원본 스타일'),
                                  ],
                                  selected: _iconStyle,
                                  onChanged: (next) async {
                                    final ok = await state.nativeBridge.setLauncherIcon(next);
                                    if (ok && mounted) {
                                      setState(() => _iconStyle = next);
                                      _toast('홈 화면 앱 아이콘을 변경했어요.');
                                    } else {
                                      _toast('아이콘을 변경하지 못했어요.');
                                    }
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),

                        const SanctuarySectionHeader(
                          key: ValueKey('settings-section-other'),
                          title: '기타',
                          compact: true,
                        ),
                        SanctuaryCard(
                          tone: SanctuaryCardTone.tonal,
                          child: Column(
                            children: [
                              ValueListenableBuilder<bool>(
                                valueListenable: UniversalPreferences.dataSaver,
                                builder: (context, saverOn, _) => SwitchListTile.adaptive(
                                  key: const ValueKey('settings-data-saver'),
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('데이터·배터리 절약 모드'),
                                  subtitle: const Text('미리보기 끄고 듣기 모드로 열어요'),
                                  value: saverOn,
                                  onChanged: (v) => unawaited(UniversalPreferences.setDataSaver(v)),
                                ),
                              ),

                              if (showDarkDividers && isAndroid)
                                const Divider(height: 1),
                              if (isAndroid)
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('익명 사용 통계 · 검색 순위 참여'),
                                  value: state.playbackSettings.usageStatsSend,
                                  onChanged: (v) => state.updatePlaybackSetting('usage_stats_send', v),
                                ),
                              if (showDarkDividers && isAndroid && _directUpdateSupported)
                                const Divider(height: 1),
                              if (isAndroid && _directUpdateSupported)
                                ValueListenableBuilder<bool>(
                                  valueListenable: UpdateCheckSettings.autoCheckOnStart,
                                  builder: (context, autoCheckOn, _) => SwitchListTile.adaptive(
                                    key: const ValueKey('settings-auto-update-check'),
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text('앱 시작 시 업데이트 자동 확인'),
                                    subtitle: const Text('새 버전이 있으면 시작할 때 바로 알려 드려요'),
                                    value: autoCheckOn,
                                    onChanged: (v) =>
                                        unawaited(UpdateCheckSettings.setAutoCheckOnStart(v)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (isAndroid) ...[
                          SanctuaryMenuGroup(
                            children: [
                              SanctuaryMenuRow(
                                key: const ValueKey('backup-export-row'),
                                icon: Icons.upload_file_rounded,
                                title: '데이터 백업하기',
                                
                                onTap: _backupData,
                              ),
                              SanctuaryMenuRow(
                                key: const ValueKey('backup-import-row'),
                                icon: Icons.download_for_offline_outlined,
                                title: '백업 파일 복원하기',
                                
                                onTap: _restoreData,
                              ),
                            ],
                          ),

                          const _DriveSyncCard222(),
                          const SizedBox(height: 10),
                        ],
                        SanctuaryMenuGroup(
                          children: [
                            if (isAndroid)
                                  SanctuaryMenuRow(
                                    icon: Icons.restart_alt_rounded,
                                    title: '모든 설정 초기화',
                                    onTap: () async {
                                      final ok = await showDialog<bool>(
                                        context: context,
                                        builder: (d) => AlertDialog(
                                          title: const Text('설정 초기화'),
                                          content: const Text('앱 설정을 기본값으로 되돌릴까요? 저장한 영상·녹음은 지워지지 않아요.'),
                                          actions: [
                                            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('취소')),
                                            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('초기화')),
                                          ],
                                        ),
                                      );
                                      if (ok != true || !mounted) return;
                                      final resetOk = await state.nativeBridge.resetAppSettings();
                                      if (resetOk) {
                                        await state.refreshPlaybackSettings();
                                        await state.resetHomeLayout();
                                        await state.setAmbientPlayerBg(false);
                                        await UpdateCheckSettings.reset();
                                        _toast('설정을 기본값으로 되돌렸어요.');
                                      } else {
                                        _toast('설정을 초기화하지 못했어요.');
                                      }
                                    },
                                  ),

                            SanctuaryMenuRow(
                              key: const ValueKey('settings-version-row'),
                              icon: Icons.info_outline_rounded,
                              title: state.appVersion.isNotEmpty
                                  ? '버전 ${state.appVersion}'
                                  : '버전 $kCurrentReleaseVersion',
                              onTap: () => _showAppInfo(isAndroid),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  Future<void> _showAppInfo(bool isAndroid) async {
    final state = AppStateScope.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(title: const Text('앱 사용법 다시 보기'), onTap: () => Navigator.pop(sheet, 'guide')),
              if (isAndroid) ...[
                ListTile(title: const Text('기본 설정 안내 다시 보기'), onTap: () => Navigator.pop(sheet, 'setup')),
                ListTile(title: const Text('오류 로그 보내기'), onTap: () => Navigator.pop(sheet, 'share')),
                ListTile(title: const Text('오류 로그 지우기'), onTap: () => Navigator.pop(sheet, 'clearLog')),
              ],
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'guide':
        await showAppGuide(context, state);
      case 'setup':
        await state.nativeBridge.openSetupGuide();
      case 'share':
        final ok = await state.nativeBridge.shareAppLog();
        if (!ok) _toast('오류 로그를 공유하지 못했어요.');
      case 'clearLog':
        final ok = await state.nativeBridge.clearAppLog();
        _toast(ok ? '오류 로그를 지웠어요.' : '오류 로그를 지우지 못했어요.');
    }
  }
}

class _DriveSyncCard222 extends StatefulWidget {
  const _DriveSyncCard222();
  @override
  State<_DriveSyncCard222> createState() => _DriveSyncCard222State();
}

class _DriveSyncCard222State extends State<_DriveSyncCard222> {
  final DriveBackupSync214 _sync = DriveBackupSync214();
  late final Future<bool> _configured = _check();

  Future<bool> _check() async {
    try {
      return await _sync.isConfigured();
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _configured,
    builder: (context, snapshot) {
      if (snapshot.data != true) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: SanctuaryCard(
          tone: SanctuaryCardTone.tonal,
          child: DriveSyncSettingsTile214(sync: _sync),
        ),
      );
    },
  );
}

