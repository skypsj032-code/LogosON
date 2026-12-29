import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

Widget playbackSurface(VideoPlayerController ctrl) => ctrl is AndroidLiveController
    ? Texture(key: ValueKey(ctrl.surfaceId), textureId: ctrl.surfaceId)
    : VideoPlayer(ctrl, key: ObjectKey(ctrl));

/// Live-only adapter. The standard plugin remains responsible for VOD and fallback.
class AndroidLiveController extends VideoPlayerController {
  AndroidLiveController(
    this.url,
    this.source,
    this.title,
    this.listen, {
    this.maxReconnectAttempts = 3,
    this.reconnectBaseDelay = const Duration(seconds: 2),
  }) : super.networkUrl(url);

  static const _channel = MethodChannel('logoson/live-engine');
  static int _serial = 0;
  static AndroidLiveController? _current;
  final int _id = ++_serial;
  final Uri url;
  final String source;
  final String title;
  final bool listen;
  final int maxReconnectAttempts;
  final Duration reconnectBaseDelay;
  int surfaceId = -1;
  bool _closed = false;
  int _reconnectAttempts = 0;
  Timer? _reconnectTimer;

  void _scheduleReconnect() {
    if (_closed || _reconnectTimer != null) return;
    if (_reconnectAttempts >= maxReconnectAttempts) {
      value = value.copyWith(errorDescription: '라이브 연결 오류 (자동 재연결 실패)');
      return;
    }
    _reconnectAttempts++;
    final attempt = _reconnectAttempts;
    final delay = reconnectBaseDelay * (1 << (attempt - 1));
    value = value.copyWith(
      isBuffering: true,
      errorDescription: '연결이 끊어져 다시 연결 중… ($attempt/$maxReconnectAttempts)',
    );
    _reconnectTimer = Timer(delay, () async {
      _reconnectTimer = null;
      if (_closed) return;
      try {
        await _send('play');
      } catch (_) {
        if (!_closed) _scheduleReconnect();
      }
    });
  }

  @override
  Future<void> initialize() async {
    _current = this;
    _channel.setMethodCallHandler((call) async {
      final event = call.arguments as Map;
      if (call.method != 'state' || event['id'] != _id || _closed) return;
      final w = (event['width'] as num).toDouble();
      final h = (event['height'] as num).toDouble();
      final playing = event['playing'] == true;
      final failed = event['failed'] == true;
      if (playing && !failed) {
        _reconnectAttempts = 0;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
      }
      if (failed) {
        value = value.copyWith(
          isPlaying: false,
          isBuffering: event['buffering'] == true,
          size: w > 0 && h > 0 ? Size(w, h) : value.size,
        );
        _scheduleReconnect();
        return;
      }
      value = value.copyWith(
        isPlaying: playing,
        isBuffering: event['buffering'] == true,
        size: w > 0 && h > 0 ? Size(w, h) : value.size,
        errorDescription: null,
      );
    });
    final state = WidgetsBinding.instance.lifecycleState;
    final id = await _channel.invokeMethod<int>('open', {
      'id': _id, 'source': source, 'title': title, 'url': url.toString(),
      'listen': listen, 'hidden': state == AppLifecycleState.hidden || state == AppLifecycleState.paused,
    }).timeout(const Duration(seconds: 15));
    if (_closed || id == null || id < 0) throw StateError('Live surface unavailable');
    surfaceId = id;
    value = value.copyWith(isInitialized: true,
        size: value.size.isEmpty ? const Size(640, 360) : value.size);
  }

  Future<void> _send(String name, [Map<String, Object> args = const {}]) async {
    if (!_closed) await _channel.invokeMethod<void>(name, {'id': _id, ...args});
  }

  Future<void> limitHeight(int height) => _send('quality', {'height':height});

  Future<void> visibility(bool hidden, bool audio) async {
    try {
      await _send('visibility', {'hidden': hidden, 'listen': audio});
    } on PlatformException {
      // Keep the current stream on unsupported track changes.
    }
  }

  @override
  Future<void> play() => _send('play');
  @override
  Future<void> pause() => _send('pause');
  @override
  Future<void> setVolume(double volume) async {
    final level = volume.clamp(0.0, 1.0).toDouble();
    await _send('volume', {'volume': level});
    if (!_closed) value = value.copyWith(volume: level);
  }

  @override
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (_current == this) {
      _current = null;
      _channel.setMethodCallHandler(null);
    }
    try {
      await _channel.invokeMethod<void>('dispose', {'id': _id});
    } catch (_) {
      // Engine teardown also releases its surface.
    } finally {
      await super.dispose();
    }
  }
}
