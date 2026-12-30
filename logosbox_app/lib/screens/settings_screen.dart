import '../widgets/tab_swipe_navigation.dart';
import '../services/auto_download_service.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/backup_codec.dart';
import '../services/backup_service.dart';

import '../data/models.dart';
import 'dart:async';

import '../services/app_state.dart';
import '../services/worship_reminder_213.dart';
import '../services/drive_sync_settings_214.dart';
import '../services/audio_preferences_209.dart';
import '../services/catalog_cache_service.dart';
import '../services/easy_mode.dart';
import '../services/network_guard.dart';
import '../services/universal_preferences.dart';
import '../widgets/confirm_dialog.dart';
import '../services/church_update_alerts.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/app_guide_screen.dart';
import 'home_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _iconStyle = 'record';
  bool _showAdvanced = false;
  bool _warnCellular = false;
  CatalogCacheStats? _cacheStats;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppStateScope.of(context);
    await state.refreshPlaybackSettings();
    final icon = await state.nativeBridge.getLauncherIcon();
    final warn = await NetworkGuard.instance.warnOnCellular();
    final cacheStats = await SermonArchiveDiskCache.stats();
    if (mounted) {
      setState(() {
        _warnCellular = warn;
        _cacheStats = cacheStats;
      });
    }
    if (mounted) setState(() => _iconStyle = icon);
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
    final s = state.playbackSettings;
    final c = context.logos;
    final isAndroid = state.capabilities.sdkInt >= 24;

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
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SanctuarySectionHeader(
                          key: ValueKey('settings-section-display'),
                          title: '화면 · 홈',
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
                              AnimatedBuilder(
                                animation: AudioPreferences209.instance,
                                builder: (context, _) => SwitchListTile(
                                  key: const ValueKey('settings-oled-worship'),
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('검정 OLED 예배 모드'),
                                  subtitle: const Text('배경을 완전한 검정으로 바꿔 눈부심을 줄여요'),
                                  value: AudioPreferences209.instance.oledWorship,
                                  onChanged: (v) => AudioPreferences209.instance.setOledWorship(v),
                                ),
                              ),
                              ValueListenableBuilder<bool>(
                                valueListenable: EasyModeSettings.enabled,
                                builder: (context, easyOn, _) => SwitchListTile.adaptive(
                                  key: const ValueKey('settings-easy-mode'),
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('쉬운 화면 모드'),
                                  subtitle: const Text('글자와 버튼을 크고 간결하게 보여 드려요'),
                                  value: easyOn,
                                  onChanged: (v) => unawaited(EasyModeSettings.set(v)),
                                ),
                              ),
                              SwitchListTile.adaptive(
                                key: const ValueKey('settings-warn-cellular'),
                                contentPadding: EdgeInsets.zero,
                                title: const Text('모바일 데이터 사용 전 확인'),
                                subtitle: const Text('Wi-Fi가 아닐 때 재생·저장 전에 한 번 물어봐요'),
                                value: _warnCellular,
                                onChanged: (v) async {
                                  setState(() => _warnCellular = v);
                                  await NetworkGuard.instance.setWarnOnCellular(v);
                                },
                              ),
                              ValueListenableBuilder<bool>(
                                valueListenable: UniversalPreferences.dataSaver,
                                builder: (context, saverOn, _) => SwitchListTile.adaptive(
                                  key: const ValueKey('settings-data-saver'),
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('데이터·배터리 절약 모드'),
                                  subtitle: const Text('홈 자동 미리보기를 끄고 설교는 듣기 모드로 먼저 열어요'),
                                  value: saverOn,
                                  onChanged: (v) => unawaited(UniversalPreferences.setDataSaver(v)),
                                ),
                              ),
                              ValueListenableBuilder<bool>(
                                valueListenable: UniversalPreferences.highContrast,
                                builder: (context, hcOn, _) => SwitchListTile.adaptive(
                                  key: const ValueKey('settings-high-contrast'),
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('고대비 화면'),
                                  subtitle: const Text('글자·테두리 대비를 높여 더 또렷하게 보여 드려요'),
                                  value: hcOn,
                                  onChanged: (v) => unawaited(UniversalPreferences.setHighContrast(v)),
                                ),
                              ),
                              ValueListenableBuilder<bool>(
                                valueListenable: UniversalPreferences.reduceMotion,
                                builder: (context, rmOn, _) => SwitchListTile.adaptive(
                                  key: const ValueKey('settings-reduce-motion'),
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('움직임 줄이기'),
                                  subtitle: const Text('화면 전환·누름 애니메이션을 최소화해요'),
                                  value: rmOn,
                                  onChanged: (v) => unawaited(UniversalPreferences.setReduceMotion(v)),
                                ),
                              ),
                              ValueListenableBuilder<String>(
                                valueListenable: UniversalPreferences.languageCode,
                                builder: (context, lang, _) => Padding(
                                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        lang == 'en' ? '앱 언어 · Language' : '앱 언어',
                                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.ink),
                                      ),
                                      const SizedBox(height: 8),
                                      SanctuarySegmentBar<String>(
                                        key: const ValueKey('settings-language-selector'),
                                        options: const [
                                          SanctuarySegmentOption(value: 'ko', label: '한국어'),
                                          SanctuarySegmentOption(value: 'en', label: 'English'),
                                        ],
                                        selected: lang,
                                        onChanged: (v) => unawaited(UniversalPreferences.setLanguageCode(v)),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (isAndroid) ...[
                                const SizedBox(height: 10),
                                Text(
                                  '플레이어 기본 화면 방향',
                                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.ink),
                                ),
                                const SizedBox(height: 8),
                                SanctuarySegmentBar<String>(
                                  options: const [
                                    SanctuarySegmentOption(value: 'auto', label: '자동'),
                                    SanctuarySegmentOption(value: 'portrait', label: '세로'),
                                    SanctuarySegmentOption(value: 'landscape', label: '가로'),
                                  ],
                                  selected: s.orientation,
                                  onChanged: (v) => state.updatePlaybackSetting('orientation', v),
                                ),
                              ],
                              const SizedBox(height: 8),
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('영상 색으로 배경 바꾸기'),
                                subtitle: const Text('재생 화면 배경에 영상 분위기에 맞는 은은한 색을 적용해요'),
                                value: state.ambientPlayerBg,
                                onChanged: state.setAmbientPlayerBg,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        SanctuaryMenuGroup(
                          children: [
                            SanctuaryMenuRow(
                              key: const ValueKey('settings-home-layout-row'),
                              icon: Icons.tune_rounded,
                              title: '홈 화면 카드 구성',
                              subtitle: '카드 표시 여부와 순서를 위·아래 버튼이나 드래그로 바꿔요',
                              onTap: () => showHomeLayoutEditor(context),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SanctuaryCard(
                          key: const ValueKey('settings-universal-guide-card'),
                          tone: SanctuaryCardTone.tonal,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '누구나 쓰기 안내 · 지원 기기',
                                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: c.ink),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '· Android 앱: Android 7.0 이상, 64비트(arm64-v8a) 기기 지원. 32비트 구형 폰과 아이폰(iOS)은 별도 웹앱(PWA)을 이용해 주세요.\n'
                                '· 로그인 없이 이용: 라이브, 설교·찬양 시청, 검색, 보관함, 메모는 계정 없이 바로 쓸 수 있어요. Google Drive 백업 동기화만 계정이 필요해요.\n'
                                '· 소리 없이 이용: 자막이 없는 설교는 보관함·플레이어의 원고·받아쓰기(STT) 기능으로 글로 볼 수 있어요.\n'
                                '· 예약 녹음·알림이 끊길 때: 휴대폰 설정 → 앱 → 로고스온 → 알림 허용 및 배터리 최적화 예외(제한 없음)를 확인해 주세요.',
                                style: TextStyle(fontSize: 13, height: 1.5, color: c.secondary),
                              ),
                            ],
                          ),
                        ),
                        if (isAndroid) ...[
                          const SizedBox(height: 10),
                          SanctuaryCard(
                            tone: SanctuaryCardTone.tonal,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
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
                            ),
                          ),
                          // 알림 (기존 알림 + 예배 10분 전 알림 제자리 배치)
                          const SanctuarySectionHeader(
                            key: ValueKey('settings-section-notifications'),
                            title: '알림',
                            compact: true,
                          ),
                          _NotificationSettingsCard(state: state),
                          const SizedBox(height: 10),
                          SanctuaryCard(
                            tone: SanctuaryCardTone.tonal,
                            child: WorshipReminderSettingsCard213(
                              requestPermission: state.nativeBridge.requestNotificationPermission,
                            ),
                          ),
                          // 재생 (재생 · 작은 화면 + 라이브)
                          const SanctuarySectionHeader(
                            key: ValueKey('settings-section-playback'),
                            title: '재생',
                            compact: true,
                          ),
                          SanctuaryCard(
                            tone: SanctuaryCardTone.tonal,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('관련 영상 자동 재생'),
                                  subtitle: const Text('영상이 끝나면 다음 관련 영상을 이어서 재생해요'),
                                  value: state.playback.autoPlayNext,
                                  onChanged: (v) => state.playback.setAutoPlayNext(v),
                                ),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('백그라운드 오디오 재생'),
                                  subtitle: const Text('화면이 꺼져도 소리를 계속 재생해요'),
                                  value: s.backgroundAudio,
                                  onChanged: (v) => state.updatePlaybackSetting('background_audio', v),
                                ),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('홈으로 이동 시 작은 화면'),
                                  value: s.pipHome,
                                  onChanged: (v) => state.updatePlaybackSetting('pip_home', v),
                                ),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('플레이어 작은 화면 버튼 표시'),
                                  value: s.pipButton,
                                  onChanged: (v) => state.updatePlaybackSetting('pip_button', v),
                                ),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('재생 컨트롤 표시'),
                                  value: s.showControls,
                                  onChanged: (v) => state.updatePlaybackSetting('show_controls', v),
                                ),
                                Divider(height: 16, color: c.separator),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('방송 대기 시 자동 확인'),
                                  subtitle: const Text('방송이 시작되면 자동으로 입장해요'),
                                  value: s.liveWait,
                                  onChanged: (v) => state.updatePlaybackSetting('live_wait', v),
                                ),
                                const SizedBox(height: 6),
                                OverflowBar(
                                  alignment: MainAxisAlignment.spaceBetween,
                                  overflowAlignment: OverflowBarAlignment.start,
                                  spacing: 8,
                                  children: [
                                    const Padding(
                                      padding: EdgeInsets.symmetric(vertical: 12),
                                      child: Text('확인 간격'),
                                    ),
                                    DropdownButton<int>(
                                      value: s.liveIntervalSec,
                                      items: [
                                        for (final sec in const [10, 20, 30, 60, 120])
                                          DropdownMenuItem(value: sec, child: Text('$sec초')),
                                      ],
                                      onChanged: (v) {
                                        if (v != null) {
                                          state.updatePlaybackSetting('live_interval', v.toString());
                                        }
                                      },
                                    ),
                                  ],
                                ),
                                OverflowBar(
                                  alignment: MainAxisAlignment.spaceBetween,
                                  overflowAlignment: OverflowBarAlignment.start,
                                  spacing: 8,
                                  children: [
                                    const Padding(
                                      padding: EdgeInsets.symmetric(vertical: 12),
                                      child: Text('교회 라이브 입장 시 자동 저장'),
                                    ),
                                    DropdownButton<String>(
                                      value: const {'off', 'audio', 'video'}.contains(s.liveAutoRecord)
                                          ? s.liveAutoRecord
                                          : 'off',
                                      items: const [
                                        DropdownMenuItem(value: 'off', child: Text('사용 안 함')),
                                        DropdownMenuItem(value: 'audio', child: Text('자동 녹음')),
                                        DropdownMenuItem(value: 'video', child: Text('자동 녹화')),
                                      ],
                                      onChanged: (v) {
                                        if (v != null) {
                                          state.updatePlaybackSetting('live_auto_record', v);
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          // 녹화 · 저장
                          const SanctuarySectionHeader(
                            key: ValueKey('settings-section-recording'),
                            title: '녹화 · 저장',
                            compact: true,
                          ),
                          SanctuaryCard(
                            tone: SanctuaryCardTone.tonal,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('영상 녹화 허용'),
                                  value: s.videoRecord,
                                  onChanged: (v) => state.updatePlaybackSetting('video_record', v),
                                ),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('음성 녹음 허용'),
                                  value: s.audioRecord,
                                  onChanged: (v) => state.updatePlaybackSetting('audio_record', v),
                                ),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('백그라운드 녹화 허용'),
                                  value: s.backgroundRecord,
                                  onChanged: (v) => state.updatePlaybackSetting('background_record', v),
                                ),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Wi-Fi에서만 녹음·녹화'),
                                  value: s.wifiOnly,
                                  onChanged: (v) => state.updatePlaybackSetting('wifi_only', v),
                                ),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Wi-Fi에서만 다운로드'),
                                  value: s.downloadWifiOnly,
                                  onChanged: (v) => state.updatePlaybackSetting('download_wifi_only', v),
                                ),
                                const AutoDownloadSettings210(),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('예약 녹음·녹화 전체 사용'),
                                  value: s.scheduleEnabled,
                                  onChanged: (v) => state.updatePlaybackSetting('schedule_enabled', v),
                                ),
                                SwitchListTile.adaptive(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('녹음·녹화 알림에 상세 정보 표시'),
                                  value: s.notificationDetail,
                                  onChanged: (v) => state.updatePlaybackSetting('notification_detail', v),
                                ),
                                OverflowBar(
                                  alignment: MainAxisAlignment.spaceBetween,
                                  overflowAlignment: OverflowBarAlignment.start,
                                  spacing: 8,
                                  children: [
                                    const Padding(
                                      padding: EdgeInsets.symmetric(vertical: 12),
                                      child: Text('기본 녹화 형식'),
                                    ),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 240),
                                      child: DropdownButton<String>(
                                        isExpanded: true,
                                        value: s.videoFormat == 'ts' ? 'ts' : 'mp4',
                                        items: const [
                                          DropdownMenuItem(
                                            value: 'mp4',
                                            child: Text('MP4', overflow: TextOverflow.ellipsis),
                                          ),
                                          DropdownMenuItem(
                                            value: 'ts',
                                            child: Text('TS (끊겨도 복구 쉬움)', overflow: TextOverflow.ellipsis),
                                          ),
                                        ],
                                        onChanged: (v) {
                                          if (v != null) {
                                            state.updatePlaybackSetting('video_format', v);
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          // 백업 · 복원 (파일 백업/복원 + Google 드라이브 동기화)
                          const SanctuarySectionHeader(
                            key: ValueKey('settings-section-backup'),
                            title: '백업 · 복원',
                            compact: true,
                          ),
                          SanctuaryMenuGroup(
                            children: [
                              SanctuaryMenuRow(
                                key: const ValueKey('backup-export-row'),
                                icon: Icons.upload_file_rounded,
                                title: '데이터 백업하기',
                                subtitle: '설정·재생목록·예약·북마크·메모·설교 노트를 백업 파일로 저장',
                                onTap: _backupData,
                              ),
                              SanctuaryMenuRow(
                                key: const ValueKey('backup-import-row'),
                                icon: Icons.download_for_offline_outlined,
                                title: '백업 파일 복원하기',
                                subtitle: '저장해 둔 백업 파일에서 불러오기',
                                onTap: _restoreData,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          const SanctuaryCard(
                            tone: SanctuaryCardTone.tonal,
                            child: DriveSyncSettingsTile214(),
                          ),
                        ],
                        // 고급 · 데이터 관리 (기본 접힘)
                        const SizedBox(height: 14),
                        SanctuaryCard(
                          tone: SanctuaryCardTone.tonal,
                          padding: EdgeInsets.zero,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SanctuaryMenuRow(
                                key: const ValueKey('settings-advanced-toggle'),
                                icon: Icons.tune_rounded,
                                title: '고급 · 데이터 관리',
                                subtitle: _showAdvanced
                                    ? '접기'
                                    : '캐시 · 기록 정리 · 오류 로그 · 설정 초기화',
                                trailing: Icon(
                                  _showAdvanced
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  color: c.tertiary,
                                ),
                                onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                              ),
                              if (_showAdvanced) ...[
                                Divider(height: 1, color: c.separator),
                                if (isAndroid)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 14),
                                    child: SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text('익명 사용 통계 · 검색 순위 참여'),
                                      subtitle: const Text('개인정보 없이 검색 순위 집계와 일일 활성 수에 참여해요'),
                                      value: s.usageStatsSend,
                                      onChanged: (v) => state.updatePlaybackSetting('usage_stats_send', v),
                                    ),
                                  ),
                                SanctuaryMenuRow(
                                  key: const ValueKey('settings-catalog-cache'),
                                  icon: Icons.offline_pin_outlined,
                                  title: '설교 목록 캐시',
                                  subtitle: _cacheStats != null && _cacheStats!.count > 0
                                      ? '${CatalogCacheStats.formatCount(_cacheStats!.count)}편 저장됨 (${_cacheStats!.megabytes} MB) · 탭해서 지우기'
                                      : '저장된 목록 캐시 없음',
                                  onTap: () async {
                                    await SermonArchiveDiskCache.clear();
                                    final next = await SermonArchiveDiskCache.stats();
                                    if (mounted) {
                                      setState(() => _cacheStats = next);
                                      _toast('설교 목록 캐시를 지웠어요.');
                                    }
                                  },
                                ),
                                SanctuaryMenuRow(
                                  icon: Icons.history_toggle_off_rounded,
                                  title: '최근 검색어 지우기',
                                  subtitle: '${state.recentSearches.length}개 저장됨',
                                  onTap: () async {
                                    final ok = await confirmDelete(
                                      context,
                                      title: '최근 검색어를 모두 지울까요?',
                                      confirmLabel: '지우기',
                                      confirmKey: const ValueKey('clear-searches-confirm'),
                                    );
                                    if (!ok || !mounted) return;
                                    await state.clearSearches();
                                    _toast('최근 검색어를 모두 지웠어요.');
                                  },
                                ),
                                SanctuaryMenuRow(
                                  icon: Icons.delete_sweep_outlined,
                                  title: '기록 지우기',
                                  subtitle: '${state.sortedResumeList.length}개 저장됨',
                                  onTap: () async {
                                    final ok = await confirmDelete(
                                      context,
                                      title: '기록을 모두 지울까요?',
                                      confirmLabel: '지우기',
                                      confirmKey: const ValueKey('clear-resume-confirm'),
                                    );
                                    if (!ok || !mounted) return;
                                    await state.clearResumeHistory();
                                    _toast('기록을 모두 지웠어요.');
                                  },
                                ),
                                SanctuaryMenuRow(
                                  key: const ValueKey('settings-app-guide'),
                                  icon: Icons.menu_book_rounded,
                                  title: '앱 사용법 다시 보기',
                                  onTap: () => showAppGuide(context, state),
                                ),
                                if (isAndroid) ...[
                                  SanctuaryMenuRow(
                                    icon: Icons.battery_saver_rounded,
                                    title: '기본 설정 안내 다시 보기',
                                    subtitle: '배터리 · 알림 권한 안내',
                                    onTap: () => state.nativeBridge.openSetupGuide(),
                                  ),
                                  SanctuaryMenuRow(
                                    icon: Icons.bug_report_outlined,
                                    title: '오류 로그 보내기',
                                    onTap: () async {
                                      final ok = await state.nativeBridge.shareAppLog();
                                      if (!ok) _toast('오류 로그를 공유하지 못했어요.');
                                    },
                                  ),
                                  SanctuaryMenuRow(
                                    icon: Icons.cleaning_services_outlined,
                                    title: '오류 로그 지우기',
                                    onTap: () async {
                                      final ok = await state.nativeBridge.clearAppLog();
                                      _toast(ok ? '오류 로그를 지웠어요.' : '오류 로그를 지우지 못했어요.');
                                    },
                                  ),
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
                                        _toast('설정을 기본값으로 되돌렸어요.');
                                      } else {
                                        _toast('설정을 초기화하지 못했어요.');
                                      }
                                    },
                                  ),
                                ],
                              ],
                            ],
                          ),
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
}


/// 5.26.202: `알림` section — 교우소식 / 교회주보 new-post alert switches.
class _NotificationSettingsCard extends StatefulWidget {
  const _NotificationSettingsCard({required this.state});

  final AppState state;

  @override
  State<_NotificationSettingsCard> createState() => _NotificationSettingsCardState();
}

class _NotificationSettingsCardState extends State<_NotificationSettingsCard>
    with WidgetsBindingObserver {
  bool _permissionOff = false;
  bool _checkingNow = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.state.updates.load());
    unawaited(_refreshPermission());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshPermission());
      // 5.26.205: pick up checks the background job ran meanwhile.
      unawaited(widget.state.updates.load());
    }
  }

  Future<void> _refreshPermission() async {
    final enabled = await widget.state.updates.store.notificationsEnabled();
    if (mounted) setState(() => _permissionOff = !enabled);
  }

  Future<void> _allow() async {
    final granted = await widget.state.nativeBridge.requestNotificationPermission();
    if (!granted) {
      await widget.state.updates.store.openNotificationSettings();
    }
    await _refreshPermission();
  }

  Future<void> _toggle(ChurchUpdateKind kind, bool value) async {
    if (value) {
      await widget.state.nativeBridge.requestNotificationPermission();
    }
    await widget.state.updates.setEnabled(kind, value);
    await _refreshPermission();
  }

  /// 5.26.205: manual check from 설정 → 알림.
  Future<void> _checkNow() async {
    if (_checkingNow) return;
    setState(() => _checkingNow = true);
    ChurchUpdateCheckResult result;
    try {
      result = await widget.state.updates.checkNow();
    } catch (_) {
      result = const ChurchUpdateCheckResult(hadError: true);
    }
    if (!mounted) return;
    setState(() => _checkingNow = false);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(result.message)));
  }

  /// 5.26.205: device notification permission status, above the alert switches.
  Widget _permissionBanner(LogosColors c) {
    if (!_permissionOff) {
      return Padding(
        key: const ValueKey('settings-notify-permission-on'),
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: c.green, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '기기 알림: 허용됨',
                style: TextStyle(fontSize: 12.5, color: c.secondary),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      key: const ValueKey('settings-notify-permission-off'),
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: c.softRed,
        borderRadius: BorderRadius.circular(10),
      ),
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.start,
        spacing: 8,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              '기기 알림이 꺼져 있어요',
              style: TextStyle(fontSize: 12.5, color: c.ink),
            ),
          ),
          TextButton(
            key: const ValueKey('settings-notify-allow'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => unawaited(_allow()),
            child: const Text('허용하기'),
          ),
        ],
      ),
    );
  }

  /// 5.26.205: manual check row, below the alert switches.
  Widget _checkNowRow(LogosColors c, ChurchUpdateState s) {
    return Padding(
      key: const ValueKey('settings-notify-check-row'),
      padding: const EdgeInsets.only(top: 4),
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.start,
        spacing: 8,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('새 소식 지금 확인'),
              const SizedBox(height: 2),
              Text(
                churchUpdateLastCheckedLabel(s.lastCheckedAtMs),
                key: const ValueKey('settings-notify-last-checked'),
                style: TextStyle(fontSize: 12.5, color: c.secondary),
              ),
            ],
          ),
          TextButton(
            key: const ValueKey('settings-notify-check-now'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _checkingNow ? null : () => unawaited(_checkNow()),
            child: _checkingNow
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('지금 확인'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final alerts = widget.state.updates;
    return AnimatedBuilder(
      animation: alerts,
      builder: (context, _) {
        final s = alerts.state;
        return SanctuaryCard(
          tone: SanctuaryCardTone.tonal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _permissionBanner(c),
              SwitchListTile.adaptive(
                key: const ValueKey('settings-notify-news'),
                contentPadding: EdgeInsets.zero,
                title: const Text('교우소식 새 글 알림'),
                value: s.newsEnabled,
                onChanged: (v) => unawaited(_toggle(ChurchUpdateKind.news, v)),
              ),
              SwitchListTile.adaptive(
                key: const ValueKey('settings-notify-bulletin'),
                contentPadding: EdgeInsets.zero,
                title: const Text('교회주보 새 호 알림'),
                value: s.bulletinEnabled,
                onChanged: (v) => unawaited(_toggle(ChurchUpdateKind.bulletin, v)),
              ),
              // 5.26.205: quiet hours (22:00-07:00), default on.
              SwitchListTile.adaptive(
                key: const ValueKey('settings-notify-quiet-hours'),
                contentPadding: EdgeInsets.zero,
                title: const Text('야간 알림 안 받기 (22:00 ~ 07:00)'),
                subtitle: const Text('밤사이 올라온 새 소식은 아침 7시 이후 한 번에 알려 드려요'),
                value: s.quietHoursEnabled,
                onChanged: (v) => unawaited(alerts.setQuietHours(v)),
              ),
              _checkNowRow(c, s),
            ],
          ),
        );
      },
    );
  }
}

/// 5.26.210: Wi-Fi auto download toggle (default OFF) + max keep count (typed).
class AutoDownloadSettings210 extends StatefulWidget {
  const AutoDownloadSettings210({super.key});

  @override
  State<AutoDownloadSettings210> createState() => _AutoDownloadSettings210State();
}

class _AutoDownloadSettings210State extends State<AutoDownloadSettings210> {
  final AutoDownloadService _svc = AutoDownloadService.instance;
  final TextEditingController _maxCtrl = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_svc.load().then((_) {
      if (!mounted) return;
      _maxCtrl.text = _svc.maxKeep.toString();
      setState(() {});
    }));
  }

  @override
  void dispose() {
    _maxCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveMax() async {
    final ok = await _svc.setMaxKeep(_maxCtrl.text);
    if (!mounted) return;
    setState(() => _error = ok ? null : '1~999 사이 숫자를 입력해 주세요.');
    if (ok) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text('최대 ${_svc.maxKeep}편까지 자동으로 보관해요.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _svc,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile.adaptive(
            key: const ValueKey('auto-download-wifi-toggle'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Wi-Fi 전용 자동 다운로드'),
            subtitle: const Text('Wi-Fi일 때 아직 저장하지 않은 최신 설교를 자동으로 받아요.'),
            value: _svc.enabled,
            onChanged: (v) async {
              await _svc.setEnabled(v);
              if (!v || !context.mounted) return;
              final state = AppStateScope.of(context);
              unawaited(_svc.runIfDue(api: state.api, bridge: state.nativeBridge));
            },
          ),
          if (_svc.enabled) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('auto-download-max-keep'),
                    controller: _maxCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: '최대 보관 편수 (직접 입력)',
                      errorText: _error,
                      isDense: true,
                    ),
                    onSubmitted: (_) => unawaited(_saveMax()),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: const ValueKey('auto-download-max-save'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => unawaited(_saveMax()),
                  child: const Text('저장'),
                ),
              ],
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('auto-download-audio-only-toggle'),
              contentPadding: EdgeInsets.zero,
              title: const Text('음성 전용으로 받기'),
              subtitle: const Text('음성만 받아 저장 공간을 아껴요'),
              value: _svc.audioOnly,
              onChanged: (v) => unawaited(_svc.setAudioOnly(v)),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('auto-download-auto-clean-toggle'),
              contentPadding: EdgeInsets.zero,
              title: const Text('오래된 자동 저장 자동 정리'),
              subtitle: const Text('최대 편수가 차면 오래된 자동 저장부터 비워요'),
              value: _svc.autoClean,
              onChanged: (v) => unawaited(_svc.setAutoClean(v)),
            ),
          ],
        ],
      ),
    );
  }
}
