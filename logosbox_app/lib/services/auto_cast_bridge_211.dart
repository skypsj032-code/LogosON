import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models.dart';
import 'live_relay.dart';
import 'playback_controller.dart';

/// 5.26.211: Android Auto -> Dart playback bridge.
///
/// The native [AutoBrowseService211] resolves a browsed media id against local
/// data (최근 재생 · 내 재생목록 · 저장한 파일) and sends the playable payload here.
/// Playback goes through the app's real [PlaybackController].
class AutoCarBridge211 {
  AutoCarBridge211._();

  static const MethodChannel channel = MethodChannel('logoson/auto211');
  static PlaybackController? _playback;
  static bool _attached = false;

  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Starts listening. Safe to call more than once.
  static Future<void> attach(PlaybackController playback) async {
    _playback = playback;
    if (!_android) return;
    if (!_attached) {
      _attached = true;
      channel.setMethodCallHandler(_onCall);
    }
    try {
      final pending = await channel.invokeMethod<Object?>('ready');
      if (pending is Map) await playPayload(Map<Object?, Object?>.from(pending));
    } on MissingPluginException {
      // Not hosted by the Android activity.
    } on PlatformException {
      // Ignore transient channel errors.
    }
  }

  static Future<Object?> _onCall(MethodCall call) async {
    final args = call.arguments;
    if (call.method == 'play' && args is Map) {
      await playPayload(Map<Object?, Object?>.from(args));
    } else if (call.method == 'command' && args is Map) {
      await handleCommand(
        args['command']?.toString() ?? '',
        (args['positionMs'] as num?)?.toInt(),
      );
    }
    return null;
  }

  static VideoItem? videoFromMap(Object? raw) {
    if (raw is! Map) return null;
    final url = raw['url']?.toString() ?? '';
    if (url.isEmpty) return null;
    final title = (raw['title']?.toString() ?? '').trim();
    return VideoItem(
      title: title.isEmpty ? '저장 파일' : title,
      date: raw['date']?.toString() ?? '',
      url: url,
      thumbnail: raw['thumbnail']?.toString() ?? '',
      seq: raw['seq']?.toString() ?? '',
      category: raw['category']?.toString() ?? '',
      detailUrl: raw['detailUrl']?.toString() ?? '',
      source: (raw['source']?.toString() ?? '').isEmpty ? 'logos' : raw['source'].toString(),
    );
  }

  /// Plays a resolved Android Auto item on the real playback controller.
  /// Car playback is audio-only (video is not shown on the car screen).
  static Future<bool> playPayload(Map<Object?, Object?> payload) async {
    final playback = _playback;
    final video = videoFromMap(payload);
    if (playback == null || video == null) return false;
    final queue = <VideoItem>[];
    final rawQueue = payload['queue'];
    if (rawQueue is List) {
      for (final item in rawQueue) {
        final v = videoFromMap(item);
        if (v != null) queue.add(v);
      }
    }
    final startAt = (payload['positionMs'] as num?)?.toInt() ?? 0;
    await playback.open(
      video,
      audioOnly: true,
      startAtMs: startAt > 0 ? startAt : null,
      playlist: queue.length > 1 ? queue : null,
      fromAuto: true,
    );
    return true;
  }

  static Future<void> handleCommand(String command, int? positionMs) async {
    final playback = _playback;
    if (playback == null) return;
    switch (command) {
      case 'play':
        if (!playback.isPlaying) await playback.togglePlayPause();
      case 'pause':
        if (playback.isPlaying) await playback.togglePlayPause();
      case 'stop':
        await playback.stop();
      case 'next':
        await playback.playNext();
      case 'previous':
        await playback.playPrevious();
      case 'seek':
        if (positionMs != null) await playback.seekTo(Duration(milliseconds: positionMs));
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _playback = null;
    _attached = false;
  }
}

/// 5.26.211: TV 전송(Cast / Smart View). Opens the system cast settings
/// (cast -> Wi-Fi display -> general settings) and shares the video title/link.
class CastBridge211 {
  CastBridge211._();

  static const MethodChannel channel = MethodChannel('logoson/cast211');

  /// Returns "cast", "wifiDisplay", "settings", "none" or "unavailable".
  static Future<String> openCastSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return 'unavailable';
    try {
      return await channel.invokeMethod<String>('openCastSettings') ?? 'none';
    } on MissingPluginException {
      return 'unavailable';
    } on PlatformException {
      return 'none';
    }
  }

  static Future<bool> shareVideo({required String title, required String link}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await channel.invokeMethod<bool>('shareVideo', {'title': LiveRelay.redact(title), 'link': LiveRelay.shareLink(link)}) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// User-facing result line after opening the TV transfer settings.
  static String resultMessage(String result) {
    switch (result) {
      case 'cast':
        return 'TV 전송(화면 전송) 설정을 열었어요. 같은 Wi-Fi의 TV를 골라 주세요.';
      case 'wifiDisplay':
        return '스마트 뷰(화면 미러링) 설정을 열었어요. 연결할 TV를 골라 주세요.';
      case 'settings':
        return '기기 설정을 열었어요. 연결 메뉴에서 화면 전송·스마트 뷰를 찾아 주세요.';
      default:
        return '이 기기에서는 화면 전송 설정을 열 수 없어요. 영상 링크 공유를 이용해 주세요.';
    }
  }
}
