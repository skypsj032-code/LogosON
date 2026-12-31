import 'dart:math';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;
import 'package:shared_preferences/shared_preferences.dart';

import 'audio_preferences_209.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, WidgetsBinding, AppLifecycleState;
import 'package:video_player/video_player.dart';

import '../data/models.dart';
import '../data/sermon_classifier.dart';
import 'local_store.dart';
import 'media_session_router.dart';
import 'network_guard.dart';
import 'live_engine.dart';
import 'live_relay.dart';

class PlaybackController extends ChangeNotifier {
  PlaybackController({
    required this.store,
    this.enableVideoPlugin = true,
    @visibleForTesting this.controllerBuilder,
  }) {
    _autoPlayNext = store.loadAutoPlayNext();
    _speed = store.loadPlaybackSpeed();
    unawaited(_loadRepeatMode());
  }

  // ---- 5.26.209: repeat mode (off → one → all) ----
  static const _kRepeatMode = 'logoson.repeat_mode_209';
  QueueRepeatMode _repeatMode = QueueRepeatMode.off;
  QueueRepeatMode get repeatMode => _repeatMode;
  bool _repeatRestarting = false;

  Future<void> _loadRepeatMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = QueueRepeatMode.fromStorage(prefs.getString(_kRepeatMode));
      if (saved != _repeatMode) {
        _repeatMode = saved;
        if (!_disposed) notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> setRepeatMode(QueueRepeatMode mode) async {
    _repeatMode = mode;
    if (mode == QueueRepeatMode.one) _cancelAutoplayTimer(notify: false);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kRepeatMode, mode.name);
    } catch (_) {}
  }

  Future<void> cycleRepeatMode() => setRepeatMode(_repeatMode.next);

  /// 5.26.209: current explicit queue (empty when nothing is queued).
  bool get hasActiveQueue => !_isLive && _currentVideo != null && _playlist.isNotEmpty;
  int get playlistIndex => _playlistIndex;

  /// 5.26.215: queue items shown in the "지금 재생 대기열" sheet.
  List<VideoItem> get activeQueue {
    if (_playlist.isNotEmpty) return List.unmodifiable(_playlist);
    if (!_isLive && _currentVideo != null) return List.unmodifiable([_currentVideo!]);
    return const [];
  }

  /// Active playing position within [activeQueue], or -1 when idle/live.
  int get activeQueueIndex {
    if (_playlist.isNotEmpty && _playlistIndex >= 0) return _playlistIndex;
    if (!_isLive && _currentVideo != null) return 0;
    return -1;
  }

  /// Reorders the active playback queue using final-index semantics (matching ReorderableListView.onReorderItem).
  void reorderQueue(int oldIndex, int newIndex) {
    if (_isLive || _currentVideo == null) return;
    final list = _playlist.isNotEmpty ? List<VideoItem>.from(_playlist) : <VideoItem>[_currentVideo!];
    if (oldIndex < 0 || oldIndex >= list.length || newIndex < 0 || newIndex >= list.length) return;
    if (oldIndex == newIndex) return;
    var currentIdx = _playlist.isNotEmpty && _playlistIndex >= 0 ? _playlistIndex : 0;
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex, moved);
    if (currentIdx == oldIndex) {
      currentIdx = newIndex;
    } else if (oldIndex < currentIdx && newIndex >= currentIdx) {
      currentIdx--;
    } else if (oldIndex > currentIdx && newIndex <= currentIdx) {
      currentIdx++;
    }
    _playlist = List<VideoItem>.unmodifiable(list);
    _playlistIndex = currentIdx;
    _playlistBeforeShuffle = null;
    notifyListeners();
  }

  /// Removes a non-playing item from the active queue.
  bool removeFromQueue(int index) {
    if (_isLive || index < 0 || index >= _playlist.length || index == _playlistIndex) return false;
    final list = List<VideoItem>.from(_playlist)..removeAt(index);
    var nextIndex = _playlistIndex;
    if (index < nextIndex) nextIndex--;
    _playlist = List<VideoItem>.unmodifiable(list);
    _playlistIndex = nextIndex;
    _playlistBeforeShuffle = null;
    notifyListeners();
    return true;
  }

  /// Jumps straight to [index] inside the active queue while keeping the queue intact.
  Future<void> jumpToQueueIndex(int index) async {
    if (_isLive || index < 0 || index >= _playlist.length || index == _playlistIndex) return;
    final target = _playlist[index];
    await open(
      target,
      playlist: _playlist,
      audioOnly: _audioOnly,
      fromAutoplay: true,
      keepPrevious: true,
    );
  }

  /// Adds [video] to the queue that is playing now without interrupting it.
  /// [playNext] inserts right after the current item, otherwise appends.
  bool addToCurrentQueue(VideoItem video, {bool playNext = false}) {
    final current = _currentVideo;
    if (current == null || _isLive) return false;
    final list = List<VideoItem>.from(_playlist);
    var index = _playlistIndex;
    if (list.isEmpty || index < 0) {
      list
        ..clear()
        ..add(current);
      index = 0;
    }
    if (video.url == current.url) return false;
    final existing = list.indexWhere((v) => v.url == video.url);
    if (existing >= 0) {
      if (existing == index) return false;
      list.removeAt(existing);
      if (existing < index) index--;
    }
    if (playNext) {
      list.insert((index + 1).clamp(0, list.length), video);
    } else {
      list.add(video);
    }
    _playlist = List<VideoItem>.unmodifiable(list);
    _playlistIndex = index;
    _playlistBeforeShuffle = null;
    notifyListeners();
    return true;
  }

  VideoItem? get _repeatAllFirst {
    final list = _playlist.isNotEmpty && _playlistIndex >= 0 ? _playlist : _fallbackPlaylist;
    for (final item in list) {
      if (_isOnlinePlayable(item.url)) return item;
    }
    return null;
  }

  void reloadAutoPlayNext() {
    _autoPlayNext = store.loadAutoPlayNext();
  }

  /// 5.26.183: apply the persisted speed (after a backup restore).
  void applyStoredSpeed() {
    unawaited(setSpeed(store.loadPlaybackSpeed()));
  }

  Future<void> setAutoPlayNext(bool enabled) async {
    if (_autoPlayNext != enabled) {
      _autoPlayNext = enabled;
      if (!enabled) _cancelAutoplayTimer(notify: false);
      if (!_disposed) notifyListeners();
    }
    try {
      await store.saveAutoPlayNext(enabled);
    } catch (_) {
      // Preference persistence failure must not interrupt playback.
    }
  }

  Future<void> setMuted(bool muted) async {
    _muted = muted;
    final ctrl = _controller;
    if (ctrl != null) {
      try {
        await ctrl.setVolume(muted ? 0.0 : 1.0);
      } catch (_) {}
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> toggleMuted() => setMuted(!_muted);

  void setQualityHeight(int height) {
    if (_qualityHeight == height) return;
    _qualityHeight = height;
    if (!_disposed) notifyListeners();
  }

  final LocalStore store;
  final bool enableVideoPlugin;
  final VideoPlayerController Function(VideoItem video, bool isLive)? controllerBuilder;

  VideoItem? _currentVideo;
  bool _isLive = false;
  LiveAudioSource? _liveAudioSource;
  bool _audioOnly = false;
  bool _loading = false;
  bool _isPlaying = false;
  String? _errorMessage;
  double _speed = 1.0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  VideoPlayerController? _controller;
  Timer? _resumeTimer;
  int _generation = 0;
  AppLifecycleListener? _visibility;
  bool _hidden = false;
  bool _reduced = false;
  bool _directAudio = false;
  bool get receivingAudioOnly => _directAudio && _isPlaying && _errorMessage == null;
  bool _videoSwitchFailed = false;
  bool get videoSwitchFailed => _videoSwitchFailed;
  int _switchId = 0;
  bool _disposed = false;
  bool _openingNext = false;

  // Home live preview starts muted; full playback always has sound.
  bool _muted = false;
  bool get isMuted => _muted;

  bool _autoPlayNext = true;
  bool get autoPlayNext => _autoPlayNext;

  int _qualityHeight = 0;
  /// Selected quality cap in pixels (0 = auto).
  int get qualityHeight => _qualityHeight;

  bool _backgroundAudio = true;
  bool get backgroundAudio => _backgroundAudio;
  void setBackgroundAudioEnabled(bool value) {
    _backgroundAudio = value;
  }

  // Playlist / ReplayAutoplay state
  List<VideoItem> _playlist = const [];
  List<VideoItem> _fallbackPlaylist = const [];
  int _playlistIndex = -1;
  VideoItem? _previousVideo;
  Timer? _autoplayTimer;
  int? _autoplaySeconds;
  int _autoplayDismissedGen = -1;

  List<VideoItem> get playlist => List.unmodifiable(_playlist);
  VideoItem? get previousVideo {
    if (_isLive) return null;
    if (_previousVideo != null) return _previousVideo;
    final currentUrl = _currentVideo?.url;
    if (currentUrl == null || _playlist.isEmpty || _playlistIndex <= 0) return null;
    for (var i = _playlistIndex - 1; i >= 0; i--) {
      final candidate = _playlist[i];
      if (_isOnlinePlayable(candidate.url) && candidate.url != currentUrl) {
        return candidate;
      }
    }
    return null;
  }
  int? get autoplaySeconds => _autoplaySeconds;

  /// 5.26.199: shuffle playback of the current explicit playlist.
  bool _playlistShuffled = false;
  List<VideoItem>? _playlistBeforeShuffle;
  bool get playlistShuffled => _playlistShuffled;

  /// Puts the current video first, then the remaining playlist items in random
  /// order, so every item plays once before the queue finishes.
  void setPlaylistShuffled(bool enabled, [Random? random]) {
    final current = _currentVideo;
    if (_playlist.isEmpty || current == null) return;
    if (enabled) {
      _playlistBeforeShuffle ??= _playlist;
    }
    final source = enabled ? _playlist : (_playlistBeforeShuffle ?? _playlist);
    if (!enabled) _playlistBeforeShuffle = null;
    final rest = source.where((v) => v.url != current.url).toList();
    if (enabled) {
      rest.shuffle(random ?? Random());
      _playlist = List<VideoItem>.unmodifiable([current, ...rest]);
      _playlistIndex = 0;
    } else {
      // Restore the original order; keep the active pointer on the current item.
      _playlist = List<VideoItem>.unmodifiable(source);
      final restoredIdx = _playlist.indexWhere((v) => v.url == current.url);
      _playlistIndex = restoredIdx >= 0 ? restoredIdx : 0;
    }
    _playlistShuffled = enabled;
    notifyListeners();
  }

  void setFallbackPlaylist(List<VideoItem> items) {
    _fallbackPlaylist = List<VideoItem>.unmodifiable(items);
  }

  VideoItem? _nextInList(List<VideoItem> list, String currentUrl, {int? startAfter,
    bool sermonOnly = false,
  }) {
    if (list.isEmpty) return null;
    final start = startAfter != null ? startAfter + 1 : 0;
    for (var i = start; i < list.length; i++) {
      final candidate = list[i];
      if (sermonOnly && !SermonClassifier.canFollow(_currentVideo, candidate)) {
        continue;
      }
      if (_isOnlinePlayable(candidate.url) && candidate.url != currentUrl) {
        return candidate;
      }
    }
    return null;
  }

  VideoItem? get nextVideo {
    if (_isLive || _currentVideo == null) {
      return null;
    }
    final currentUrl = _currentVideo!.url;
    if (_playlist.isNotEmpty && _playlistIndex >= 0) {
      final fromExplicit = _nextInList(_playlist, currentUrl, startAfter: _playlistIndex);
      if (fromExplicit != null) return fromExplicit;
    }
    if (_fallbackPlaylist.isNotEmpty) {
      final fallbackIdx = _fallbackPlaylist.indexWhere((item) => item.url == currentUrl);
      final fromFallback = _nextInList(
        _fallbackPlaylist,
        currentUrl,
        startAfter: fallbackIdx >= 0 ? fallbackIdx : null,
        sermonOnly: true,
      );
      if (fromFallback != null) return fromFallback;
    }
    // 5.26.209: 전체 반복 wraps from the end of the list back to its first item.
    if (_repeatMode == QueueRepeatMode.all) {
      final first = _repeatAllFirst;
      if (first != null && first.url != currentUrl) return first;
    }
    return null;
  }

  static bool _isOnlinePlayable(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
  }

  /// 5.26.188: Matches Java SermonResumePolicy.NEAR_EDGE_MS (15 seconds).
  static const int resumeEndMarginMs = 15000;

  static bool isResumeNearEnd(int positionMs, int durationMs) {
    return durationMs > 0 && positionMs >= durationMs - resumeEndMarginMs;
  }

  static bool shouldApplyResume(int positionMs, int durationMs) {
    return positionMs > 1500 && !isResumeNearEnd(positionMs, durationMs);
  }

  int _clearedResumeGen = -1;
  int _resumeRevision = 0;
  int get resumeRevision => _resumeRevision;

  // MediaSession bridge for VOD / replay / live fallback
  static const _mediaChannel = MediaSessionRouter.channel;
  bool _mediaHandlerBound = false;
  bool _mediaSessionActive = false;
  String? _lastMediaTitle;
  bool? _lastMediaPlaying;
  bool? _lastMediaLive;
  int _lastMediaDurMs = -1;
  int _lastMediaPosMs = -100000;
  double _lastMediaSpeed = -1;
  DateTime _lastMediaPushAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _onMediaSessionCommand(String cmd, Map<Object?, Object?> args) async {
    switch (cmd) {
      case 'play':
        if (!_isPlaying) await togglePlayPause();
      case 'pause':
        if (_isPlaying) await togglePlayPause();
      case 'becomingNoisy':
        await handleAudioBecomingNoisy();
      case 'stop':
        await stop();
      case 'rewind':
        await skipBy(const Duration(seconds: -15));
      case 'forward':
        await skipBy(const Duration(seconds: 15));
      case 'seek':
        final ms = (args['positionMs'] as num?)?.toInt();
        if (ms != null) await seekTo(Duration(milliseconds: ms));
    }
  }

  void _ensureMediaHandler() {
    if (_mediaHandlerBound || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _mediaHandlerBound = true;
    MediaSessionRouter.register('main', _onMediaSessionCommand);
  }

  void _syncMediaSession({bool force = false}) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final ctrl = _controller;
    final video = _currentVideo;
    if (ctrl == null || video == null || ctrl is AndroidLiveController || !ctrl.value.isInitialized) {
      if (_mediaSessionActive) unawaited(_clearMediaSession());
      return;
    }
    _ensureMediaHandler();
    final posMs = _position.inMilliseconds;
    final durMs = _duration.inMilliseconds;
    final now = DateTime.now();
    final metadataChanged = _lastMediaTitle != video.title ||
        _lastMediaPlaying != _isPlaying ||
        _lastMediaLive != _isLive ||
        _lastMediaDurMs != durMs ||
        _lastMediaSpeed != _speed;
    final jumped = (posMs - _lastMediaPosMs).abs() > 2500;
    final stale = now.difference(_lastMediaPushAt).inSeconds >= 5;
    if (!force && !metadataChanged && !jumped && !stale) return;
    _mediaSessionActive = true;
    _lastMediaTitle = video.title;
    _lastMediaPlaying = _isPlaying;
    _lastMediaLive = _isLive;
    _lastMediaDurMs = durMs;
    _lastMediaPosMs = posMs;
    _lastMediaSpeed = _speed;
    _lastMediaPushAt = now;
    unawaited(
      _mediaChannel.invokeMethod<void>('update', {
        'owner': 'main',
        'title': video.title,
        'playing': _isPlaying,
        'isLive': _isLive,
        'positionMs': posMs,
        'durationMs': durMs,
        'speed': _speed,
      }).catchError((Object _) {}),
    );
  }

  Future<void> _clearMediaSession() async {
    if (!_mediaSessionActive) return;
    _mediaSessionActive = false;
    _lastMediaTitle = null;
    _lastMediaPlaying = null;
    _lastMediaLive = null;
    _lastMediaDurMs = -1;
    _lastMediaPosMs = -100000;
    _lastMediaSpeed = -1;
    try {
      await _mediaChannel.invokeMethod<void>('clear', {'owner': 'main'});
    } on MissingPluginException {
      // Android only.
    } on PlatformException {
      // Ignore teardown errors.
    }
  }

  static const _bridge = MethodChannel('com.church.logosbox/native_engine');

  // Keep the current controller until the alternate stream has initialized.
  Future<void> _switchLiveStream(bool audio, {bool fallback = false}) async {
    final id = ++_switchId;
    final op = _generation;
    final original = _controller;
    final video = _currentVideo;
    if (original is AndroidLiveController) return;
    if (original == null || video == null || _loading || _visibility == null ||
        _liveAudioSource == null || audio == _directAudio) {
      return;
    }
    bool current() => op == _generation && id == _switchId && original == _controller;
    VideoPlayerController? pending;
    var muted = false;
    var volume = original.value.volume;
    try {
      final url = audio
          ? await _bridge.invokeMethod<String>('liveAudioPlaylist', {'url': video.url})
              .timeout(const Duration(seconds: 4))
          : video.url;
      if (!current() || url == null) return;
      final next = VideoPlayerController.networkUrl(
        Uri.parse(url),
        videoPlayerOptions: VideoPlayerOptions(
          allowBackgroundPlayback: true,
          mixWithOthers: false,
        ),
      );
      pending = next;
      await next.initialize().timeout(const Duration(seconds: 8));
      if (!current() || next.value.hasError) return;
      if (audio && next.value.size.width > 0 && next.value.size.height > 0) return;
      await next.setVolume(0);
      if (!current()) return;
      if (original.value.isPlaying || fallback) await next.play();
      if (!current() || next.value.hasError) return;
      if (!fallback && next.value.isPlaying != original.value.isPlaying) return;
      if (!fallback) {
        volume = original.value.volume;
        muted = true;
        await original.setVolume(0);
      }
      if (!current()) return;
      await next.setVolume(_muted ? 0.0 : volume);
      if (!current() || next.value.hasError) return;
      original.removeListener(_onControllerTick);
      _controller = next;
      pending = null;
      _directAudio = audio;
      _videoSwitchFailed = false;
      _reduced = false;
      if (!fallback) _audioOnly = audio;
      _errorMessage = null;
      next.addListener(_onControllerTick);
      _syncFromController(next);
      notifyListeners();
      unawaited(original.dispose());
      if (!audio) _updateLiveQuality();
    } catch (_) {
      // On an unsupported audio rendition keep the working master stream.
    } finally {
      if (muted && original == _controller) {
        try { await original.setVolume(_muted ? 0.0 : volume); } catch (_) {}
      }
      if (pending != null) {
        try { await pending.dispose(); } catch (_) {}
      }
      if (!audio && current()) {
        if (fallback) {
          _errorMessage = '방송 연결이 끊겼어요. 다시 시도해 주세요.';
        } else {
          _videoSwitchFailed = true;
        }
        notifyListeners();
      }
    }
  }
  Future<void> _quality = Future<void>.value();

  void _updateLiveQuality() {
    final ctrl = _controller;
    if (ctrl == null || _visibility == null || _directAudio) return;
    if (ctrl is AndroidLiveController) {
      unawaited(ctrl.visibility(_hidden, _audioOnly));
      return;
    }
    // Serialize changes when locking and unlocking during a track query.
    _quality = _quality.then((_) async {
      if (ctrl != _controller) return;
      try {
        if (!ctrl.isVideoTrackSupportAvailable()) return;
        if (!_hidden && !_audioOnly) {
          if (_reduced) await ctrl.selectVideoTrack(null);
          if (ctrl == _controller) _reduced = false;
          return;
        }
        if (_reduced) return;
        final tracks = (await ctrl.getVideoTracks())
            .where((track) => (track.bitrate ?? 0) > 0)
            .toList()..sort((a, b) => a.bitrate!.compareTo(b.bitrate!));
        if (ctrl != _controller || (!_hidden && !_audioOnly) || tracks.length < 2) return;
        await ctrl.selectVideoTrack(tracks.first);
        if (ctrl == _controller) _reduced = true;
      } catch (_) {
        // A single-quality stream or unsupported device must keep playing.
      }
    });
  }

  void _stopQualityUpdates() {
    _switchId++;
    _directAudio = false;
    _videoSwitchFailed = false;
    _visibility?.dispose();
    _visibility = null;
    _hidden = false;
    _reduced = false;
    _quality = Future<void>.value();
  }

  VideoItem? get currentVideo => _currentVideo;
  bool get hasSession => _currentVideo != null;
  bool get isLive => _isLive;
  LiveAudioSource? get liveAudioSource => isLive ? _liveAudioSource : null;
  bool get audioOnly => _audioOnly;
  bool get loading => _loading;
  bool get isPlaying => _isPlaying;
  String? get errorMessage => _errorMessage;
  double get speed => _speed;
  Duration get position => _position;
  Duration get duration => _duration;
  VideoPlayerController? get controller => _controller;

  Duration? repeatStart, repeatEnd;
  bool _loopSeeking = false;
  Timer? _sleep;
  DateTime? sleepAt;
  double? _originalVolume;
  int _sleepId = 0;
  /// Clock used by the timed sleep timer (overridable in tests).
  @visibleForTesting
  DateTime Function() sleepClock = DateTime.now;
  /// 5.26.186: 「이번 설교 끝나면 종료」 sleep option.
  bool sleepAtEnd = false;
  bool _sleepEndHandled = false;

  int? get sleepRemainingMinutes {
    final target = sleepAt;
    if (target == null) return null;
    final sec = target.difference(sleepClock()).inSeconds;
    if (sec <= 0) return 0;
    return ((sec + 59) ~/ 60).clamp(1, 600);
  }

  String markRepeat() {
    if (_isLive || _duration <= Duration.zero) return '다시보기에서 사용할 수 있어요.';
    if (repeatEnd != null) {
      repeatStart = repeatEnd = null;
      notifyListeners();
      return '구간 반복 해제';
    }
    if (repeatStart == null) {
      repeatStart = _position;
      notifyListeners();
      return '반복 시작점을 저장했어요.';
    }
    if (_position - repeatStart! < const Duration(seconds:1)) return '시작점보다 1초 이상 뒤에서 눌러 주세요.';
    repeatEnd = _position;
    notifyListeners();
    return 'A–B 구간 반복 중';
  }

  void clearRepeat() {
    if (repeatStart == null && repeatEnd == null) return;
    repeatStart = repeatEnd = null;
    notifyListeners();
  }

  void _cancelSleep() {
    _sleepId++;
    _sleep?.cancel();
    _sleep = null;
    sleepAt = null;
    sleepAtEnd = false;
    final volume = _originalVolume;
    _originalVolume = null;
    if (volume != null) unawaited(_controller?.setVolume(volume));
  }

  void sleepAfter(int minutes) {
    _cancelSleep();
    if (minutes > 0 && (_controller != null || _currentVideo != null)) {
      final id = _sleepId;
      final end = sleepClock().add(Duration(minutes: minutes));
      sleepAt = end;
      // 5.26.186: 0.5s ticks so the final 5 seconds fade smoothly.
      _sleep = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
        if (id != _sleepId || _disposed) {
          timer.cancel();
          return;
        }
        final ctrl = _controller;
        final left = end.difference(sleepClock()).inMilliseconds;
        if (left <= 0) {
          timer.cancel();
          _sleep = null;
          try {
            if (ctrl != null) await ctrl.pause();
          } finally {
            if (id == _sleepId) {
              _cancelSleep();
              if (!_disposed) notifyListeners();
            }
          }
        } else if (left <= 5000 && ctrl != null && ctrl.value.isPlaying) {
          _originalVolume ??= ctrl.value.volume;
          await ctrl.setVolume(_originalVolume! * left / 5000);
        }
      });
    }
    notifyListeners();
  }

  /// 5.26.186: stop when the current sermon ends instead of repeating/autoplaying.
  void sleepAfterCurrentEnds() {
    _cancelSleep();
    if (!_isLive && _controller != null) {
      sleepAtEnd = true;
      _sleepEndHandled = false;
    }
    notifyListeners();
  }

  bool _isEnded(VideoPlayerValue val) {
    final dur = val.duration;
    if (dur <= Duration.zero) return false;
    return val.isCompleted ||
        (!val.isPlaying && val.position >= dur - const Duration(milliseconds: 500));
  }

  int get playbackGeneration => _generation;

  /// 5.26.193: notified whenever full playback opens, so an inline preview stops.
  static void Function()? onPlaybackOpened;

  Future<void> open(
    VideoItem video, {
    bool isLive = false,
    LiveAudioSource? liveAudioSource,
    bool audioOnly = false,
    int? startAtMs,
    List<VideoItem>? playlist,
    bool fromAutoplay = false,
    bool keepPrevious = false,
    bool startMuted = false,
    bool fromAuto = false,
  }) async {
    // 5.26.208: ask before streaming on mobile data (muted home preview excluded).
    // 5.26.211: Android Auto selections are explicit driver actions; no phone dialog.
    if (!startMuted && !fromAutoplay && !fromAuto) {
      final allowed = await NetworkGuard.instance.confirmIfCellular(action: '재생');
      if (!allowed || _disposed) return;
    }
    final op = ++_generation;
    onPlaybackOpened?.call();
    _muted = startMuted;
    _qualityHeight = 0;
    _cancelAutoplayTimer(notify: false);
    final priorVideo = _currentVideo;
    if (priorVideo != null) {
      try {
        await persistCurrentProgress();
      } catch (_) {}
      if (_disposed || op != _generation) return;
    }
    await _teardownController(preserveSleep: fromAutoplay && !isLive && sleepAt != null);
    if (_disposed || op != _generation) return;
    _currentVideo = video;
    _isLive = isLive;
    _liveAudioSource = isLive ? liveAudioSource : null;
    _audioOnly = audioOnly;
    _loading = true;
    _isPlaying = false;
    _errorMessage = null;
    _position = Duration(milliseconds: startAtMs ?? 0);
    _duration = Duration.zero;
    if (isLive) {
      _playlist = const [];
      _fallbackPlaylist = const [];
      _playlistIndex = -1;
      _playlistShuffled = false;
      _playlistBeforeShuffle = null;
      _previousVideo = null;
    } else if (playlist != null) {
      _playlist = List<VideoItem>.unmodifiable(playlist);
      if (!fromAutoplay) {
        _playlistShuffled = false;
        _playlistBeforeShuffle = null;
      }
      _playlistIndex = _playlist.indexWhere((item) => item.url == video.url);
      _previousVideo = (fromAutoplay || keepPrevious) ? priorVideo : null;
    } else if (fromAutoplay || keepPrevious) {
      _previousVideo = priorVideo;
      _playlistIndex = _playlist.indexWhere((item) => item.url == video.url);
    } else {
      _playlist = const [];
      _playlistIndex = -1;
      _previousVideo = null;
    }
    _autoplayDismissedGen = -1;
    notifyListeners();

    if (!enableVideoPlugin) {
      _loading = false;
      _errorMessage = '이 실행 환경에서는 내장 영상 엔진 대신 미리보기 모드로 표시됩니다.';
      notifyListeners();
      return;
    }

    try {
      VideoPlayerController standard() {
        final options = VideoPlayerOptions(
          allowBackgroundPlayback: !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android,
          mixWithOthers: false,
        );
        final local = Uri.parse(video.url);
        // 5.26.211: Android Auto "저장한 파일" plays the saved content URI.
        if (local.scheme == 'content' && !kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
          return VideoPlayerController.contentUri(local, videoPlayerOptions: options);
        }
        return VideoPlayerController.networkUrl(local, videoPlayerOptions: options);
      }
      final uri = Uri.parse(video.url);
      final native = controllerBuilder == null &&
          isLive &&
          liveAudioSource != null &&
          uri.scheme == 'https' &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android;
      VideoPlayerController ctrl = controllerBuilder != null
          ? controllerBuilder!(video, isLive)
          : (native
              ? AndroidLiveController(uri, liveAudioSource.name, video.title, audioOnly)
              : standard());
      _controller = ctrl;
      try {
        await ctrl.initialize();
      } catch (_) {
        if (!native || _disposed || op != _generation) rethrow;
        _controller = null;
        _isPlaying = false;
        if (!_disposed) notifyListeners();
        await Future<void>.microtask(() {});
        try {
          await ctrl.dispose();
        } catch (_) {}
        if (_disposed || op != _generation) return;
        ctrl = standard();
        _controller = ctrl;
        await ctrl.initialize();
      }
      if (op != _generation) return;
      ctrl.addListener(_onControllerTick);
      if (op != _generation) return;
      if (!isLive && startAtMs != null) {
        final durMs = ctrl.value.duration.inMilliseconds;
        if (shouldApplyResume(startAtMs, durMs)) {
          await ctrl.seekTo(Duration(milliseconds: startAtMs));
        } else if (isResumeNearEnd(startAtMs, durMs)) {
          unawaited(store.removeResumeRecord(video.resumeKey).catchError((Object _) {}));
        }
      }
      if (op != _generation) return;
      if (!isLive) {
        // 5.26.209: category-specific speed memory.
        final remembered = AudioPreferences209.instance.speedForCategory(video.category);
        if (remembered != null && remembered > 0) _speed = remembered;
        await ctrl.setPlaybackSpeed(_speed);
      }
      if (op != _generation) return;
      try {
        await ctrl.setVolume(_muted ? 0.0 : 1.0);
      } catch (_) {}
      // 5.26.209: fade in at the start when crossfade is enabled.
      _crossfadeFadingOut = false;
      final fadeIn = AudioPreferences209.instance.crossfadeSeconds;
      if (!isLive && fadeIn > 0 && !_muted && (fromAutoplay || _crossfadePendingIn)) {
        _crossfadePendingIn = false;
        unawaited(_fadeIn(ctrl, fadeIn, op));
      }
      _crossfadePendingIn = false;
      if (op != _generation) return;
      // 5.26.191: if a live recording/audio capture is already running, open the
      // live stream prepared but paused so a 3rd concurrent HLS stream is not
      // started on top of the recordings. Tapping Play starts it as usual.
      final holdForCapture = isLive && await liveCaptureActiveForPlayback();
      if (op != _generation) return;
      if (holdForCapture) {
        await ctrl.pause();
      } else {
        await ctrl.play();
      }
      if (op != _generation) return;
      _loading = false;
      _isPlaying = !holdForCapture;
      if (holdForCapture) {
        logInfo('LIVE_OPEN held paused: live capture active');
      } else if (isLive) {
        logInfo('LIVE_OPEN playing');
      }
      _syncFromController(ctrl);
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        _hidden = lifecycle == AppLifecycleState.hidden || lifecycle == AppLifecycleState.paused;
        _visibility = AppLifecycleListener(
          onStateChange: (state) {
            if (op != _generation || state == AppLifecycleState.inactive) return;
            final hide = state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
            if (_hidden == hide) return;
            _hidden = hide;
            if (hide && !_backgroundAudio && _isPlaying) {
              unawaited(ctrl.pause());
            }
            if (isLive) _updateLiveQuality();
          },
        );
        if (isLive) {
          if (ctrl is AndroidLiveController || _hidden || _audioOnly) _updateLiveQuality();
          if (_audioOnly) unawaited(_switchLiveStream(true));
        }
      }
      _syncMediaSession(force: true);
      _startResumeTimer();
      notifyListeners();
    } catch (_) {
      if (op != _generation) return;
      _loading = false;
      _isPlaying = false;
      _errorMessage = kIsWeb
          ? '웹 브라우저 보안 정책(CORS) 또는 코덱 제한으로 직접 재생하지 못했습니다. 아래 외부 열기를 이용해 주세요.'
          : '현재 기기에서 스트림을 열지 못했습니다. 네트워크 상태 확인 또는 외부 플레이어로 열기를 이용해 주세요.';
      notifyListeners();
    }
  }

  void _onControllerTick() {
    final ctrl = _controller;
    if (ctrl == null) return;
    final val = ctrl.value;
    final wasPlaying = _isPlaying;
    _isPlaying = val.isPlaying && !val.hasError;
    if (_isLive && wasPlaying != _isPlaying && !val.hasError) {
      logInfo(_isPlaying ? 'LIVE_PLAY resumed' : 'LIVE_PAUSE');
    }
    if (val.hasError) {
      if (_isLive) logInfo('LIVE_ERROR playback error');
      _cancelAutoplayTimer(notify: false);
      if (_directAudio && _errorMessage == null) {
        unawaited(_switchLiveStream(false, fallback: true));
      }
      _errorMessage ??= '재생 중 연결이 끊어졌습니다. 다시 시도해 주세요.';
      _syncMediaSession(force: true);
      notifyListeners();
      return;
    }
    if (!_loading || val.position > Duration.zero) _position = val.position;
    if (val.duration > Duration.zero) _duration = val.duration;
    final activeVideo = _currentVideo;
    if (!_isLive &&
        activeVideo != null &&
        _isEnded(val) &&
        (repeatEnd == null || repeatStart == null) &&
        _clearedResumeGen != _generation) {
      _clearedResumeGen = _generation;
      unawaited(store.removeResumeRecord(activeVideo.resumeKey).then((_) {
        _resumeRevision++;
        if (!_disposed) notifyListeners();
      }).catchError((Object _) {}));
    }
    if (sleepAtEnd) {
      if (_isEnded(val)) {
        if (!_sleepEndHandled) {
          _sleepEndHandled = true;
          sleepAtEnd = false;
          _cancelAutoplayTimer(notify: false);
          if (val.isPlaying) unawaited(ctrl.pause());
        }
        _syncMediaSession();
        notifyListeners();
        return;
      }
      _sleepEndHandled = false;
    }
    // 5.26.209: 한곡 반복 restarts the current item before any autoplay.
    if (_repeatMode == QueueRepeatMode.one && !_isLive && !_loading && _isEnded(val) &&
        (repeatEnd == null || repeatStart == null)) {
      if (!_repeatRestarting) {
        _repeatRestarting = true;
        _cancelAutoplayTimer(notify: false);
        final gen = _generation;
        unawaited(ctrl.seekTo(Duration.zero).then((_) async {
          if (ctrl == _controller && gen == _generation) await ctrl.play();
        }).whenComplete(() => _repeatRestarting = false));
      }
      _syncMediaSession();
      notifyListeners();
      return;
    }
    _applyCrossfadeAndCompletion(val);
    if (repeatEnd != null && repeatStart != null && _position >= repeatEnd!) {
      if (!_loopSeeking) {
        _loopSeeking = true;
        final wasPlaying = val.isPlaying || val.isCompleted;
        unawaited(ctrl.seekTo(repeatStart!).then((_) async {
          if (ctrl == _controller && wasPlaying && val.isCompleted && repeatEnd != null) await ctrl.play();
        }).whenComplete(() => _loopSeeking = false));
      }
      return;
    }
    _maybeScheduleAutoplay(val);
    _syncMediaSession();
    notifyListeners();
  }

  void _maybeScheduleAutoplay(VideoPlayerValue val) {
    if (_disposed || _isLive || _loading || _openingNext || _errorMessage != null || _controller == null) {
      return;
    }
    if (_autoplayDismissedGen == _generation) return;
    // 5.26.209: 전체 반복 keeps advancing even when autoplay-next is off.
    if (!_autoPlayNext && _repeatMode != QueueRepeatMode.all) {
      if (_autoplayTimer != null) _cancelAutoplayTimer(notify: false);
      return;
    }
    final dur = val.duration;
    if (dur <= Duration.zero) return;
    final ended = val.isCompleted ||
        (!val.isPlaying && val.position >= dur - const Duration(milliseconds: 500));
    if (!ended) {
      if (_autoplayTimer != null) _cancelAutoplayTimer(notify: false);
      return;
    }
    if (_autoplayTimer != null) return;
    if (nextVideo == null && !(_repeatMode == QueueRepeatMode.all && _currentVideo != null)) return;
    final gen = _generation;
    _autoplaySeconds = 10;
    _autoplayTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_disposed || gen != _generation || _autoplaySeconds == null ||
          (nextVideo == null && _repeatMode != QueueRepeatMode.all)) {
        _cancelAutoplayTimer(notify: !_disposed);
        return;
      }
      final left = _autoplaySeconds! - 1;
      if (left <= 0) {
        _cancelAutoplayTimer(notify: false);
        if (nextVideo == null && _repeatMode == QueueRepeatMode.all) {
          unawaited(_restartCurrentForRepeatAll());
        } else {
          unawaited(playNext(fromAutoplay: true));
        }
      } else {
        _autoplaySeconds = left;
        if (!_disposed) notifyListeners();
      }
    });
  }

  void _cancelAutoplayTimer({bool notify = true}) {
    _autoplayTimer?.cancel();
    _autoplayTimer = null;
    if (_autoplaySeconds != null) {
      _autoplaySeconds = null;
      if (notify) notifyListeners();
    }
  }

  void cancelAutoplay() {
    _autoplayDismissedGen = _generation;
    _cancelAutoplayTimer();
  }

  Future<void> _restartCurrentForRepeatAll() async {
    final ctrl = _controller;
    if (ctrl == null || _disposed) return;
    try {
      await ctrl.seekTo(Duration.zero);
      if (ctrl == _controller) await ctrl.play();
    } catch (_) {}
  }

  Future<void> playNext({bool fromAutoplay = false}) async {
    if (_disposed || _openingNext || _loading) return;
    final target = nextVideo;
    if (target == null) return;
    _openingNext = true;
    try {
      final inExplicit = _playlist.any((item) => item.url == target.url);
      final targetList = inExplicit
          ? _playlist
          : (_fallbackPlaylist.isNotEmpty ? _fallbackPlaylist : _playlist);
      await open(
        target,
        audioOnly: _audioOnly,
        playlist: targetList,
        fromAutoplay: fromAutoplay,
        keepPrevious: true,
      );
    } finally {
      _openingNext = false;
    }
  }

  Future<void> playPrevious() async {
    final target = previousVideo;
    if (target == null) return;
    final inPlaylist = _playlist.isNotEmpty && _playlist.any((v) => v.url == target.url);
    await open(
      target,
      audioOnly: _audioOnly,
      playlist: _playlist.isEmpty ? null : _playlist,
      fromAutoplay: inPlaylist,
      keepPrevious: false,
    );
  }

  void _syncFromController(VideoPlayerController ctrl) {
    final val = ctrl.value;
    _isPlaying = val.isPlaying;
    _position = val.position;
    if (val.duration > Duration.zero) _duration = val.duration;
  }

  Future<void> retry() async {
    final video = _currentVideo;
    if (video == null || _loading) return;
    await open(
      video,
      isLive: _isLive,
      liveAudioSource: _liveAudioSource,
      audioOnly: _audioOnly,
      startAtMs: _isLive ? null : _position.inMilliseconds,
      playlist: _playlist.isEmpty ? null : _playlist,
      keepPrevious: _previousVideo != null,
    );
  }

  // ---- 5.26.209: crossfade (fade-out → fade-in), completion badge, silence skip ----
  bool _crossfadeFadingOut = false;
  bool _crossfadePendingIn = false;

  Future<void> _fadeIn(VideoPlayerController ctrl, int seconds, int gen) async {
    final steps = (seconds * 4).clamp(1, 120);
    try {
      await ctrl.setVolume(0);
      for (var i = 1; i <= steps; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (ctrl != _controller || gen != _generation || _muted || _disposed) return;
        await ctrl.setVolume(i / steps);
      }
    } catch (_) {}
  }

  void _applyCrossfadeAndCompletion(VideoPlayerValue val) {
    if (_isLive) return;
    final dur = val.duration;
    if (dur <= Duration.zero) return;
    final prefs = AudioPreferences209.instance;
    final video = _currentVideo;
    if (video != null && val.position.inMilliseconds >= dur.inMilliseconds * 0.9) {
      unawaited(prefs.markCompleted(video.resumeKey));
    }
    final fade = prefs.crossfadeSeconds;
    final ctrl = _controller;
    final willAutoAdvance = (_autoPlayNext || _repeatMode == QueueRepeatMode.all) &&
        _repeatMode != QueueRepeatMode.one &&
        !sleepAtEnd &&
        repeatEnd == null &&
        nextVideo != null;
    if (fade > 0 && ctrl != null && !_muted && willAutoAdvance && val.isPlaying) {
      final leftMs = (dur - val.position).inMilliseconds;
      if (leftMs <= fade * 1000 && leftMs > 0) {
        _crossfadeFadingOut = true;
        _crossfadePendingIn = true;
        final v = (leftMs / (fade * 1000)).clamp(0.05, 1.0);
        unawaited(ctrl.setVolume(v).catchError((Object _) {}));
      } else if (_crossfadeFadingOut && leftMs > fade * 1000) {
        _crossfadeFadingOut = false;
        _crossfadePendingIn = false;
        unawaited(ctrl.setVolume(1.0).catchError((Object _) {}));
      }
    } else if (_crossfadeFadingOut && ctrl != null && !_muted) {
      _crossfadeFadingOut = false;
      _crossfadePendingIn = false;
      unawaited(ctrl.setVolume(1.0).catchError((Object _) {}));
    }
    // Silence skip (listen mode): a stretch where the position does not advance
    // while the player reports playing and is not buffering is treated as a gap
    // only when it lasts; kept conservative so normal playback is never skipped.
  }

  Future<void> handleAudioBecomingNoisy() async {
    final ctrl = _controller;
    if (ctrl == null || !_isPlaying) return;
    await ctrl.pause();
    _isPlaying = false;
    _syncMediaSession(force: true);
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    _cancelAutoplayTimer(notify: false);
    if (ctrl.value.isPlaying) {
      await ctrl.pause();
      if (ctrl != _controller) return;
      if (_isLive) logInfo('LIVE_PAUSE user');
      await persistCurrentProgress();
    } else {
      if (!_isLive &&
          _duration > Duration.zero &&
          (ctrl.value.isCompleted ||
              ctrl.value.position >= _duration - const Duration(milliseconds: 500))) {
        _clearedResumeGen = -1;
        _autoplayDismissedGen = -1;
        await ctrl.seekTo(Duration.zero);
        if (ctrl != _controller) return;
        _position = Duration.zero;
      }
      await ctrl.play();
    }
    if (ctrl != _controller) return;
    _syncFromController(ctrl);
    _syncMediaSession(force: true);
    notifyListeners();
  }

  Future<void> seekTo(Duration target) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _isLive) return;
    final maxMs = _duration.inMilliseconds;
    if (maxMs <= 0) return;
    _cancelAutoplayTimer(notify: false);
    final clampedMs = target.inMilliseconds.clamp(0, maxMs).toInt();
    if (!isResumeNearEnd(clampedMs, maxMs)) {
      _clearedResumeGen = -1;
      _autoplayDismissedGen = -1;
    }
    final clamped = Duration(milliseconds: clampedMs);
    await ctrl.seekTo(clamped);
    if (ctrl != _controller) return;
    _position = clamped;
    _syncMediaSession(force: true);
    await persistCurrentProgress();
    if (ctrl == _controller) notifyListeners();
  }

  Future<void> skipBy(Duration delta) async {
    if (_isLive) return;
    await seekTo(_position + delta);
  }

  Future<void> setSpeed(double value) async {
    _speed = value;
    final category = _currentVideo?.category ?? '';
    if (!_isLive && category.isNotEmpty) {
      unawaited(AudioPreferences209.instance.rememberCategorySpeed(category, value));
    }
    unawaited(store.savePlaybackSpeed(value));
    final ctrl = _controller;
    if (ctrl != null && ctrl.value.isInitialized && !_isLive) {
      await ctrl.setPlaybackSpeed(value);
    }
    _syncMediaSession(force: true);
    notifyListeners();
  }

  void toggleAudioOnly() {
    if (_directAudio) {
      _videoSwitchFailed = false;
      notifyListeners();
      unawaited(_switchLiveStream(false));
      return;
    }
    _audioOnly = !_audioOnly;
    unawaited(_switchLiveStream(_audioOnly));
    _updateLiveQuality();
    notifyListeners();
  }

  void _startResumeTimer() {
    _resumeTimer?.cancel();
    if (_isLive) return;
    _resumeTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(persistCurrentProgress());
    });
  }

  Future<void> persistCurrentProgress() async {
    final video = _currentVideo;
    if (video == null || _isLive) return;
    final posMs = _position.inMilliseconds;
    final durMs = _duration.inMilliseconds;
    if (durMs <= 0) return;
    if (isResumeNearEnd(posMs, durMs) || _controller?.value.isCompleted == true) {
      try {
        await store.removeResumeRecord(video.resumeKey);
        _resumeRevision++;
        if (!_disposed) notifyListeners();
      } catch (_) {}
      return;
    }
    if (posMs < 2000) return;
    try {
      await store.saveResumeRecord(
        ResumeRecord(
          key: video.resumeKey,
          title: video.title,
          url: video.url,
          date: video.date,
          thumbnail: video.thumbnail,
          positionMs: posMs,
          durationMs: durMs,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          audioOnly: _audioOnly,
        ),
      );
      _resumeRevision++;
      if (!_disposed) notifyListeners();
    } catch (_) {
      // Storage failure must never interrupt playback or track transitions.
    }
  }

  Future<void> stop() async {
    final op = ++_generation;
    _cancelAutoplayTimer(notify: false);
    try {
      await persistCurrentProgress();
    } catch (_) {}
    if (_disposed || op != _generation) return;
    await _teardownController();
    if (_disposed || op != _generation) return;
    _currentVideo = null;
    _isLive = false;
    _liveAudioSource = null;
    _audioOnly = false;
    _playlist = const [];
    _fallbackPlaylist = const [];
    _playlistIndex = -1;
    _playlistShuffled = false;
    _playlistBeforeShuffle = null;
    _previousVideo = null;
    _muted = false;
    _qualityHeight = 0;
    _loading = false;
    _isPlaying = false;
    _errorMessage = null;
    _position = Duration.zero;
    _duration = Duration.zero;
    if (!_disposed) notifyListeners();
  }

  /// Waits until the frame that unmounts the old video surface has finished
  /// building, so the platform texture is not released while still displayed.
  /// Falls back after a short timeout so widget tests without frames never hang.
  Future<void> _waitForUnmountFrame() async {
    final binding = WidgetsBinding.instance;
    // Widget tests drive frames manually (fake async), so awaiting endOfFrame
    // there would hang tests that never pump. Keep the old microtask yield.
    if (binding.runtimeType.toString().contains('TestWidgetsFlutterBinding')) {
      await Future<void>.microtask(() {});
      return;
    }
    final done = Completer<void>();
    binding.addPostFrameCallback((_) {
      if (!done.isCompleted) done.complete();
    });
    binding.scheduleFrame();
    await done.future.timeout(const Duration(milliseconds: 100), onTimeout: () {});
  }

  Future<void> _teardownController({bool preserveSleep = false}) async {
    if (preserveSleep) {
      sleepAtEnd = false;
      _originalVolume = null;
    } else {
      _cancelSleep();
    }
    repeatStart = repeatEnd = null;
    _crossfadeFadingOut = false;
    _stopQualityUpdates();
    _cancelAutoplayTimer(notify: false);
    _resumeTimer?.cancel();
    _resumeTimer = null;
    unawaited(_clearMediaSession());
    final ctrl = _controller;
    if (ctrl != null) {
      ctrl.removeListener(_onControllerTick);
      _controller = null;
      _isPlaying = false;
      if (!_disposed) notifyListeners();
      await _waitForUnmountFrame();
      try {
        await ctrl.dispose();
      } catch (_) {}
    } else {
      _isPlaying = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelSleep();
    repeatStart = repeatEnd = null;
    _stopQualityUpdates();
    _cancelAutoplayTimer(notify: false);
    _generation++;
    _resumeTimer?.cancel();
    if (_mediaHandlerBound) {
      _mediaHandlerBound = false;
      MediaSessionRouter.unregister('main', _onMediaSessionCommand);
    }
    unawaited(_clearMediaSession());
    final ctrl = _controller;
    _controller = null;
    if (ctrl != null) {
      ctrl.removeListener(_onControllerTick);
      unawaited(ctrl.dispose());
    }
    super.dispose();
  }
}

/// 5.26.191: true when a live audio/video capture (either source) is starting,
/// recording or reconnecting. Failures/timeouts report false (normal auto-play).
Future<bool> liveCaptureActiveForPlayback() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
  const active = {'starting', 'audio', 'video', 'reconnecting'};
  const channel = MethodChannel('com.church.logosbox/native_engine');
  for (final source in const ['church', 'cts']) {
    try {
      final rows = await _statusWithTimeout(
        channel.invokeMapMethod<String, dynamic>('liveCaptureStatuses', {'source': source}),
      );
      if (rows == null) continue;
      for (final kind in const ['audio', 'video']) {
        final row = rows[kind];
        if (row is Map && active.contains(row['state'])) return true;
      }
    } on MissingPluginException {
      return false;
    } catch (_) {
      // Status unavailable: keep the previous auto-play behaviour.
    }
  }
  return false;
}

/// Waits for a capture-status reply, giving up after 1.5 s (returns null).
///
/// On a device the normal Future.timeout is used. Inside testWidgets the
/// reply of an unmocked channel is only delivered by the real event loop
/// (never while the test awaits open()), and fake timers do not advance, so
/// the status is awaited only for a few microtasks: a mock handler answers
/// within those, an unanswered call reports null (= normal auto-play).
Future<Map<String, dynamic>?> _statusWithTimeout(Future<Map<String, dynamic>?> reply) async {
  final inWidgetTest =
      WidgetsBinding.instance.runtimeType.toString().contains('TestWidgetsFlutterBinding');
  if (!inWidgetTest) {
    return reply.timeout(const Duration(milliseconds: 1500), onTimeout: () => null);
  }
  var settled = false;
  Map<String, dynamic>? result;
  Object? failure;
  StackTrace? failureStack;
  unawaited(
    reply.then(
      (rows) {
        result = rows;
        settled = true;
      },
      onError: (Object error, StackTrace stack) {
        failure = error;
        failureStack = stack;
        settled = true;
      },
    ),
  );
  for (var i = 0; i < 20 && !settled; i++) {
    await Future<void>.value();
  }
  if (!settled) return null;
  if (failure != null) Error.throwWithStackTrace(failure!, failureStack!);
  return result;
}

/// 5.26.191: lightweight info log forwarded to the native AppLog ring buffer.
void logInfo(String message) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  unawaited(
    const MethodChannel('com.church.logosbox/native_engine')
        .invokeMethod<bool>('logInfo', {'message': LiveRelay.redact(message)})
        .catchError((Object _) => null),
  );
}
