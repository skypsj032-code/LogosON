import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import '../data/models.dart';
import 'local_store.dart';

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
      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse(video.url),
        videoPlayerOptions: VideoPlayerOptions(
          allowBackgroundPlayback: isLive && !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android,
        ),
      );
      _controller = ctrl;
      ctrl.addListener(_onControllerTick);
      await ctrl.initialize();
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
    _audioOnly = !_audioOnly;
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
