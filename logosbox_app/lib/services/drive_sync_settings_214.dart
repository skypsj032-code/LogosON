import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'backup_codec.dart';
import 'backup_service.dart';
import 'drive_backup_sync_214.dart';

/// 5.26.214: 설정 → 백업 · 복원 아래(예배 10분 전 알림 다음)의 한 줄 타일.
class DriveSyncSettingsTile214 extends StatefulWidget {
  const DriveSyncSettingsTile214({super.key, this.sync, this.state});

  /// Test hook.
  final DriveBackupSync214? sync;

  /// Test hook; defaults to the surrounding [AppStateScope].
  final AppState? state;

  @override
  State<DriveSyncSettingsTile214> createState() => _DriveSyncSettingsTile214State();
}

class _DriveSyncSettingsTile214State extends State<DriveSyncSettingsTile214> {
  late final DriveBackupSync214 _sync = widget.sync ?? DriveBackupSync214();
  bool _configured = false;
  DateTime? _last;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final configured = await _sync.isConfigured();
    final last = await DriveBackupSync214.lastBackupAt();
    if (!mounted) return;
    setState(() {
      _configured = configured;
      _last = last;
    });
  }

  String get _summary {
    if (!_configured) return '설정 후 사용 가능';
    final l = _last;
    if (l == null) return '백업 기록 없음';
    String two(int n) => n.toString().padLeft(2, '0');
    return '마지막 백업 ${l.month}/${l.day} ${two(l.hour)}:${two(l.minute)}';
  }

  Future<void> _open() async {
    final state = widget.state ?? AppStateScope.maybeOf(context);
    if (state == null) return;
    final appState = state;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DriveSyncSheet214(state: appState, sync: _sync),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return InkWell(
      key: const ValueKey('drive-sync-214-tile'),
      onTap: _open,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(Icons.cloud_sync_outlined, size: 22, color: c.onSurfaceVariant),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('Google 드라이브 동기화', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 12.5, color: c.onSurfaceVariant),
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

/// 5.26.214: 바텀시트 — 지금 백업 / 복원, 보안 안내.
class DriveSyncSheet214 extends StatefulWidget {
  const DriveSyncSheet214({super.key, required this.state, required this.sync});

  final AppState state;
  final DriveBackupSync214 sync;

  @override
  State<DriveSyncSheet214> createState() => _DriveSyncSheet214State();
}

class _DriveSyncSheet214State extends State<DriveSyncSheet214> {
  bool _configured = false;
  bool _busy = false;
  bool _auto = false;
  DateTime? _last;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final configured = await widget.sync.isConfigured();
    final last = await DriveBackupSync214.lastBackupAt();
    final auto = await DriveBackupSync214.autoSyncEnabled();
    if (!mounted) return;
    setState(() {
      _configured = configured;
      _last = last;
      _auto = auto;
    });
  }

  String get _lastText {
    final l = _last;
    if (l == null) return '마지막 백업: 없음';
    String two(int n) => n.toString().padLeft(2, '0');
    return '마지막 백업: ${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }

  Future<void> _backup() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final json = await buildBackupJson(widget.state);
      final r = await widget.sync.backupNow(json);
      if (!mounted) return;
      setState(() => _status = r.ok ? 'Google 드라이브에 백업했어요.' : r.message);
    } catch (_) {
      if (mounted) setState(() => _status = '백업하지 못했어요.');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    setState(() => _busy = true);
    DriveSyncResult r;
    try {
      r = await widget.sync.restoreFromDrive();
    } catch (_) {
      r = const DriveSyncResult(DriveSyncStatus.failed, message: 'Google 드라이브와 통신하지 못했어요.');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok || r.payload == null) {
      setState(() => _status = r.message);
      return;
    }
    BackupData data;
    try {
      data = parseBackup(r.payload!);
    } on BackupFormatException {
      setState(() => _status = '드라이브 백업을 읽을 수 없어요.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('드라이브에서 복원'),
        content: Text(restoreConfirmMessage(data)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('취소')),
          FilledButton(
            key: const ValueKey('drive-restore-confirm-214'),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('복원하기'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    bool restored;
    try {
      restored = await restoreBackup(widget.state, data);
    } catch (_) {
      if (mounted) {
        setState(() => _status = '복원 중 오류가 발생했어요. 데이터를 확인한 후 다시 시도해 주세요.');
      }
      return;
    }
    if (mounted) {
      final failed = lastBackupRollbackFailures;
      setState(
        () => _status = restored
            ? '드라이브 백업을 복원했어요.'
            : (failed.isEmpty
                ? '드라이브 백업을 복원하지 못했어요.'
                : '복원하지 못했고, 일부 항목을 되돌리지 못했어요: ${failed.join(', ')}'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final small = TextStyle(fontSize: 12, color: c.onSurfaceVariant);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Google 드라이브 동기화', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
              '설정 · 재생목록 · 북마크 · 이어보기를 내 Google 드라이브의 앱 전용 공간에 저장하고 다른 기기에서 불러와요.',
              style: small,
            ),
            const SizedBox(height: 12),
            if (!_configured)
              Container(
                key: const ValueKey('drive-sync-214-not-configured'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(kDriveNotConfiguredMessage),
              )
            else
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Google 드라이브 자동 백업'),
                value: _auto,
                onChanged: (v) async {
                  await DriveBackupSync214.setAutoSyncEnabled(v);
                  if (mounted) setState(() => _auto = v);
                },
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('drive-backup-now-214'),
                    onPressed: _configured && !_busy ? _backup : null,
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: const Text('지금 백업'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('drive-restore-214'),
                    onPressed: _configured && !_busy ? _restore : null,
                    icon: const Icon(Icons.cloud_download_outlined),
                    label: const Text('복원'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(_lastText, style: small),
            Text('$kDriveSecurityNote · 녹음 파일도 드라이브로 보내지 않아요.', style: small),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_status, key: const ValueKey('drive-sync-214-status')),
            ],
          ],
        ),
      ),
    );
  }
}
