import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/church_api.dart';
import '../data/church_guide_api.dart';
import '../data/models.dart';
import 'anonymous_stats_214.dart';
import 'local_store.dart';
import 'church_update_alerts.dart';
import 'native_bridge.dart';
import 'playback_controller.dart';
import '../widgets/video_preview_overlay.dart';

class AppState extends ChangeNotifier {
  AppState({
    required this.store,
    required this.api,
    required this.guideApi,
    required this.playback,
    this.nativeBridge = const NativeBridge(),
  }) {
    _themeMode = store.loadThemeMode();
    _homeLayout = store.loadHomeLayout();
    _recentSearches = store.loadRecentSearches();
    _resumeRecords = store.loadResumeMap();
    _guideFontSize = store.loadGuideFontSize();
    _ambientPlayerBg = store.loadAmbientPlayerBg();
    _userPlaylists = store.loadUserPlaylists().toList();
    _bookmarks = store.loadBookmarks().toList();
    updates = ChurchUpdateAlerts.forApi(guideApi);
    updates.addListener(notifyListeners);
    _themeModeNotifier = ValueNotifier<ThemeMode>(materialThemeMode);
    _lastResumeRevision = playback.resumeRevision;
    _playbackStructureSignature = _computePlaybackSignature();
    playback.addListener(_onPlaybackChanged);
  }

  final LocalStore store;
  final ChurchApi api;
  final ChurchGuideApi guideApi;
  final PlaybackController playback;
  final NativeBridge nativeBridge;

  /// 5.26.202: 교우소식 · 교회 주보 new-post alerts and `N` badges.
  late final ChurchUpdateAlerts updates;

  late AppThemePreference _themeMode;
  late final ValueNotifier<ThemeMode> _themeModeNotifier;
  int _lastResumeRevision = 0;
  Object? _playbackStructureSignature;

  ValueListenable<ThemeMode> get themeModeListenable => _themeModeNotifier;
  late List<HomeCardSetting> _homeLayout;
  late List<String> _recentSearches;
  late Map<String, ResumeRecord> _resumeRecords;
  late double _guideFontSize;
  late bool _ambientPlayerBg;
  late List<UserPlaylist> _userPlaylists;
  late List<SermonBookmark> _bookmarks;
  NativeCapabilities _capabilities = NativeCapabilities.fallback;
  PlaybackSettings _playbackSettings = const PlaybackSettings();
  String _appVersion = '';

  AppThemePreference get themeMode => _themeMode;
  List<HomeCardSetting> get homeLayout => List.unmodifiable(_homeLayout);
  List<String> get recentSearches => List.unmodifiable(_recentSearches);
  Map<String, ResumeRecord> get resumeMap => Map.unmodifiable(_resumeRecords);
  double get guideFontSize => _guideFontSize;
  /// 5.26.222: ambient player background is always on.
  bool get ambientPlayerBg => true;
  List<UserPlaylist> get userPlaylists => List.unmodifiable(_userPlaylists);

  /// 5.26.183: sermon bookmarks, newest first.
  List<SermonBookmark> get bookmarks => List.unmodifiable(_bookmarks);

  List<SermonBookmark> bookmarksFor(VideoItem video) {
    final key = video.resumeKey;
    final list = _bookmarks
        .where((b) => b.videoKey == key || (b.video.url.isNotEmpty && b.video.url == video.url))
        .toList()
      ..sort((a, b) => a.positionMs.compareTo(b.positionMs));
    return list;
  }

  Future<SermonBookmark> addBookmark(
    VideoItem video, {
    required int positionMs,
    String memo = '',
    bool audioOnly = false,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final bookmark = SermonBookmark(
      id: 'bm_${now}_${_bookmarks.length}',
      video: video,
      videoKey: video.resumeKey,
      positionMs: positionMs < 0 ? 0 : positionMs,
      createdAtMs: now,
      memo: memo.trim(),
      audioOnly: audioOnly,
    );
    _bookmarks = [bookmark, ..._bookmarks];
    await store.saveBookmarks(_bookmarks);
    notifyListeners();
    return bookmark;
  }

  Future<void> updateBookmarkMemo(String id, String memo) async {
    final idx = _bookmarks.indexWhere((b) => b.id == id);
    if (idx < 0) return;
    final updated = List<SermonBookmark>.from(_bookmarks);
    updated[idx] = updated[idx].copyWith(memo: memo.trim());
    _bookmarks = updated;
    await store.saveBookmarks(_bookmarks);
    notifyListeners();
  }

  Future<void> removeBookmark(String id) async {
    final before = _bookmarks.length;
    _bookmarks = _bookmarks.where((b) => b.id != id).toList();
    if (_bookmarks.length == before) return;
    await store.saveBookmarks(_bookmarks);
    notifyListeners();
  }

  /// 5.26.201: 성경대학 lecture notes live in the sermon bookmark store under a
  /// `biblecollege:<videoId>` key, so they are included in JSON backup/restore
  /// and shown in 보관함 북마크, without colliding with sermon bookmarks.
  static const String bibleCollegeNotePrefix = 'biblecollege:';

  static String bibleCollegeNoteKey(String videoId) => '$bibleCollegeNotePrefix$videoId';

  static bool isBibleCollegeNote(SermonBookmark b) =>
      b.videoKey.startsWith(bibleCollegeNotePrefix);

  SermonBookmark? bibleCollegeNote(String videoId) {
    final key = bibleCollegeNoteKey(videoId);
    for (final b in _bookmarks) {
      if (b.videoKey == key) return b;
    }
    return null;
  }

  String bibleCollegeNoteText(String videoId) => bibleCollegeNote(videoId)?.memo ?? '';

  /// Saves (or clears, when [text] is blank) the note for one lecture.
  Future<void> saveBibleCollegeNote({
    required String videoId,
    required String title,
    required String url,
    String thumbnail = '',
    String playlistTitle = '',
    required String text,
  }) async {
    final key = bibleCollegeNoteKey(videoId);
    final trimmed = text.trim();
    final idx = _bookmarks.indexWhere((b) => b.videoKey == key);
    if (trimmed.isEmpty) {
      if (idx < 0) return;
      _bookmarks = List<SermonBookmark>.from(_bookmarks)..removeAt(idx);
    } else if (idx >= 0) {
      if (_bookmarks[idx].memo == trimmed) return;
      final updated = List<SermonBookmark>.from(_bookmarks);
      updated[idx] = updated[idx].copyWith(memo: trimmed);
      _bookmarks = updated;
    } else {
      final now = DateTime.now().millisecondsSinceEpoch;
      _bookmarks = [
        SermonBookmark(
          id: 'bcnote_${videoId}_$now',
          video: VideoItem(
            title: title,
            date: playlistTitle,
            url: url,
            thumbnail: thumbnail,
            seq: videoId,
            category: '성경대학',
            source: 'biblecollege',
          ),
          videoKey: key,
          positionMs: 0,
          createdAtMs: now,
          memo: trimmed,
        ),
        ..._bookmarks,
      ];
    }
    await store.saveBookmarks(_bookmarks);
    notifyListeners();
  }

  /// Reloads cached Flutter-side data after a backup restore.
  void reloadFromStore() {
    _themeMode = store.loadThemeMode();
    _themeModeNotifier.value = materialThemeMode;
    _homeLayout = store.loadHomeLayout();
    _recentSearches = store.loadRecentSearches();
    _guideFontSize = store.loadGuideFontSize();
    _ambientPlayerBg = store.loadAmbientPlayerBg();
    _userPlaylists = store.loadUserPlaylists().toList();
    _bookmarks = store.loadBookmarks().toList();
    _resumeRecords = store.loadResumeMap();
    playback.reloadAutoPlayNext();
    playback.applyStoredSpeed();
    notifyListeners();
  }

  Future<void> setAmbientPlayerBg(bool enabled) async {
    if (_ambientPlayerBg == enabled) return;
    _ambientPlayerBg = enabled;
    await store.saveAmbientPlayerBg(enabled);
    notifyListeners();
  }
  NativeCapabilities get capabilities => _capabilities;
  PlaybackSettings get playbackSettings => _playbackSettings;
  String get appVersion => _appVersion;

  Future<void> refreshPlaybackSettings() async {
    _playbackSettings = await nativeBridge.getPlaybackSettings();
    playback.setBackgroundAudioEnabled(_playbackSettings.backgroundAudio);
    // 5.26.202: apply the saved 화면 방향 setting to the whole app.
    unawaited(applyOrientationPreference(_playbackSettings.orientation));
    notifyListeners();
  }

  Future<void> updatePlaybackSetting(String key, Object value) async {
    final ok = await nativeBridge.setPlaybackSetting(key, value);
    if (!ok) return;
    _playbackSettings = switch (key) {
      'background_audio' => _playbackSettings.copyWith(backgroundAudio: value == true),
      'pip_button' => _playbackSettings.copyWith(pipButton: value == true),
      'live_wait' => _playbackSettings.copyWith(liveWait: value == true),
      'live_interval' => _playbackSettings.copyWith(
          liveIntervalSec: int.tryParse(value.toString()) ?? _playbackSettings.liveIntervalSec),
      'live_auto_record' => _playbackSettings.copyWith(liveAutoRecord: value.toString()),
      'orientation' => _playbackSettings.copyWith(orientation: value.toString()),
      'pip_home' => _playbackSettings.copyWith(pipHome: value == true),
      'wifi_only' => _playbackSettings.copyWith(wifiOnly: value == true),
      'download_wifi_only' => _playbackSettings.copyWith(downloadWifiOnly: value == true),
      'video_record' => _playbackSettings.copyWith(videoRecord: value == true),
      'audio_record' => _playbackSettings.copyWith(audioRecord: value == true),
      'schedule_enabled' => _playbackSettings.copyWith(scheduleEnabled: value == true),
      'notification_detail' => _playbackSettings.copyWith(notificationDetail: value == true),
      'usage_stats_send' => _playbackSettings.copyWith(usageStatsSend: value == true),
      'show_controls' => _playbackSettings.copyWith(showControls: value == true),
      'video_format' => _playbackSettings.copyWith(videoFormat: value.toString()),
      'background_record' => _playbackSettings.copyWith(backgroundRecord: value == true),
      _ => _playbackSettings,
    };
    if (key == 'orientation') {
      unawaited(applyOrientationPreference(_playbackSettings.orientation));
    }
    playback.setBackgroundAudioEnabled(_playbackSettings.backgroundAudio);
    notifyListeners();
  }

  ThemeMode get materialThemeMode {
    switch (_themeMode) {
      case AppThemePreference.system:
        return ThemeMode.system;
      case AppThemePreference.light:
        return ThemeMode.light;
      case AppThemePreference.dark:
        return ThemeMode.dark;
    }
  }

  List<ResumeRecord> get sortedResumeList {
    final list = _resumeRecords.values.toList(growable: false);
    list.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return list;
  }

  static const _pip = MethodChannel('logoson/pip');
  bool _inPip = false;
  bool? _reportedVideo;
  bool get inPip => _inPip;

  // 5.26.203: PiP RemoteAction targets registered by players that are not the
  // church PlaybackController (저장 영상 · 성경대학). The latest one wins.
  final List<Future<void> Function(String action)> _pipActionTargets = [];
  bool? _reportedPipPlaying;

  void registerPipActionTarget(Future<void> Function(String action) target) {
    _pipActionTargets.remove(target);
    _pipActionTargets.add(target);
    _reportedPipPlaying = null;
  }

  void unregisterPipActionTarget(Future<void> Function(String action) target) {
    _pipActionTargets.remove(target);
    _reportedPipPlaying = null;
    _syncPipPlaybackState();
  }

  /// Reports the play/pause state shown on the PiP `재생` / `일시정지` action.
  void reportPipPlaybackState(bool playing) {
    if (!_capabilities.supportsPip) return;
    if (_reportedPipPlaying == playing) return;
    _reportedPipPlaying = playing;
    unawaited(_pip.invokeMethod<void>('setPipPlaybackState', playing).catchError((Object _) {
      _reportedPipPlaying = null;
    }));
  }

  void _syncPipPlaybackState() {
    if (_pipActionTargets.isNotEmpty) return; // the owning screen reports its own state
    reportPipPlaybackState(playback.isPlaying);
  }

  /// 5.26.203: PiP action button pressed (`toggle` · `listen` · `stop`).
  Future<void> handlePipAction(String action) async {
    if (_pipActionTargets.isNotEmpty) {
      await _pipActionTargets.last(action);
      return;
    }
    switch (action) {
      case 'toggle':
        await playback.togglePlayPause();
      case 'listen':
        // Same as Java listenFromPip: close the small window, keep audio in 듣기 모드.
        if (playback.hasSession && !playback.audioOnly) playback.toggleAudioOnly();
        _inPip = false;
        notifyListeners();
      case 'stop':
        await playback.stop();
        _inPip = false;
        notifyListeners();
        _popPlayerAfterPipStop();
    }
  }

  /// Set by the app shell: close PlayerScreen after PiP `재생 종료`.
  void Function()? onPipStopClosePlayer;

  void _popPlayerAfterPipStop() => onPipStopClosePlayer?.call();

  /// 5.26.193: set by the app shell to bring PlayerScreen to the top.
  void Function()? onPipReturnedToApp;

  Future<void> handlePipDismissed() async {
    _inPip = false;
    InlineVideoPreviewManager.instance.stop();
    final ctrl = playback.controller;
    if (ctrl != null && ctrl.value.isPlaying) await ctrl.pause();
    await playback.persistCurrentProgress();
    notifyListeners();
  }

  static bool shouldAutoPip({
    required bool session, required bool audioOnly, required bool playing,
    required bool ready, required bool failed, required bool completed,
  }) => session && !audioOnly && playing && ready && !failed && !completed;

  // 5.26.202: a 성경대학 lecture screen is open -> allow PiP auto-enter for it.
  int _bibleCollegePipOwners = 0;
  bool _disposedState = false;
  bool get bibleCollegePipActive => _bibleCollegePipOwners > 0;

  void setBibleCollegePip(bool active) {
    final before = bibleCollegePipActive;
    _bibleCollegePipOwners = active
        ? _bibleCollegePipOwners + 1
        : (_bibleCollegePipOwners > 0 ? _bibleCollegePipOwners - 1 : 0);
    if (before == bibleCollegePipActive) return;
    _reportedVideo = null;
    _syncPip();
    // Called from didChangeDependencies / dispose, which can run mid-build.
    scheduleMicrotask(() {
      if (!_disposedState) notifyListeners();
    });
  }

  void _syncPip() {
    _syncPipPlaybackState();
    if (!_capabilities.supportsPip) return;
    final value = playback.controller?.value;
    final active = bibleCollegePipActive || shouldAutoPip(
      session: playback.hasSession, audioOnly: playback.audioOnly,
      playing: playback.isPlaying, ready: value?.isInitialized ?? false,
      failed: playback.errorMessage != null || (value?.hasError ?? false), completed: value?.isCompleted ?? false,
    );
    if (_reportedVideo == active) return;
    _reportedVideo = active;
    unawaited(_reportVideo(active));
  }

  Future<void> _reportVideo(bool active) async {
    try {
      await _pip.invokeMethod<bool>('videoPlaying', active);
    } on PlatformException {
      _reportedVideo = null;
    } on MissingPluginException {
      _reportedVideo = null;
    }
  }

  static const _watch = MethodChannel('logoson/watch');

  Future<void> initCapabilities() async {
    _capabilities = await nativeBridge.getCapabilities();
    _playbackSettings = await nativeBridge.getPlaybackSettings();
    _appVersion = await nativeBridge.getAppVersion();
    playback.setBackgroundAudioEnabled(_playbackSettings.backgroundAudio);
    if (_capabilities.sdkInt >= 24 && _playbackSettings.usageStatsSend) {
      unawaited(_maybeSendHeartbeat());
    }
    // 5.26.214: anonymous app-open counter to the optional Worker (no-op unless WORKER_BASE_URL is set).
    if (_playbackSettings.usageStatsSend) {
      unawaited(AnonymousStats214().send(event: 'app_open'));
    }
    if (_capabilities.supportsPip) {
      _pip.setMethodCallHandler((call) async {
        if (call.method == 'visible') {
          _inPip = call.arguments == true;
          notifyListeners();
        } else if (call.method == 'stopped' && _inPip && !playback.audioOnly) {
          final ctrl = playback.controller;
          if (ctrl != null && ctrl.value.isPlaying) await ctrl.pause();
          await playback.persistCurrentProgress();
        } else if (call.method == 'dismissed') {
          // 5.26.193: PiP closed with X -> pause, never open the player.
          await handlePipDismissed();
        } else if (call.method == 'action') {
          // 5.26.203: PiP RemoteAction (toggle / listen / stop).
          final action = call.arguments;
          if (action is String) await handlePipAction(action);
        } else if (call.method == 'returned') {
          // 5.26.193: PiP expanded back into the app -> player on top.
          _inPip = false;
          notifyListeners();
          onPipReturnedToApp?.call();
        }
        return null;
      });
      _syncPip();
    }
    if (_capabilities.supportsWearSync) {
      _watch.setMethodCallHandler((call) async {
        if (call.method != 'watchPlayer') return null;
        final cmd = call.arguments;
        // 5.26.209: watch playlist browsing (bezel selection on the watch).
        if (cmd is String && (cmd == 'playlists' || cmd.startsWith('plist:') || cmd.startsWith('pplay:'))) {
          final lists = userPlaylists;
          if (cmd == 'playlists') {
            return {
              'playlists': [
                for (final pl in lists) {'name': pl.name, 'count': pl.videos.length},
              ],
            };
          }
          final parts = cmd.split(':');
          final listIndex = parts.length > 1 ? int.tryParse(parts[1]) ?? -1 : -1;
          if (listIndex < 0 || listIndex >= lists.length) return {'songs': <String>[]};
          final target = lists[listIndex];
          if (cmd.startsWith('plist:')) {
            return {'songs': [for (final v in target.videos) v.title]};
          }
          final songIndex = parts.length > 2 ? int.tryParse(parts[2]) ?? -1 : -1;
          if (songIndex >= 0 && songIndex < target.videos.length) {
            unawaited(playback.open(
              target.videos[songIndex],
              playlist: target.videos,
              audioOnly: true,
            ));
          }
          return {'songs': [for (final v in target.videos) v.title]};
        }
        final ready = playback.controller?.value.isInitialized == true;
        final seekable = ready && !playback.isLive && playback.duration > Duration.zero;
        if (ready && ((cmd == 'pause' && playback.isPlaying) ||
            (cmd == 'resume' && !playback.isPlaying))) {
          await playback.togglePlayPause();
        }
        if (seekable && (cmd == 'back' || cmd == 'forward')) {
          await playback.skipBy(Duration(seconds: cmd == 'back' ? -15 : 15));
        }
        if (ready && !playback.isLive && cmd == 'speed') {
          const speeds = [1.0, 1.25, 1.5, 2.0];
          final idx = speeds.indexWhere((s) => (s - playback.speed).abs() < 0.05);
          final next = speeds[idx < 0 ? 0 : (idx + 1) % speeds.length];
          await playback.setSpeed(next);
        }
        return {
          'player': !playback.hasSession ? 'idle' : !ready ? 'loading' :
              playback.isPlaying ? 'playing' : 'paused',
          'title': playback.currentVideo?.title ?? '',
          'seekable': seekable,
          'speed': playback.speed,
        };
      });
    }
    notifyListeners();
  }

  Future<void> _maybeSendHeartbeat() async {
    final kst = DateTime.now().toUtc().add(const Duration(hours: 9));
    final day =
        '${kst.year.toString().padLeft(4, '0')}-${kst.month.toString().padLeft(2, '0')}-${kst.day.toString().padLeft(2, '0')}';
    if (store.loadLastHeartbeatDay() == day) return;
    if (_appVersion.isEmpty) return;
    final clientId = await store.trendClientId();
    final sent = await api.sendUsageHeartbeat(clientId, _appVersion, day);
    if (sent) await store.saveLastHeartbeatDay(day);
  }

  Future<void> setThemeMode(AppThemePreference mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _themeModeNotifier.value = materialThemeMode;
    await store.saveThemeMode(mode);
    notifyListeners();
  }

  Future<void> cycleThemeMode() async {
    final next = switch (_themeMode) {
      AppThemePreference.system => AppThemePreference.light,
      AppThemePreference.light => AppThemePreference.dark,
      AppThemePreference.dark => AppThemePreference.system,
    };
    await setThemeMode(next);
  }

  Future<void> setGuideFontSize(double value) async {
    _guideFontSize = value.clamp(13.0, 24.0);
    await store.saveGuideFontSize(_guideFontSize);
    notifyListeners();
  }

  Future<void> updateHomeLayout(List<HomeCardSetting> next) async {
    _homeLayout = List<HomeCardSetting>.from(next);
    await store.saveHomeLayout(_homeLayout);
    notifyListeners();
  }

  Future<void> resetHomeLayout() async {
    final defaults = HomeCardId.values
        .map((id) => HomeCardSetting(id: id, visible: true))
        .toList(growable: false);
    await updateHomeLayout(defaults);
  }

  bool isCardVisible(HomeCardId id) {
    for (final item in _homeLayout) {
      if (item.id == id) return item.visible;
    }
    return true;
  }

  Future<void> rememberSearch(String query) async {
    _recentSearches = await store.addSearchQuery(query);
    notifyListeners();
  }

  Future<void> removeSearch(String query) async {
    _recentSearches = await store.removeSearchQuery(query);
    notifyListeners();
  }

  Future<void> clearSearches() async {
    await store.clearRecentSearches();
    _recentSearches = const [];
    notifyListeners();
  }

  ResumeRecord? resumeFor(VideoItem video) => _resumeRecords[video.resumeKey];

  Future<void> removeResume(String key) async {
    await store.removeResumeRecord(key);
    _resumeRecords = store.loadResumeMap();
    notifyListeners();
  }

  Future<void> clearResumeHistory() async {
    await store.clearResumeRecords();
    _resumeRecords = {};
    notifyListeners();
  }

  Future<UserPlaylist?> createPlaylist(
    String name, {
    VideoItem? initialVideo,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    final playlist = UserPlaylist(
      id: 'pl_${now}_${_userPlaylists.length}',
      name: trimmed,
      videos: initialVideo == null
          ? const []
          : List<VideoItem>.unmodifiable([initialVideo]),
      createdAtMs: now,
    );
    _userPlaylists = [playlist, ..._userPlaylists];
    await store.saveUserPlaylists(_userPlaylists);
    notifyListeners();
    return playlist;
  }

  Future<void> renamePlaylist(String playlistId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final idx = _userPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final updated = List<UserPlaylist>.from(_userPlaylists);
    updated[idx] = updated[idx].copyWith(name: trimmed);
    _userPlaylists = updated;
    await store.saveUserPlaylists(_userPlaylists);
    notifyListeners();
  }

  Future<void> deletePlaylist(String playlistId) async {
    final before = _userPlaylists.length;
    _userPlaylists = _userPlaylists.where((p) => p.id != playlistId).toList();
    if (_userPlaylists.length == before) return;
    await store.saveUserPlaylists(_userPlaylists);
    notifyListeners();
  }

  Future<void> addVideoToPlaylist(String playlistId, VideoItem video) async {
    final idx = _userPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final target = _userPlaylists[idx];
    if (target.containsVideo(video)) return;
    final updated = List<UserPlaylist>.from(_userPlaylists);
    updated[idx] = target.copyWith(
      videos: List<VideoItem>.unmodifiable([...target.videos, video]),
    );
    _userPlaylists = updated;
    await store.saveUserPlaylists(_userPlaylists);
    notifyListeners();
  }

  /// 5.26.184 (L6): put a removed video back at its original position (undo).
  /// 5.26.199: appends every video not already in the playlist. Returns the
  /// number of newly added videos.
  Future<int> addVideosToPlaylist(String playlistId, List<VideoItem> videos) async {
    final idx = _userPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return 0;
    final target = _userPlaylists[idx];
    final merged = List<VideoItem>.from(target.videos);
    var added = 0;
    for (final v in videos) {
      final exists = merged.any((e) =>
          e.resumeKey == v.resumeKey || (e.url.isNotEmpty && e.url == v.url));
      if (exists) continue;
      merged.add(v);
      added++;
    }
    if (added == 0) return 0;
    final updated = List<UserPlaylist>.from(_userPlaylists);
    updated[idx] = target.copyWith(videos: List<VideoItem>.unmodifiable(merged));
    _userPlaylists = updated;
    await store.saveUserPlaylists(_userPlaylists);
    notifyListeners();
    return added;
  }

  Future<void> restoreVideoToPlaylist(String playlistId, VideoItem video, int index) async {
    final idx = _userPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final target = _userPlaylists[idx];
    if (target.containsVideo(video)) return;
    final videos = List<VideoItem>.from(target.videos)
      ..insert(index.clamp(0, target.videos.length), video);
    final updated = List<UserPlaylist>.from(_userPlaylists);
    updated[idx] = target.copyWith(videos: List<VideoItem>.unmodifiable(videos));
    _userPlaylists = updated;
    await store.saveUserPlaylists(_userPlaylists);
    notifyListeners();
  }

  Future<void> reorderPlaylistVideos(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    final idx = _userPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final target = _userPlaylists[idx];
    if (oldIndex < 0 ||
        oldIndex >= target.videos.length ||
        newIndex < 0 ||
        newIndex >= target.videos.length ||
        newIndex == oldIndex) {
      return;
    }
    final videos = List<VideoItem>.from(target.videos);
    final moved = videos.removeAt(oldIndex);
    videos.insert(newIndex, moved);
    final updated = List<UserPlaylist>.from(_userPlaylists);
    updated[idx] = target.copyWith(videos: List<VideoItem>.unmodifiable(videos));
    _userPlaylists = updated;
    await store.saveUserPlaylists(_userPlaylists);
    notifyListeners();
  }

  Future<void> removeVideoFromPlaylist(String playlistId, VideoItem video) async {
    final idx = _userPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return;
    final target = _userPlaylists[idx];
    final nextVideos = target.videos
        .where(
          (v) =>
              v.resumeKey != video.resumeKey &&
              !(v.url.isNotEmpty && v.url == video.url),
        )
        .toList(growable: false);
    if (nextVideos.length == target.videos.length) return;
    final updated = List<UserPlaylist>.from(_userPlaylists);
    updated[idx] = target.copyWith(
      videos: List<VideoItem>.unmodifiable(nextVideos),
    );
    _userPlaylists = updated;
    await store.saveUserPlaylists(_userPlaylists);
    notifyListeners();
  }

  Future<bool> toggleVideoInPlaylist(String playlistId, VideoItem video) async {
    final idx = _userPlaylists.indexWhere((p) => p.id == playlistId);
    if (idx < 0) return false;
    if (_userPlaylists[idx].containsVideo(video)) {
      await removeVideoFromPlaylist(playlistId, video);
      return false;
    }
    await addVideoToPlaylist(playlistId, video);
    return true;
  }

  List<UserPlaylist> playlistsContaining(VideoItem video) {
    return _userPlaylists
        .where((p) => p.containsVideo(video))
        .toList(growable: false);
  }

  Future<void> refreshResumeMap() async {
    await playback.persistCurrentProgress();
    _resumeRecords = store.loadResumeMap();
    notifyListeners();
  }

  Object _computePlaybackSignature() {
    final ctrl = playback.controller;
    final val = ctrl?.value;
    return (
      playback.currentVideo?.url,
      playback.currentVideo?.title,
      playback.isLive,
      playback.isPlaying,
      playback.loading,
      playback.audioOnly,
      playback.isMuted,
      playback.errorMessage,
      playback.hasSession,
      playback.playbackGeneration,
      playback.autoPlayNext,
      playback.speed,
      playback.qualityHeight,
      playback.receivingAudioOnly,
      playback.videoSwitchFailed,
      ctrl,
      val?.isInitialized ?? false,
      val?.isCompleted ?? false,
      val?.hasError ?? false,
    );
  }

  void _onPlaybackChanged() {
    _syncPip();
    var changed = false;
    final rev = playback.resumeRevision;
    if (rev != _lastResumeRevision) {
      _lastResumeRevision = rev;
      _resumeRecords = store.loadResumeMap();
      changed = true;
    }
    final sig = _computePlaybackSignature();
    if (sig != _playbackStructureSignature) {
      _playbackStructureSignature = sig;
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposedState = true;
    if (_capabilities.supportsPip) {
      _pip.setMethodCallHandler(null);
      unawaited(_reportVideo(false));
    }
    if (_capabilities.supportsWearSync) _watch.setMethodCallHandler(null);
    playback.removeListener(_onPlaybackChanged);
    playback.dispose();
    updates.removeListener(notifyListeners);
    updates.dispose();
    _themeModeNotifier.dispose();
    super.dispose();
  }
}

class AppStateScope extends InheritedNotifier<AppState> {
  const AppStateScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  static AppState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppStateScope>()?.notifier;

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'AppStateScope not found in widget tree');
    return scope!.notifier!;
  }
}


/// 5.26.202: `설정 → 화면 방향` applied app-wide.
/// `auto` follows the device rotation setting, `portrait` locks portrait,
/// `landscape` locks landscape. Player fullscreen still switches orientation
/// natively and restores this preference when it leaves.
Future<void> applyOrientationPreference(String mode) async {
  final List<DeviceOrientation> orientations = switch (mode) {
    'portrait' => const [DeviceOrientation.portraitUp],
    'landscape' => const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ],
    _ => const <DeviceOrientation>[],
  };
  try {
    await SystemChrome.setPreferredOrientations(orientations);
  } catch (_) {
    // Orientation locks can be refused by the host.
  }
}
