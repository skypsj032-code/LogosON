import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

Widget playbackSurface(VideoPlayerController ctrl) => ctrl is AndroidLiveController
    ? Texture(key: ValueKey(ctrl.surfaceId), textureId: ctrl.surfaceId)
    : VideoPlayer(ctrl, key: ObjectKey(ctrl));

/// Live-only adapter. The standard plugin remains responsible for VOD and fallback.
class AndroidLiveController extends VideoPlayerController {
  AndroidLiveController(this.url, this.source, this.title, this.listen)
      : super.networkUrl(url);

  static const _channel = MethodChannel('logoson/live-engine');
  static int _serial = 0;
  static AndroidLiveController? _current;
  final int _id = ++_serial;
  final Uri url;
  final String source;
  final String title;
  final bool listen;
  int surfaceId = -1;
  bool _closed = false;

  @override
  Future<void> initialize() async {
    _current = this;
    _channel.setMethodCallHandler((call) async {
      final event = call.arguments as Map;
      if (call.method != 'state' || event['id'] != _id || _closed) return;
      final w = (event['width'] as num).toDouble();
      final h = (event['height'] as num).toDouble();
      value = value.copyWith(
        isPlaying: event['playing'] == true,
        isBuffering: event['buffering'] == true,
        size: w > 0 && h > 0 ? Size(w, h) : value.size,
        errorDescription: event['failed'] == true ? '라이브 연결 오류' : null,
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
