import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show AppLifecycleListener, WidgetsBinding, AppLifecycleState;
import 'package:video_player/video_player.dart';

import '../data/models.dart';
import 'local_store.dart';
import 'live_engine.dart';

class PlaybackController extends ChangeNotifier {
  PlaybackController({
    required this.store,
    this.enableVideoPlugin = true,
  });

  final LocalStore store;
  final bool enableVideoPlugin;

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
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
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
      await next.setVolume(volume);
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
        try { await original.setVolume(volume); } catch (_) {}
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

  Future<void> open(
    VideoItem video, {
    bool isLive = false,
    LiveAudioSource? liveAudioSource,
    bool audioOnly = false,
    int? startAtMs,
  }) async {
    final op = ++_generation;
    if (_currentVideo != null) {
      await persistCurrentProgress();
      if (op != _generation) return;
    }
    await _teardownController();
    if (op != _generation) return;
    _currentVideo = video;
    _isLive = isLive;
    _liveAudioSource = isLive ? liveAudioSource : null;
    _audioOnly = audioOnly;
    _loading = true;
    _isPlaying = false;
    _errorMessage = null;
    _position = Duration(milliseconds: startAtMs ?? 0);
    _duration = Duration.zero;
    notifyListeners();

    if (!enableVideoPlugin) {
      _loading = false;
      _errorMessage = '이 실행 환경에서는 내장 영상 엔진 대신 미리보기 모드로 표시됩니다.';
      notifyListeners();
      return;
    }

    try {
      VideoPlayerController standard() => VideoPlayerController.networkUrl(
        Uri.parse(video.url),
        videoPlayerOptions: VideoPlayerOptions(
          allowBackgroundPlayback: !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android,
        ),
      );
      final uri = Uri.parse(video.url);
      final native = isLive && liveAudioSource != null && uri.scheme == 'https' &&
          !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
      VideoPlayerController ctrl = native
          ? AndroidLiveController(uri, liveAudioSource.name, video.title, audioOnly)
          : standard();
      _controller = ctrl;
      try {
        await ctrl.initialize();
      } catch (_) {
        if (!native || op != _generation) rethrow;
        await ctrl.dispose();
        if (op != _generation) return;
        ctrl = standard();
        _controller = ctrl;
        await ctrl.initialize();
      }
      if (op != _generation) return;
      ctrl.addListener(_onControllerTick);
      if (op != _generation) return;
      if (!isLive && startAtMs != null && startAtMs > 1500) {
        await ctrl.seekTo(Duration(milliseconds: startAtMs));
      }
      if (op != _generation) return;
      if (!isLive) await ctrl.setPlaybackSpeed(_speed);
      if (op != _generation) return;
      await ctrl.play();
      if (op != _generation) return;
      _loading = false;
      _isPlaying = true;
      _syncFromController(ctrl);
      if (isLive && !kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        _hidden = lifecycle == AppLifecycleState.hidden || lifecycle == AppLifecycleState.paused;
        _visibility = AppLifecycleListener(
          onStateChange: (state) {
            if (op != _generation || state == AppLifecycleState.inactive) return;
            final hide = state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
            if (_hidden == hide) return;
            _hidden = hide;
            _updateLiveQuality();
          },
        );
        if (ctrl is AndroidLiveController || _hidden || _audioOnly) _updateLiveQuality();
        if (_audioOnly) unawaited(_switchLiveStream(true));
      }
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
    _isPlaying = val.isPlaying && !val.hasError;
    if (val.hasError) {
      if (_directAudio && _errorMessage == null) {
        unawaited(_switchLiveStream(false, fallback: true));
      }
      _errorMessage ??= '재생 중 연결이 끊어졌습니다. 다시 시도해 주세요.';
      notifyListeners();
      return;
    }
    if (!_loading || val.position > Duration.zero) _position = val.position;
    if (val.duration > Duration.zero) _duration = val.duration;
    notifyListeners();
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
    await open(video, isLive: _isLive, liveAudioSource: _liveAudioSource,
        audioOnly: _audioOnly, startAtMs: _isLive ? null : _position.inMilliseconds);
  }

  Future<void> togglePlayPause() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (ctrl.value.isPlaying) {
      await ctrl.pause();
      if (ctrl != _controller) return;
      await persistCurrentProgress();
    } else {
      await ctrl.play();
    }
    if (ctrl != _controller) return;
    _syncFromController(ctrl);
    notifyListeners();
  }

  Future<void> seekTo(Duration target) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _isLive) return;
    final maxMs = _duration.inMilliseconds;
    if (maxMs <= 0) return;
    final clampedMs = target.inMilliseconds.clamp(0, maxMs).toInt();
    final clamped = Duration(milliseconds: clampedMs);
    await ctrl.seekTo(clamped);
    if (ctrl != _controller) return;
    _position = clamped;
    await persistCurrentProgress();
    if (ctrl == _controller) notifyListeners();
  }

  Future<void> skipBy(Duration delta) async {
    if (_isLive) return;
    await seekTo(_position + delta);
  }

  Future<void> setSpeed(double value) async {
    _speed = value;
    final ctrl = _controller;
    if (ctrl != null && ctrl.value.isInitialized && !_isLive) {
      await ctrl.setPlaybackSpeed(value);
    }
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
    if (posMs < 2000) return;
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
  }

  Future<void> stop() async {
    final op = ++_generation;
    await persistCurrentProgress();
    if (op != _generation) return;
    await _teardownController();
    if (op != _generation) return;
    _currentVideo = null;
    _isLive = false;
    _audioOnly = false;
    _loading = false;
    _isPlaying = false;
    _errorMessage = null;
    _position = Duration.zero;
    _duration = Duration.zero;
    notifyListeners();
  }

  Future<void> _teardownController() async {
    _stopQualityUpdates();
    _resumeTimer?.cancel();
    _resumeTimer = null;
    final ctrl = _controller;
    _controller = null;
    if (ctrl != null) {
      ctrl.removeListener(_onControllerTick);
      try {
        await ctrl.dispose();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _stopQualityUpdates();
    _generation++;
    _resumeTimer?.cancel();
    final ctrl = _controller;
    _controller = null;
    if (ctrl != null) {
      ctrl.removeListener(_onControllerTick);
      unawaited(ctrl.dispose());
    }
    super.dispose();
  }
}
