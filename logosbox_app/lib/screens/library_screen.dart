import '../widgets/mini_player_dock.dart';
import '../services/auto_download_service.dart';
import '../widgets/feature_settings_222.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import '../services/audio_preferences_209.dart';
import '../services/tab_scroll_to_top.dart';
import '../theme/logos_tokens.dart';
import '../widgets/logos_motion.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/tab_swipe_navigation.dart';
import '../widgets/video_preview_overlay.dart';
import '../widgets/confirm_dialog.dart';
import 'live_alarm.dart';
import '../data/bible_college_api.dart';
import 'local_saved_media.dart';
import 'phone_features.dart';
import 'bible_college_player_screen.dart';
import 'playback_launcher.dart';
import 'playlists_screen.dart';
import 'timestamp_notes_screen.dart';
import 'bible_sermon_finder_screen.dart';
import '../services/stt_transcript_store.dart';
import 'rename_recording_dialog.dart';
import 'stt_transcript_screen.dart';

enum _LibraryFilter {
  all('전체'),
  resume('기록'),
  video('영상'),
  audio('음성'),
  bookmarks('북마크');

  const _LibraryFilter(this.label);
  final String label;

  static const List<_LibraryFilter> barValues = [all, video, audio, bookmarks];
}

enum _OriginFilter {
  all('전체'),
  download('받은 파일'),
  recording('녹음·녹화'),
  edited('편집본');

  const _OriginFilter(this.label);
  final String label;
}

/// Converts auto-generated recording file names (e.g.
/// "연세중앙교회 주일 4부예배 20261227_163650_249.m4a") into a readable title
/// while preserving the raw file name as secondary metadata.
({String title, String? rawName}) formatSavedFileDisplay(String rawFileName) {
  final trimmed = rawFileName.trim();
  if (trimmed.isEmpty) return (title: '저장 파일', rawName: null);
  final stem = trimmed
      .replaceFirst(
        RegExp(
          r'\.(m4a|mp3|mp4|m2ts|ts|aac|ogg|wav|webm|flac|opus|mkv|mov|3gp)$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  final tsMatch = RegExp(
    r'^(.*?)[\s_-]+(\d{4})(\d{2})(\d{2})[_-](\d{2})(\d{2})(\d{2})(?:[_-]\d+)?$',
  ).firstMatch(stem);
  if (tsMatch != null) {
    var prefix = (tsMatch.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (prefix.startsWith('연세중앙교회 ') && prefix.length > '연세중앙교회 '.length) {
      final tail = prefix.substring('연세중앙교회 '.length).trim();
      prefix = tail == '라이브' ? '교회 라이브' : tail;
    }
    final month = int.tryParse(tsMatch.group(3) ?? '');
    final day = int.tryParse(tsMatch.group(4) ?? '');
    if (prefix.isNotEmpty && month != null && day != null) {
      return (title: '$prefix · $month월 $day일', rawName: trimmed);
    }
  }
  final cleanTitle = stem.isNotEmpty ? stem : trimmed;
  return (title: cleanTitle, rawName: stem != trimmed ? trimmed : null);
}

enum _LibrarySort {
  newest('최신순'),
  name('이름순'),
  size('크기순');

  const _LibrarySort(this.label);
  final String label;
}

/// Finds saved rows (excluding legacy external files) that are marked completed
/// or have resume progress >= 90% of duration.
List<Map<Object?, Object?>> findCompletedSavedRows(
  List<Map<Object?, Object?>> rows, {
  required Map<String, ResumeRecord> resumeMap,
  required bool Function(String key) isCompleted,
}) {
  final completedTokens = <String>{};
  for (final entry in resumeMap.entries) {
    final rec = entry.value;
    final doneByProgress = rec.durationMs > 0 && rec.positionMs >= (rec.durationMs * 0.9).round();
    if (doneByProgress || isCompleted(entry.key) || isCompleted(rec.key)) {
      final t = rec.title.trim().toLowerCase();
      if (t.isNotEmpty) completedTokens.add(t);
      if (rec.url.isNotEmpty) completedTokens.add(rec.url);
    }
  }
  final out = <Map<Object?, Object?>>[];
  for (final row in rows) {
    final uri = row['uri']?.toString() ?? '';
    if (uri.isEmpty) continue;
    final imported = row['origin']?.toString() == 'imported';
    final legacy = row['legacy'] == true || (row['external'] == true && !imported);
    if (legacy) continue;
    final name = (row['name']?.toString() ?? '').toLowerCase();
    final stem = name.replaceFirst(RegExp(r'\.[^./\\]+$'), '').trim();
    final done = isCompleted(uri) ||
        completedTokens.contains(uri) ||
        (stem.isNotEmpty &&
            completedTokens.any((tok) => tok == stem || (tok.length >= 4 && stem.contains(tok))));
    if (done) out.add(row);
  }
  return out;
}

/// 5.26.218: tab-bar shortcut `기록` asks the library to show the 기록 filter.
class LibraryShortcut218 extends ChangeNotifier {
  LibraryShortcut218._();
  static final LibraryShortcut218 instance = LibraryShortcut218._();
  bool _pendingHistory = false;

  static void showHistory() {
    instance._pendingHistory = true;
    instance.notifyListeners();
  }

  bool takeHistory() {
    final v = _pendingHistory;
    _pendingHistory = false;
    return v;
  }

  String? _pendingSaved;
  static void showSaved(String uri) {
    instance._pendingSaved = uri;
    instance.notifyListeners();
  }
  String? takeSaved() {
    final v = _pendingSaved;
    _pendingSaved = null;
    return v;
  }
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.active = true});
  final bool active;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> with WidgetsBindingObserver {
  static const _updates = MethodChannel('logoson/saved-media');
  static const _bridge = MethodChannel('com.church.logosbox/native_engine');

  bool _visible = false;
  // 5.26.210: detail shown in the right pane on wide (>= 900dp) screens.
  (String, String, VoidCallback)? _paneDetail;
  // Updated from LayoutBuilder so tap routing always matches the visible pane.
  bool _useTwoPane = false;

  /// Returns true when the tap was consumed by the detail pane.
  bool _selectForPane(String title, String subtitle, VoidCallback open) {
    if (!_useTwoPane) return false;
    setState(() => _paneDetail = (title, subtitle, open));
    return true;
  }
  _LibraryFilter _filter = _LibraryFilter.all;
  _OriginFilter _origin = _OriginFilter.all;
  _LibrarySort _sort = _LibrarySort.newest;
  final TextEditingController _search = TextEditingController();
  Future<List<Map<Object?, Object?>>?>? _local;
  List<({LiveAudioSource source, String kind})> _recoverable = const [];
  List<Map<Object?, Object?>> _downloadQueue = const [];
  Set<String> _cachedSttUris = const {};
  bool _recovering = false;
  // 5.26.200: null until checked; banner only when media read permission is missing.
  bool? _legacyPermission;
  bool _legacyRequesting = false;
  // 5.26.215: multi-select batch delete and completed file cleanup.
  bool _selectionMode = false;
  final Set<String> _selectedUris = <String>{};
  bool _batchDeleting = false;

  bool _isRowDeletable(Map<Object?, Object?> row) {
    final uri = row['uri']?.toString() ?? '';
    if (uri.isEmpty) return false;
    final imported = row['origin']?.toString() == 'imported';
    final legacy = row['legacy'] == true || (row['external'] == true && !imported);
    return !legacy;
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) _selectedUris.clear();
    });
  }

  Future<void> _deleteBatchRows(
    AppState state,
    List<Map<Object?, Object?>> targets, {
    required String dialogTitle,
    required String emptyMessage,
  }) async {
    final deletable = targets.where(_isRowDeletable).toList(growable: false);
    if (deletable.isEmpty) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(emptyMessage)));
      return;
    }
    final totalBytes = deletable.fold<int>(0, (sum, r) => sum + ((r['bytes'] as int?) ?? 0));
    final sizeLabel = totalBytes >= 1073741824
        ? '${(totalBytes / 1073741824).toStringAsFixed(1)} GB'
        : '${(totalBytes / 1048576).toStringAsFixed(1)} MB';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(dialogTitle),
        content: Text(
          '저장된 파일 ${deletable.length}개($sizeLabel)를 삭제할까요?\n'
          '불러온 파일은 목록에서만 빠지고 원래 파일은 기기에 남아요. 삭제한 앱 저장 파일은 되돌릴 수 없어요.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('취소')),
          FilledButton(
            key: const ValueKey('library-batch-delete-confirm'),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _batchDeleting = true);
    var deleted = 0;
    for (final row in deletable) {
      final uri = row['uri']?.toString() ?? '';
      if (uri.isEmpty) continue;
      if (await state.nativeBridge.deleteRecording(uri)) deleted++;
    }
    if (!mounted) return;
    setState(() {
      _batchDeleting = false;
      _selectionMode = false;
      _selectedUris.clear();
    });
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(
          deleted == deletable.length
              ? '$deleted개 파일을 정리했어요.'
              : '$deleted/${deletable.length}개 파일을 정리했어요.',
        ),
      ));
    if (deleted > 0) _reload();
  }

  Future<void> _cleanCompletedSaved(AppState state) async {
    List<Map<Object?, Object?>> rows;
    try {
      rows = (await (_local ?? state.nativeBridge.listRecordings())) ?? const [];
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(
          content: Text('저장 파일을 불러오지 못했어요. 잠시 후 다시 시도해 주세요.'),
        ));
      return;
    }
    if (!mounted) return;
    final completed = findCompletedSavedRows(
      rows,
      resumeMap: state.resumeMap,
      isCompleted: AudioPreferences209.instance.isCompleted,
    );
    await _deleteBatchRows(
      state,
      completed,
      dialogTitle: '완청 파일 정리',
      emptyMessage: '완청한 저장 파일이 없어요.',
    );
  }

  @override
  void initState() {
    super.initState();
    LibraryShortcut218.instance.addListener(_onShortcut218);
    WidgetsBinding.instance.addObserver(this);
    _updates.setMethodCallHandler((call) async {
      if (call.method == 'changed' && mounted && _visible) _reload();
      return null;
    });
  }

  /// 5.26.185: pull-to-refresh reuses the header refresh button's reload.
  Future<void> _pullToRefresh() async {
    _reload();
    final pending = _local;
    if (pending == null) return;
    try {
      await pending;
    } catch (_) {
      // The list itself shows the load failure; just end the refresh spinner.
    }
  }

  Future<void> _checkLegacyPermission() async {
    final granted = await AppStateScope.of(context).nativeBridge.hasLegacyMediaPermission();
    if (mounted && granted != _legacyPermission) {
      setState(() => _legacyPermission = granted);
    }
  }

  Future<void> _requestLegacyPermission() async {
    if (_legacyRequesting) return;
    setState(() => _legacyRequesting = true);
    final granted = await AppStateScope.of(context).nativeBridge.requestLegacyMediaPermission();
    if (!mounted) return;
    setState(() {
      _legacyRequesting = false;
      _legacyPermission = granted;
    });
    _reload();
    if (!granted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('권한이 없어 예전 녹음·녹화를 불러오지 못했어요.')));
    }
  }

  /// 5.26.200: `새로고침` re-scans the saved folders and imported files.
  Future<void> _refreshSaved() async {
    unawaited(_checkLegacyPermission());
    _reload();
    final pending = _local;
    List<Map<Object?, Object?>>? rows;
    var failed = false;
    try {
      rows = pending == null ? null : await pending;
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(
          failed
              ? '저장 파일을 불러오지 못했어요. 잠시 후 다시 시도해 주세요.'
              : (rows == null ? '저장 파일을 새로고침했어요.' : '저장 파일 ${rows.length}개를 새로고침했어요.'),
        ),
        duration: const Duration(seconds: 2),
      ));
  }

  Future<void> _importSaved({bool folder = false}) async {
    final added = await AppStateScope.of(context).nativeBridge.importSavedMedia(folder: folder);
    if (!mounted || added == null) return;
    _reload();
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(added > 0 ? '$added개 파일을 보관함에 불러왔어요.' : '새로 불러온 파일이 없어요.'),
      ));
  }

  void _reload() {
    final state = AppStateScope.of(context);
    final next = state.nativeBridge.listRecordings();
    setState(() {
      _local = next;
    });
    unawaited(_loadCachedSttUris());
    if (state.capabilities.sdkInt >= 29) {
      unawaited(_checkRecoverable());
      unawaited(_loadDownloadQueue());
    }
  }

  Future<void> _loadCachedSttUris() async {
    try {
      final sttStore = await SttTranscriptStore.open();
      if (!mounted) return;
      setState(() => _cachedSttUris = sttStore.listCachedUris());
    } catch (_) {
      // Ignore cache read error.
    }
  }

  Future<void> _openSttTranscript(Map<Object?, Object?> row) async {
    final rawUri = row['uri']?.toString() ?? '';
    if (rawUri.isEmpty) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SttTranscriptScreen(
          recordingUri: rawUri,
          recordingTitle: row['name']?.toString() ?? '저장 파일',
          recordedAtSeconds: (row['dateSeconds'] as int?) ?? 0,
        ),
      ),
    );
    if (mounted) unawaited(_loadCachedSttUris());
  }

  Future<void> _loadDownloadQueue() async {
    try {
      final rows = await _bridge.invokeListMethod<Map<Object?, Object?>>('listDownloadQueue');
      if (!mounted) return;
      setState(() => _downloadQueue = rows ?? const []);
    } on PlatformException {
      // Ignore transient queue lookup failures.
    } on MissingPluginException {
      // Android only.
    }
  }

  Future<void> _retryDownloadJob(String id) async {
    try {
      final msg = await _bridge.invokeMethod<String>('retryDownload', {'id': id});
      if (!mounted) return;
      if (msg != null && msg.isNotEmpty) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(msg)));
      }
      await _loadDownloadQueue();
    } on PlatformException {
      // Ignore.
    } on MissingPluginException {
      // Android only.
    }
  }

  Future<void> _cancelDownloadJob(String id) async {
    try {
      await _bridge.invokeMethod<bool>('cancelDownload', {'id': id});
      if (!mounted) return;
      await _loadDownloadQueue();
    } on PlatformException {
      // Ignore.
    } on MissingPluginException {
      // Android only.
    }
  }

  Future<void> _checkRecoverable() async {
    final found = <({LiveAudioSource source, String kind})>[];
    for (final source in LiveAudioSource.values) {
      try {
        final rows = await _bridge.invokeMapMethod<String, dynamic>(
          'liveCaptureStatuses',
          {'source': source.name},
        );
        if (rows == null) continue;
        for (final kind in const ['audio', 'video']) {
          final row = rows[kind];
          if (row is Map && row['canRecover'] == true) {
            found.add((source: source, kind: kind));
          }
        }
      } on PlatformException {
        // Ignore transient status failures.
      } on MissingPluginException {
        return;
      }
    }
    if (mounted) setState(() => _recoverable = found);
  }

  Future<void> _recover(LiveAudioSource source, String kind) async {
    if (_recovering) return;
    setState(() => _recovering = true);
    String reply = 'failed';
    try {
      reply = await _bridge.invokeMethod<String>('liveCaptureCommand', {
            'source': source.name,
            'command': 'recover',
            'kind': kind,
          }) ??
          'failed';
    } on PlatformException {
      reply = 'failed';
    } on MissingPluginException {
      reply = 'failed';
    }
    if (!mounted) return;
    setState(() => _recovering = false);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            reply == 'saving' || reply == 'recovered'
                ? '복구를 시작했어요. 완료되면 보관함에 나타납니다.'
                : '복구하지 못했어요. 잠시 후 다시 시도해 주세요.',
          ),
        ),
      );
    await _checkRecoverable();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _visible) {
      _reload();
      unawaited(_checkLegacyPermission());
    }
  }

  @override
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTabScrollBus();
    if (LibraryShortcut218.instance._pendingSaved != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && LibraryShortcut218.instance._pendingSaved != null) {
          _onShortcut218();
        }
      });
    }
  }


  final ScrollController _tabScrollController = ScrollController();
  TabScrollToTop? _tabScrollBus;

  void _syncTabScrollBus() {
    final bus = TabScrollToTop.maybeOf(context);
    if (identical(bus, _tabScrollBus)) return;
    _tabScrollBus?.removeListener(_onTabRetap);
    _tabScrollBus = bus;
    _tabScrollBus?.addListener(_onTabRetap);
  }

  void _onTabRetap() {
    if (_tabScrollBus?.tab != 2) return;
    if (animateScrollToTop(_tabScrollController)) {
      unawaited(HapticFeedback.selectionClick());
    }
  }

  String? _highlightSaved;
  bool _scrollToSaved = false;
  Timer? _highlightTimer;
  final GlobalKey _savedHighlightKey = GlobalKey();

  void _onShortcut218() {
    final saved = LibraryShortcut218.instance.takeSaved();
    if (saved != null && mounted) {
      _highlightTimer?.cancel();
      setState(() {
        _filter = _LibraryFilter.all;
        _origin = _OriginFilter.recording;
        _sort = _LibrarySort.newest;
        _search.clear();
        _selectionMode = false;
        _highlightSaved = saved;
        _scrollToSaved = true;
        _local = AppStateScope.of(context).nativeBridge.listRecordings();
      });
      _highlightTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _highlightSaved = null);
      });
      return;
    }
    if (!LibraryShortcut218.instance.takeHistory() || !mounted) return;
    setState(() => _filter = _LibraryFilter.resume);
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    LibraryShortcut218.instance.removeListener(_onShortcut218);
    _tabScrollBus?.removeListener(_onTabRetap);
    _tabScrollController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _updates.setMethodCallHandler(null);
    _search.dispose();
    super.dispose();
  }

  String _formatDate(int seconds) {
    if (seconds <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(seconds * 1000).toLocal();
    final nowYear = DateTime.now().year;
    String two(int n) => n.toString().padLeft(2, '0');
    final datePart = d.year == nowYear
        ? '${two(d.month)}.${two(d.day)}'
        : '${(d.year % 100).toString().padLeft(2, '0')}.${two(d.month)}.${two(d.day)}';
    return '$datePart ${two(d.hour)}:${two(d.minute)}';
  }

  String _originLabel(Map<Object?, Object?> row) {
    final origin = row['origin']?.toString();
    final kind = row['kind']?.toString();
    return switch (origin) {
      'download' => kind == 'video' ? '받은 영상' : '받은 음성',
      'imported' => '불러온 파일',
      'edited' => '편집',
      _ => kind == 'video' ? '녹화' : '녹음',
    };
  }

  Future<void> _deleteSaved(Map<Object?, Object?> row) async {
    final uri = row['uri']?.toString() ?? '';
    final name = row['name']?.toString() ?? '저장 파일';
    if (uri.isEmpty) return;
    final imported = row['origin']?.toString() == 'imported';
    final legacy = row['legacy'] == true || (row['external'] == true && !imported);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(imported ? '목록에서 빼기' : '파일 삭제'),
        content: Text(
          imported
              ? '‘$name’ 파일을 보관함 목록에서만 뺄까요?\n원래 파일은 기기에 그대로 남아요.'
              : legacy
                  ? '‘$name’ 파일은 예전 설치 때 저장된 파일이라 앱에서 지우지 않아요. 필요하면 내 파일 앱에서 삭제해 주세요.'
                  : '‘$name’ 파일을 삭제할까요?\n삭제한 파일은 되돌릴 수 없어요.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('삭제')),
        ],
      ),
    );
    if (confirmed != true || !mounted || legacy) return;
    final ok = await AppStateScope.of(context).nativeBridge.deleteRecording(uri);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            imported
                ? (ok ? '보관함 목록에서 뺐어요. 원래 파일은 그대로 있어요.' : '목록에서 빼지 못했어요.')
                : (ok ? '파일을 삭제했어요.' : '파일을 삭제하지 못했어요.'),
          ),
        ),
      );
    if (ok) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final visible = widget.active && (ModalRoute.isCurrentOf(context) ?? true);
    if (visible && !_visible) {
      _local = state.nativeBridge.listRecordings();
      if (state.capabilities.sdkInt >= 29) {
        unawaited(_checkLegacyPermission());
        unawaited(_checkRecoverable());
        unawaited(_loadDownloadQueue());
      }
    }
    _visible = visible;
    final c = context.logos;
    final query = _search.text.trim().toLowerCase();
    final resumeList = state.sortedResumeList.where((r) {
      if (query.isEmpty) return true;
      return r.title.toLowerCase().contains(query);
    }).toList(growable: false);

    // 5.26.201: 기록 is its own filter, separate from saved media and 재생목록.
    final showResume = _filter == _LibraryFilter.all || _filter == _LibraryFilter.resume;
    final showBookmarks =
        _filter == _LibraryFilter.all || _filter == _LibraryFilter.bookmarks;
    final bookmarkList = state.bookmarks.where((b) {
      if (query.isEmpty) return true;
      return b.video.title.toLowerCase().contains(query) ||
          b.memo.toLowerCase().contains(query);
    }).toList(growable: false);
    final showOffline =
        _filter != _LibraryFilter.resume && _filter != _LibraryFilter.bookmarks;

    final column = HeaderCollapse(
      child: Column(
      children: [
        SanctuaryHeader(
          title: '보관함',
          collapsible: true,
          trailing: Row(
            key: const ValueKey('library-top-actions'),
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton.icon(
                key: const ValueKey('library-schedule-button'),
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => ScheduleList(live: state.capabilities.sdkInt >= 29),
                  ),
                ),
                icon: const Icon(Icons.alarm_rounded, size: 18),
                label: const Text('예약 관리'),
              ),
              PopupMenuButton<String>(
                useRootNavigator: true,
                key: const ValueKey('library-more-menu'),
                tooltip: '보관함 도구 더보기',
                icon: Icon(Icons.more_vert_rounded, color: c.ink),
                onSelected: (value) {
                  switch (value) {
                    case 'autoDownload':
                      final svc = AutoDownloadService.instance;
                      final next = !svc.enabled;
                      unawaited(() async {
                        await svc.setEnabled(next);
                        if (next) unawaited(svc.runIfDue(api: state.api, bridge: state.nativeBridge));
                      }());
                    case 'timestamp':
                      openTimestampNotesScreen(context);
                    case 'bible66':
                      Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => const BibleSermonFinderScreen()),
                      );
                    case 'legacy':
                      phonePage(context, 'library');
                    case 'refresh':
                      _reload();
                      _refreshSaved();
                    case 'importFolder':
                      unawaited(_importSaved(folder: true));
                    case 'cleanCompleted':
                      unawaited(_cleanCompletedSaved(state));
                  }
                },
                itemBuilder: (_) => [
                  if (state.capabilities.sdkInt >= 24)
                    const PopupMenuItem<String>(
                      key: ValueKey('library-download-settings'),
                      value: 'autoDownload',
                      child: AutoDownloadMenuSwitch222(),
                    ),
                  const PopupMenuItem<String>(
                    key: ValueKey('library-timestamp-notes'),
                    value: 'timestamp',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.add_location_alt_outlined, size: 20),
                      title: Text('타임스탬프 메모'),
                    ),
                  ),
                  const PopupMenuItem<String>(
                    key: ValueKey('library-bible-66'),
                    value: 'bible66',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.auto_stories_rounded, size: 20),
                      title: Text('성경 66권 설교 찾기'),
                    ),
                  ),
                  if (state.capabilities.sdkInt >= 29)
                    const PopupMenuItem<String>(
                      key: ValueKey('library-import-folder'),
                      value: 'importFolder',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.create_new_folder_outlined, size: 20),
                        title: Text('폴더 불러오기'),
                      ),
                    ),
                  const PopupMenuItem<String>(
                    key: ValueKey('library-clean-completed'),
                    value: 'cleanCompleted',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.cleaning_services_outlined, size: 20),
                      title: Text('완청 파일 정리'),
                    ),
                  ),
                  if (state.capabilities.sdkInt >= 26)
                    const PopupMenuItem<String>(
                      key: ValueKey('library-legacy-recovery'),
                      value: 'legacy',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.history_rounded, size: 20),
                        title: Text('예전 녹화 복구'),
                      ),
                    ),
                  const PopupMenuItem<String>(
                    key: ValueKey('library-saved-refresh'),
                    value: 'refresh',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.refresh_rounded, size: 20),
                      title: Text('새로고침'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            key: const ValueKey('library-pull-to-refresh'),
            onRefresh: _pullToRefresh,
            child: ListView(
            controller: _tabScrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_recoverable.isNotEmpty) ...[
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.restore_rounded, color: c.accent),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '중단된 녹음·녹화 ${_recoverable.length}건을 복구할 수 있어요',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: c.ink,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  for (final item in _recoverable)
                                    OutlinedButton(
                                      onPressed: _recovering
                                          ? null
                                          : () => _recover(item.source, item.kind),
                                      child: Text(
                                        '${item.source == LiveAudioSource.cts ? "CTS" : "교회"} ${item.kind == "video" ? "녹화" : "녹음"} 복구',
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_downloadQueue.isNotEmpty) ...[
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.downloading_rounded, color: c.accent),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '다운로드 대기열 (${_downloadQueue.length})',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: c.ink,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _loadDownloadQueue,
                                    child: const Text('새로고침'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              for (var i = 0; i < _downloadQueue.length; i++) ...[
                                if (i > 0) Divider(height: 12, color: c.separator),
                                Builder(
                                  builder: (context) {
                                    final job = _downloadQueue[i];
                                    final id = job['id']?.toString() ?? '';
                                    final title = job['displayTitle']?.toString() ??
                                        job['title']?.toString() ??
                                        '다운로드';
                                    final jobState = job['state']?.toString() ?? 'waiting';
                                    final statusText = job['status']?.toString() ?? '';
                                    final errMsg = job['message']?.toString() ?? '';
                                    final subtitle = switch (jobState) {
                                      'downloading' =>
                                        statusText.isNotEmpty ? statusText : '다운로드 중…',
                                      'failed' =>
                                        errMsg.isNotEmpty ? errMsg : '다운로드 실패',
                                      _ => '대기 중',
                                    };
                                    return Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: c.ink,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                subtitle,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: jobState == 'failed'
                                                      ? c.accent
                                                      : c.secondary,
                                                ),
                                              ),
                                              if (jobState == 'downloading') ...[
                                                const SizedBox(height: 6),
                                                const LinearProgressIndicator(),
                                              ],
                                            ],
                                          ),
                                        ),
                                        if (jobState == 'failed')
                                          TextButton(
                                            onPressed: () => _retryDownloadJob(id),
                                            child: const Text('재시도'),
                                          ),
                                        TextButton(
                                          onPressed: () => _cancelDownloadJob(id),
                                          child: const Text('취소'),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      // 5.26.201: YouTube-style split, 기록 and 재생목록 are separate entries.
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                          final historyCard = _LibraryQuickCard(
                            key: const ValueKey('library-quick-history'),
                            icon: Icons.history_rounded,
                            title: '기록',
                            subtitle: '재생 기록 · ${resumeList.length}편',
                            selected: _filter == _LibraryFilter.resume,
                            onTap: () => setState(
                              () => _filter = _filter == _LibraryFilter.resume
                                  ? _LibraryFilter.all
                                  : _LibraryFilter.resume,
                            ),
                          );
                          final playlistsCard = _LibraryQuickCard(
                            key: const ValueKey('library-quick-playlists'),
                            icon: Icons.playlist_play_rounded,
                            title: '재생목록',
                            subtitle: '내가 만든 목록 · ${state.userPlaylists.length}개',
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) => const PlaylistsScreen(),
                              ),
                            ),
                          );
                          if (constraints.maxWidth < 360 && scale >= 1.5) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                historyCard,
                                const SizedBox(height: 10),
                                playlistsCard,
                              ],
                            );
                          }
                          return IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: historyCard),
                                const SizedBox(width: 10),
                                Expanded(child: playlistsCard),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      // Single-row filter bar: 4 segments + compact origin menu (Wi-Fi toggle lives in Settings).
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              key: const ValueKey('library-filter-bar'),
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: c.surfaceMuted,
                                borderRadius: BorderRadius.circular(LogosButton.radius),
                              ),
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final scale = MediaQuery.textScalerOf(context).scale(12.5) / 12.5;
                                  final fitAll = constraints.maxWidth >= 230 * scale;

                                  Widget buildChip(
                                    _LibraryFilter f, {
                                    required EdgeInsets outerPadding,
                                    required EdgeInsets innerPadding,
                                    BoxConstraints chipConstraints =
                                        const BoxConstraints(minHeight: 42),
                                  }) {
                                    return Padding(
                                      padding: outerPadding,
                                      child: Semantics(
                                        button: true,
                                        selected: _filter == f,
                                        child: GestureDetector(
                                          key: ValueKey('library-filter-${f.name}'),
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => setState(() => _filter = f),
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 160),
                                            curve: Curves.easeOutCubic,
                                            constraints: chipConstraints,
                                            alignment: Alignment.center,
                                            padding: innerPadding,
                                            decoration: BoxDecoration(
                                              color: _filter == f ? c.surface : Colors.transparent,
                                              borderRadius: BorderRadius.circular(LogosButton.radius - 3),
                                            ),
                                            child: Text(
                                              f.label,
                                              maxLines: 1,
                                              softWrap: false,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: _filter == f ? FontWeight.w700 : FontWeight.w500,
                                                color: _filter == f ? c.ink : c.secondary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }

                                  if (fitAll) {
                                    return Row(
                                      children: [
                                        for (final f in _LibraryFilter.barValues)
                                          Expanded(
                                            flex: f == _LibraryFilter.bookmarks ? 12 : 10,
                                            child: buildChip(
                                              f,
                                              outerPadding: const EdgeInsets.symmetric(horizontal: 1),
                                              innerPadding: const EdgeInsets.symmetric(horizontal: 4),
                                            ),
                                          ),
                                      ],
                                    );
                                  }

                                  return SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        for (final f in _LibraryFilter.barValues)
                                          buildChip(
                                            f,
                                            outerPadding: const EdgeInsets.symmetric(horizontal: 2),
                                            innerPadding: const EdgeInsets.symmetric(horizontal: 10),
                                            chipConstraints:
                                                const BoxConstraints(minWidth: 48, minHeight: 42),
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          if (showOffline && state.capabilities.sdkInt >= 29) ...[
                            const SizedBox(width: 8),
                            PopupMenuButton<_OriginFilter>(
                              useRootNavigator: true,
                              key: const ValueKey('library-origin-filter'),
                              tooltip: '파일 출처 필터 (${_origin.label})',
                              initialValue: _origin,
                              onSelected: (next) => setState(() => _origin = next),
                              itemBuilder: (_) => [
                                for (final origin in _OriginFilter.values)
                                  PopupMenuItem<_OriginFilter>(
                                    value: origin,
                                    child: Text(
                                      origin == _origin ? '${origin.label} ✓' : origin.label,
                                    ),
                                  ),
                              ],
                              child: Container(
                                width: 48,
                                height: 48,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _origin == _OriginFilter.all ? c.surfaceMuted : c.softRed,
                                  borderRadius: BorderRadius.circular(LogosButton.radius),
                                ),
                                child: Icon(
                                  Icons.tune_rounded,
                                  size: 20,
                                  color: _origin == _OriginFilter.all ? c.ink : c.accent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final em = MediaQuery.textScalerOf(context).scale(15);
                          final stack = showOffline && constraints.maxWidth < 160 + 10 * em;
                          final searchField = Semantics(
                            label: '보관함 검색',
                            textField: true,
                            child: TextField(
                              textInputAction: TextInputAction.done,
                              controller: _search,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                hintText: '보관함 검색',
                                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                                suffixIcon: query.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: '검색어 지우기',
                                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                        icon: const Icon(Icons.close_rounded, size: 18),
                                        onPressed: () => setState(_search.clear),
                                      ),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                              ),
                            ),
                          );
                          final sortMenu = PopupMenuButton<_LibrarySort>(
                            useRootNavigator: true,
                            tooltip: '정렬 (${_sort.label})',
                            initialValue: _sort,
                            onSelected: (next) => setState(() => _sort = next),
                            itemBuilder: (_) => [
                              for (final option in _LibrarySort.values)
                                PopupMenuItem(value: option, child: Text(option.label)),
                            ],
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: c.surfaceMuted,
                                borderRadius: BorderRadius.circular(LogosGeometry.buttonRadius),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.sort_rounded, size: 17, color: c.secondary),
                                  const SizedBox(width: 5),
                                  Text(
                                    _sort.label,
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink),
                                  ),
                                ],
                              ),
                            ),
                          );
                          if (!showOffline) return searchField;
                          if (stack) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                searchField,
                                const SizedBox(height: 8),
                                Align(alignment: Alignment.centerRight, child: sortMenu),
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: searchField),
                              const SizedBox(width: 8),
                              sortMenu,
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 14),
                      if (showResume) ...[
                        SanctuarySectionHeader(
                          title: '기록 (${resumeList.length})',
                          compact: true,
                          actionLabel: resumeList.isEmpty ? null : '기록 전체 지우기',
                          onAction: resumeList.isEmpty
                              ? null
                              : () async {
                                  final ok = await confirmDelete(
                                    context,
                                    title: '기록을 모두 지울까요?',
                                    confirmLabel: '지우기',
                                    confirmKey: const ValueKey('resume-clear-confirm'),
                                  );
                                  if (ok) await state.clearResumeHistory();
                                },
                        ),
                        if (resumeList.isEmpty)
                          SanctuaryCard(
                            tone: SanctuaryCardTone.tonal,
                            child: Text(
                              query.isEmpty
                                  ? '시청하던 말씀을 잠시 멈추면 이곳에 기록이 저장돼요.'
                                  : '검색 조건에 맞는 기록이 없어요.',
                              style: TextStyle(fontSize: 14, height: 1.45, color: c.secondary),
                            ),
                          )
                        else
                          ...resumeList.map(
                            (record) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: LongPressVideoPreview(
                                          inlineBelow: true,
                                source: record.audioOnly
                                    ? const PreviewSource.audio()
                                    : PreviewSource.video(
                                        title: record.toVideoItem().title,
                                        url: record.toVideoItem().url,
                                        thumbnail: record.thumbnail,
                                      ),
                                child: SanctuaryCard(
                                tone: SanctuaryCardTone.tonal,
                                onTap: () {
                                  void open() => openPlaybackScreen(
                                    context,
                                    record.toVideoItem(),
                                    audioOnly: record.audioOnly,
                                    startAtMs: record.positionMs,
                                  );
                                  if (_selectForPane(record.toVideoItem().title, '재생 기록', open)) return;
                                  open();
                                },
                                child: Row(
                                  children: [
                                    Container(
                                      width: 72,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        color: c.surfaceMuted,
                                        borderRadius: BorderRadius.circular(10),
                                        
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          record.thumbnail.isNotEmpty
                                              ? Image.network(
                                                  record.thumbnail,
                                                  cacheWidth: 240,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, _, _) => Icon(
                                                    Icons.play_arrow_rounded,
                                                    color: c.secondary,
                                                  ),
                                                )
                                              : Icon(
                                                  record.audioOnly
                                                      ? Icons.headphones_rounded
                                                      : Icons.play_arrow_rounded,
                                                  color: c.secondary,
                                                ),
                                          if (record.positionMs > 1000 && record.durationMs > 0)
                                            Positioned(
                                              left: 0,
                                              right: 0,
                                              bottom: 0,
                                              child: LinearProgressIndicator(
                                                key: const ValueKey('library-resume-progress'),
                                                value: record.progress,
                                                minHeight: 3,
                                                backgroundColor: c.softAccentBorder,
                                                valueColor: AlwaysStoppedAnimation<Color>(c.liveDot),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            record.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w700,
                                              color: c.ink,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 4,
                                            crossAxisAlignment: WrapCrossAlignment.center,
                                            children: [
                                              SanctuaryStatusBadge(
                                                label: record.durationMs > 0
                                                    ? '${formatDurationMs(record.positionMs)} / ${formatDurationMs(record.durationMs)}'
                                                    : formatDurationMs(record.positionMs),
                                                highlighted: true,
                                              ),
                                              if (record.date.isNotEmpty)
                                                Text(
                                                  record.date,
                                                  style: TextStyle(fontSize: 12, color: c.tertiary),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      key: ValueKey('library-resume-delete-${record.key}'),
                                      onPressed: () async {
                                        final ok = await confirmDelete(
                                          context,
                                          title: '이 재생 기록을 삭제할까요?',
                                          message: '‘${record.title}’의 이어보기 기록이 지워져요.',
                                          confirmKey: const ValueKey('resume-delete-confirm'),
                                        );
                                        if (ok) await state.removeResume(record.key);
                                      },
                                      tooltip: '삭제',
                                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                      icon: Icon(Icons.close_rounded, size: 19, color: c.tertiary),
                                    ),
                                  ],
                                ),
                              ),
                                ),
                            ),
                          ),
                      ],
                      if (showBookmarks &&
                          (_filter == _LibraryFilter.bookmarks || bookmarkList.isNotEmpty)) ...[
                        SanctuarySectionHeader(
                          title: '북마크 (${bookmarkList.length})',
                          compact: true,
                        ),
                        if (bookmarkList.isEmpty)
                          SanctuaryCard(
                            tone: SanctuaryCardTone.tonal,
                            child: Text(
                              query.isEmpty
                                  ? '듣다가 기억하고 싶은 시점을 눌러 남겨 보세요.'
                                  : '검색 조건에 맞는 북마크가 없어요.',
                              style: TextStyle(fontSize: 14, height: 1.45, color: c.secondary),
                            ),
                          )
                        else
                          for (final mark in bookmarkList)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: LongPressVideoPreview(
                                          inlineBelow: true,
                                source: mark.audioOnly
                                    ? const PreviewSource.audio()
                                    : PreviewSource.video(
                                        title: mark.video.title,
                                        url: mark.video.url,
                                        thumbnail: mark.video.thumbnail,
                                      ),
                                child: SanctuaryCard(
                                key: ValueKey('library-bookmark-${mark.id}'),
                                tone: SanctuaryCardTone.tonal,
                                onTap: () {
                                  if (_useTwoPane &&
                                      _selectForPane(
                                        mark.video.title,
                                        mark.memo.isEmpty ? '구간 북마크' : mark.memo,
                                        () => openPlaybackScreen(
                                          context,
                                          mark.video,
                                          audioOnly: mark.audioOnly,
                                          startAtMs: mark.positionMs,
                                        ),
                                      ) &&
                                      !AppState.isBibleCollegeNote(mark)) {
                                    return;
                                  }
                                  // 5.26.201: 성경대학 필기 opens the lecture player.
                                  if (AppState.isBibleCollegeNote(mark)) {
                                    final lecture = BibleCollegeVideo(
                                      videoId: mark.video.seq,
                                      title: mark.video.title,
                                      playlistId: '',
                                      thumbnailUrl: mark.video.thumbnail,
                                    );
                                    Navigator.of(context, rootNavigator: true).push<void>(
                                      LogosSheetRoute<void>(
                                        builder: (_) => BibleCollegePlayerScreen(
                                          initialVideo: lecture,
                                          playlistTitle: mark.video.date.isEmpty
                                              ? '성경대학'
                                              : mark.video.date,
                                          playlistVideos: [lecture],
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  openPlaybackScreen(
                                    context,
                                    mark.video,
                                    audioOnly: mark.audioOnly,
                                    startAtMs: mark.positionMs,
                                  );
                                },
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final compactRow = constraints.maxWidth < 340 &&
                                        MediaQuery.textScalerOf(context).scale(14) / 14 >= 1.4;
                                    final timePill = Container(
                                      constraints: const BoxConstraints(minWidth: 60, minHeight: 36),
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: c.surfaceMuted,
                                        borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
                                      ),
                                      child: Center(
                                        widthFactor: 1,
                                        heightFactor: 1,
                                        child: Text(
                                          AppState.isBibleCollegeNote(mark)
                                              ? '필기'
                                              : formatDurationMs(mark.positionMs),
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: c.accent,
                                          ),
                                        ),
                                      ),
                                    );
                                    final textBlock = Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          mark.video.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: c.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          mark.memo.isEmpty ? '구간 북마크' : mark.memo,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 12.5, color: c.secondary),
                                        ),
                                      ],
                                    );
                                    final copyBtn = BookmarkCopyButton(bookmark: mark);
                                    final deleteBtn = IconButton(
                                      key: ValueKey('library-bookmark-delete-${mark.id}'),
                                      tooltip: '삭제',
                                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                      icon: Icon(Icons.close_rounded, size: 19, color: c.tertiary),
                                      onPressed: () async {
                                        final ok = await confirmDelete(
                                          context,
                                          title: '이 북마크를 삭제할까요?',
                                          message: mark.memo.isEmpty ? null : '메모도 함께 지워져요.',
                                          confirmKey: const ValueKey('bookmark-delete-confirm'),
                                        );
                                        if (ok) await state.removeBookmark(mark.id);
                                      },
                                    );
                                    if (compactRow) {
                                      return Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          timePill,
                                          const SizedBox(height: 8),
                                          textBlock,
                                          const SizedBox(height: 4),
                                          Wrap(
                                            spacing: 4,
                                            crossAxisAlignment: WrapCrossAlignment.center,
                                            children: [copyBtn, deleteBtn],
                                          ),
                                        ],
                                      );
                                    }
                                    return Row(
                                      children: [
                                        timePill,
                                        const SizedBox(width: 12),
                                        Expanded(child: textBlock),
                                        copyBtn,
                                        deleteBtn,
                                      ],
                                    );
                                  },
                                ),
                              ),
                                ),
                            ),
                        const SizedBox(height: 6),
                      ],
                      if (showOffline)
                        FutureBuilder<List<Map<Object?, Object?>>?>(
                          future: _local,
                          builder: (_, result) {
                            final rows = (result.data ?? const <Map<Object?, Object?>>[]).where((row) {
                              final kind = row['kind'];
                              final origin = row['origin']?.toString() ?? 'recording';
                              final rawName = row['name']?.toString() ?? '';
                              final display = formatSavedFileDisplay(rawName);
                              final matchKind = _filter == _LibraryFilter.video
                                  ? kind == 'video'
                                  : _filter == _LibraryFilter.audio
                                      ? kind == 'audio'
                                      : kind == 'audio' || kind == 'video';
                              final matchOrigin = _origin == _OriginFilter.all ||
                                  (_origin == _OriginFilter.download && origin == 'download') ||
                                  (_origin == _OriginFilter.recording && (origin == 'recording' || origin == 'imported')) ||
                                  (_origin == _OriginFilter.edited && origin == 'edited');
                              final matchQuery = query.isEmpty ||
                                  rawName.toLowerCase().contains(query) ||
                                  display.title.toLowerCase().contains(query);
                              return matchKind && matchOrigin && matchQuery;
                            }).toList();
                            switch (_sort) {
                              case _LibrarySort.newest:
                                rows.sort((a, b) =>
                                    ((b['dateSeconds'] as int?) ?? 0).compareTo((a['dateSeconds'] as int?) ?? 0));
                              case _LibrarySort.name:
                                rows.sort((a, b) =>
                                    (a['name']?.toString() ?? '').compareTo(b['name']?.toString() ?? ''));
                              case _LibrarySort.size:
                                rows.sort((a, b) =>
                                    ((b['bytes'] as int?) ?? 0).compareTo((a['bytes'] as int?) ?? 0));
                            }
                            final totalBytes = rows.fold<int>(0, (sum, r) => sum + ((r['bytes'] as int?) ?? 0));
                            final totalLabel = totalBytes >= 1073741824
                                ? '${(totalBytes / 1073741824).toStringAsFixed(1)} GB'
                                : '${(totalBytes / 1048576).toStringAsFixed(1)} MB';
                            final sectionPrefix = _origin == _OriginFilter.all
                                ? '저장된 파일'
                                : '저장된 파일 · ${_origin.label}';
                            final headerTitle = rows.isEmpty
                                ? sectionPrefix
                                : '$sectionPrefix (${rows.length} · $totalLabel)';
                            final deletableRows = rows.where(_isRowDeletable).toList(growable: false);
                            final selectedRows = deletableRows
                                .where((r) => _selectedUris.contains(r['uri']?.toString() ?? ''))
                                .toList(growable: false);
                            final allSelected =
                                deletableRows.isNotEmpty && selectedRows.length == deletableRows.length;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                OverflowBar(
                                  alignment: MainAxisAlignment.spaceBetween,
                                  overflowAlignment: OverflowBarAlignment.start,
                                  spacing: 8,
                                  children: [
                                    SanctuarySectionHeader(
                                      title: headerTitle,
                                      compact: true,
                                    ),
                                    Wrap(
                                      spacing: 4,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        if (deletableRows.isNotEmpty)
                                          TextButton(
                                            key: const ValueKey('library-select-mode-toggle'),
                                            onPressed: _batchDeleting ? null : _toggleSelectionMode,
                                            style: TextButton.styleFrom(
                                              minimumSize: const Size(48, 48),
                                              padding: const EdgeInsets.symmetric(horizontal: 8),
                                            ),
                                            child: Text(_selectionMode ? '완료' : '선택'),
                                          ),
                                        if (state.capabilities.sdkInt >= 29 && !_selectionMode)
                                          Tooltip(
                                            message: '파일 불러오기 (길게 누르면 폴더 불러오기)',
                                            child: TextButton.icon(
                                              key: const ValueKey('library-saved-import'),
                                              onPressed: () => _importSaved(),
                                              onLongPress: () => _importSaved(folder: true),
                                              style: TextButton.styleFrom(
                                                minimumSize: const Size(48, 48),
                                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                              ),
                                              icon: const Icon(Icons.add_rounded, size: 18),
                                              label: const Text('불러오기'),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                                if (_selectionMode && deletableRows.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: SanctuaryCard(
                                      key: const ValueKey('library-batch-bar'),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      child: Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          TextButton(
                                            key: const ValueKey('library-batch-select-all'),
                                            onPressed: _batchDeleting
                                                ? null
                                                : () => setState(() {
                                                      if (allSelected) {
                                                        _selectedUris.clear();
                                                      } else {
                                                        _selectedUris
                                                          ..clear()
                                                          ..addAll(deletableRows
                                                              .map((r) => r['uri']?.toString() ?? '')
                                                              .where((u) => u.isNotEmpty));
                                                      }
                                                    }),
                                            child: Text(allSelected ? '선택 해제' : '전체 선택'),
                                          ),
                                          TextButton(
                                            key: const ValueKey('library-batch-select-completed'),
                                            onPressed: _batchDeleting
                                                ? null
                                                : () {
                                                    final done = findCompletedSavedRows(
                                                      deletableRows,
                                                      resumeMap: state.resumeMap,
                                                      isCompleted: AudioPreferences209.instance.isCompleted,
                                                    );
                                                    setState(() {
                                                      _selectedUris
                                                        ..clear()
                                                        ..addAll(done
                                                            .map((r) => r['uri']?.toString() ?? '')
                                                            .where((u) => u.isNotEmpty));
                                                    });
                                                    if (done.isEmpty) {
                                                      ScaffoldMessenger.of(context)
                                                        ..clearSnackBars()
                                                        ..showSnackBar(const SnackBar(
                                                          content: Text('완청한 저장 파일이 없어요.'),
                                                        ));
                                                    }
                                                  },
                                            child: const Text('완청 선택'),
                                          ),
                                          FilledButton.icon(
                                            key: const ValueKey('library-batch-delete-btn'),
                                            onPressed: selectedRows.isEmpty || _batchDeleting
                                                ? null
                                                : () => unawaited(_deleteBatchRows(
                                                      state,
                                                      selectedRows,
                                                      dialogTitle: '선택한 파일 삭제',
                                                      emptyMessage: '삭제할 파일을 먼저 선택해 주세요.',
                                                    )),
                                            icon: const Icon(Icons.delete_outline_rounded, size: 18),
                                            label: Text('선택 삭제 (${selectedRows.length})'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                if (state.capabilities.sdkInt >= 29 && _legacyPermission == false)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: SanctuaryCard(
                                      key: const ValueKey('library-legacy-permission-banner'),
                                      onTap: _legacyRequesting ? null : _requestLegacyPermission,
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                      child: Row(
                                        children: [
                                          Icon(Icons.history_rounded, size: 20, color: c.accent),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              '예전 녹음·녹화 불러오기',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                                color: c.ink,
                                              ),
                                            ),
                                          ),
                                          Icon(Icons.chevron_right_rounded, size: 20, color: c.secondary),
                                        ],
                                      ),
                                    ),
                                  ),
                                if (result.connectionState != ConnectionState.done)
                                  const Text('저장 파일을 불러오는 중…')
                                else if (result.hasError)
                                  const Text('저장 파일을 불러오지 못했어요.')
                                else if (result.data == null)
                                  const Text('이 기기에서는 저장 파일을 볼 수 없어요.')
                                else if (rows.isEmpty)
                                  const Text('저장된 파일이 없어요.'),
                                for (final row in rows)
                                  Builder(builder: (context) {
                                    final rawName = row['name']?.toString() ?? '저장 파일';
                                    final display = formatSavedFileDisplay(rawName);
                                    final rowUri = row['uri']?.toString() ?? '';
                                    final hasStt = _cachedSttUris.contains(rowUri);
                                    final bytes = row['bytes'] as int? ?? 0;
                                    final sizeText = bytes >= 1073741824
                                        ? '${(bytes / 1073741824).toStringAsFixed(1)} GB'
                                        : bytes > 0
                                            ? '${(bytes / 1048576).toStringAsFixed(1)} MB'
                                            : '';
                                    final meta = [
                                      _originLabel(row),
                                      if (sizeText.isNotEmpty) sizeText,
                                      if ((row['dateSeconds'] as int? ?? 0) > 0)
                                        _formatDate(row['dateSeconds'] as int),
                                      if (hasStt) '받아쓰기',
                                    ].join(' · ');
                                    final compactSavedRow = !_selectionMode &&
                                        MediaQuery.sizeOf(context).width < 360 &&
                                        MediaQuery.textScalerOf(context).scale(14) / 14 >= 1.4;
                                    final sttButton = IconButton(
                                      key: ValueKey('library-stt-${row['uri'] ?? row['name']}'),
                                      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                      tooltip: hasStt ? '받아쓰기 보기' : 'AI 텍스트 변환',
                                      icon: Icon(
                                        hasStt
                                            ? Icons.article_rounded
                                            : Icons.auto_awesome_rounded,
                                        size: 20,
                                        color: hasStt ? c.ink : c.secondary,
                                      ),
                                      onPressed: () => _openSttTranscript(row),
                                    );
                                    final fileMenu = PopupMenuButton<String>(
                                      useRootNavigator: true,
                                      tooltip: '파일 작업',
                                      onSelected: (action) async {
                                        if (action == 'sttTranscribe') {
                                          await _openSttTranscript(row);
                                          return;
                                        }
                                        if (action == 'deleteSaved') {
                                          await _deleteSaved(row);
                                          return;
                                        }
                                        if (action == 'renameSaved') {
                                          if (rowUri.isEmpty) return;
                                          final renamed = await showRenameRecordingDialog(
                                            context,
                                            uri: rowUri,
                                            currentName: rawName,
                                          );
                                          if (renamed && mounted) _reload();
                                          return;
                                        }
                                        final uri = Uri.tryParse(rowUri);
                                        if (uri == null || uri.scheme != 'content') return;
                                        if (action == 'notebookSaved') {
                                          final confirmed = await showDialog<bool>(
                                            context: context,
                                            builder: (dialog) => AlertDialog(
                                              title: const Text('NotebookLM으로 보내기'),
                                              content: Text('$rawName 파일을 NotebookLM으로 보낼까요?'),
                                              actions: [
                                                TextButton(
                                                  onPressed: () => Navigator.pop(dialog, false),
                                                  child: const Text('취소'),
                                                ),
                                                TextButton(
                                                  onPressed: () => Navigator.pop(dialog, true),
                                                  child: const Text('보내기'),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (confirmed != true || !context.mounted) return;
                                        }
                                        await phonePage(context, action, uri: uri, title: rawName);
                                      },
                                      itemBuilder: (_) => [
                                        PopupMenuItem(
                                          value: 'sttTranscribe',
                                          child: Text(hasStt ? '받아쓰기 보기' : 'AI 텍스트 변환'),
                                        ),
                                        const PopupMenuItem(value: 'renameSaved', child: Text('이름 변경')),
                                        const PopupMenuItem(value: 'shareSaved', child: Text('공유')),
                                        const PopupMenuItem(value: 'notebookSaved', child: Text('NotebookLM으로 보내기')),
                                        const PopupMenuItem(value: 'deleteSaved', child: Text('삭제')),
                                      ],
                                    );
                                    if (_highlightSaved != null && _highlightSaved == rowUri) {
                                      if (_scrollToSaved) {
                                        _scrollToSaved = false;
                                        WidgetsBinding.instance.addPostFrameCallback((_) {
                                          final target = _savedHighlightKey.currentContext;
                                          if (mounted && target != null && target.mounted) {
                                            Scrollable.ensureVisible(target, alignment: 0.2);
                                          }
                                        });
                                      }
                                      return Container(
                                        key: _savedHighlightKey,
                                        decoration: BoxDecoration(
                                          border: Border.all(color: c.accent, width: 2),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        child: LongPressVideoPreview(
                                      inlineBelow: true,
                                      source: row['kind'] == 'video' &&
                                              Uri.tryParse(rowUri) != null
                                          ? PreviewSource.localVideo(
                                              title: display.title,
                                              uri: Uri.parse(rowUri),
                                            )
                                          : const PreviewSource.audio(),
                                      child: ListTile(
                                        contentPadding: const EdgeInsets.only(left: 14, right: 4),
                                        horizontalTitleGap: 10,
                                        leading: _selectionMode
                                            ? Checkbox(
                                                value: _selectedUris.contains(rowUri),
                                                onChanged: !_isRowDeletable(row)
                                                    ? null
                                                    : (checked) {
                                                        if (rowUri.isEmpty) return;
                                                        setState(() {
                                                          if (checked == true) {
                                                            _selectedUris.add(rowUri);
                                                          } else {
                                                            _selectedUris.remove(rowUri);
                                                          }
                                                        });
                                                      },
                                              )
                                            : Icon(row['kind'] == 'video' ? Icons.videocam : Icons.headphones),
                                        title: Text(
                                          display.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: c.ink,
                                          ),
                                        ),
                                        subtitle: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              meta,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: c.secondary,
                                              ),
                                            ),
                                            if (display.rawName != null)
                                              Text(
                                                display.rawName!,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: c.tertiary,
                                                ),
                                              ),
                                            if (compactSavedRow)
                                              Padding(
                                                padding: const EdgeInsets.only(top: 4),
                                                child: Wrap(
                                                  spacing: 4,
                                                  crossAxisAlignment: WrapCrossAlignment.center,
                                                  children: [sttButton, fileMenu],
                                                ),
                                              ),
                                          ],
                                        ),
                                        trailing: (_selectionMode || compactSavedRow)
                                            ? null
                                            : Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [sttButton, fileMenu],
                                              ),
                                        onTap: () async {
                                          if (_selectionMode) {
                                            if (!_isRowDeletable(row)) return;
                                            if (rowUri.isEmpty) return;
                                            setState(() {
                                              if (!_selectedUris.remove(rowUri)) _selectedUris.add(rowUri);
                                            });
                                            return;
                                          }
                                          if (_useTwoPane) {
                                            setState(() => _paneDetail = (
                                              display.title,
                                              row['kind'] == 'video' ? '영상' : '음성',
                                              () async {
                                                final uri = Uri.tryParse(rowUri);
                                                if (uri == null) return;
                                                await state.playback.stop();
                                                if (!context.mounted) return;
                                                await Navigator.of(context, rootNavigator: true).push<void>(
                                                  LogosSheetRoute<void>(
                                                    builder: (_) => LocalSavedMedia(
                                                      uri: uri,
                                                      title: rawName,
                                                      video: row['kind'] == 'video',
                                                    ),
                                                  ),
                                                );
                                                if (mounted) _reload();
                                              },
                                            ));
                                            return;
                                          }
                                          final uri = Uri.tryParse(rowUri);
                                          if (uri == null ||
                                              uri.scheme != 'content' ||
                                              !(uri.authority == 'media' ||
                                                  uri.authority.endsWith('.savedmedia') ||
                                                  row['origin'] == 'imported')) {
                                            return;
                                          }
                                          await state.playback.stop();
                                          if (!context.mounted) return;
                                          await Navigator.of(context, rootNavigator: true).push<void>(
                                            LogosSheetRoute<void>(
                                              builder: (_) => LocalSavedMedia(
                                                uri: uri,
                                                title: rawName,
                                                video: row['kind'] == 'video',
                                              ),
                                            ),
                                          );
                                          if (mounted) _reload();
                                        },
                                      ),
                                    ),
                                      );
                                    }
                                    return LongPressVideoPreview(
                                      inlineBelow: true,
                                      source: row['kind'] == 'video' &&
                                              Uri.tryParse(rowUri) != null
                                          ? PreviewSource.localVideo(
                                              title: display.title,
                                              uri: Uri.parse(rowUri),
                                            )
                                          : const PreviewSource.audio(),
                                      child: ListTile(
                                        contentPadding: const EdgeInsets.only(left: 14, right: 4),
                                        horizontalTitleGap: 10,
                                        leading: _selectionMode
                                            ? Checkbox(
                                                value: _selectedUris.contains(rowUri),
                                                onChanged: !_isRowDeletable(row)
                                                    ? null
                                                    : (checked) {
                                                        if (rowUri.isEmpty) return;
                                                        setState(() {
                                                          if (checked == true) {
                                                            _selectedUris.add(rowUri);
                                                          } else {
                                                            _selectedUris.remove(rowUri);
                                                          }
                                                        });
                                                      },
                                              )
                                            : Icon(row['kind'] == 'video' ? Icons.videocam : Icons.headphones),
                                        title: Text(
                                          display.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: c.ink,
                                          ),
                                        ),
                                        subtitle: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              meta,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: c.secondary,
                                              ),
                                            ),
                                            if (display.rawName != null)
                                              Text(
                                                display.rawName!,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: c.tertiary,
                                                ),
                                              ),
                                            if (compactSavedRow)
                                              Padding(
                                                padding: const EdgeInsets.only(top: 4),
                                                child: Wrap(
                                                  spacing: 4,
                                                  crossAxisAlignment: WrapCrossAlignment.center,
                                                  children: [sttButton, fileMenu],
                                                ),
                                              ),
                                          ],
                                        ),
                                        trailing: (_selectionMode || compactSavedRow)
                                            ? null
                                            : Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [sttButton, fileMenu],
                                              ),
                                        onTap: () async {
                                          if (_selectionMode) {
                                            if (!_isRowDeletable(row)) return;
                                            if (rowUri.isEmpty) return;
                                            setState(() {
                                              if (!_selectedUris.remove(rowUri)) _selectedUris.add(rowUri);
                                            });
                                            return;
                                          }
                                          if (_useTwoPane) {
                                            setState(() => _paneDetail = (
                                              display.title,
                                              row['kind'] == 'video' ? '영상' : '음성',
                                              () async {
                                                final uri = Uri.tryParse(rowUri);
                                                if (uri == null) return;
                                                await state.playback.stop();
                                                if (!context.mounted) return;
                                                await Navigator.of(context, rootNavigator: true).push<void>(
                                                  LogosSheetRoute<void>(
                                                    builder: (_) => LocalSavedMedia(
                                                      uri: uri,
                                                      title: rawName,
                                                      video: row['kind'] == 'video',
                                                    ),
                                                  ),
                                                );
                                                if (mounted) _reload();
                                              },
                                            ));
                                            return;
                                          }
                                          final uri = Uri.tryParse(rowUri);
                                          if (uri == null ||
                                              uri.scheme != 'content' ||
                                              !(uri.authority == 'media' ||
                                                  uri.authority.endsWith('.savedmedia') ||
                                                  row['origin'] == 'imported')) {
                                            return;
                                          }
                                          await state.playback.stop();
                                          if (!context.mounted) return;
                                          await Navigator.of(context, rootNavigator: true).push<void>(
                                            LogosSheetRoute<void>(
                                              builder: (_) => LocalSavedMedia(
                                                uri: uri,
                                                title: rawName,
                                                video: row['kind'] == 'video',
                                              ),
                                            ),
                                          );
                                          if (mounted) _reload();
                                        },
                                      ),
                                    );
                                  }),
                              ],
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          ),
        ),
      ],
      ),
    );
    // 5.26.210: foldables / tablets (>= 900dp) show the list beside a detail pane.
    return LayoutBuilder(
      builder: (context, box) {
        final twoPane = box.maxWidth >= 900;
        _useTwoPane = twoPane;
        if (!twoPane) return column;
        final detail = _paneDetail;
        return Row(
          key: const ValueKey('library-two-pane'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 11, child: column),
            const VerticalDivider(width: 1),
            Expanded(
              flex: 9,
              child: detail == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          '항목을 누르면 여기에 자세히 보여요.',
                          style: TextStyle(fontSize: 14, color: c.secondary),
                        ),
                      ),
                    )
                  : ListView(
                      key: const ValueKey('library-detail-pane'),
                      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MiniPlayerClearance.of(context)),
                      children: [
                        Text(detail.$1,
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c.ink)),
                        const SizedBox(height: 8),
                        Text(detail.$2, style: TextStyle(fontSize: 14, height: 1.45, color: c.secondary)),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          key: const ValueKey('library-detail-open'),
                          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                          onPressed: detail.$3,
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('열기'),
                        ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// 5.26.201: top quick-entry card in 보관함 (`기록` / `재생목록`).
class _LibraryQuickCard extends StatelessWidget {
  const _LibraryQuickCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Semantics(
      button: true,
      selected: selected,
      child: SanctuaryCard(
        tone: selected ? SanctuaryCardTone.featured : SanctuaryCardTone.tonal,
        borderColor: selected ? c.accent : null,
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        onTap: onTap,
        child: Row(
          children: [
            SanctuaryIconTile(
              icon: icon,
              size: 36,
              backgroundColor: selected ? c.softRed : c.iconTileBg,
              iconColor: selected ? c.accent : c.iconTileInk,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: c.ink),
                  ),
                  const SizedBox(height: 2),
                  if (subtitle.contains(' · '))
                    Builder(builder: (context) {
                      // Keep the separator and count with the preceding word.
                      final sep = subtitle.lastIndexOf(' · ');
                      final before = subtitle.lastIndexOf(' ', sep - 1);
                      final style = TextStyle(fontSize: 12.5, height: 1.35, color: c.secondary);
                      if (before < 0) {
                        return Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: style);
                      }
                      return Semantics(
                        label: subtitle,
                        excludeSemantics: true,
                        child: Wrap(
                          spacing: 3.5,
                          children: [
                            Text(subtitle.substring(0, before), style: style),
                            Text(
                              subtitle.substring(before + 1),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: style,
                            ),
                          ],
                        ),
                      );
                    })
                  else
                    Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, height: 1.35, color: c.secondary),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: c.tertiary),
          ],
        ),
      ),
    );
  }
}
