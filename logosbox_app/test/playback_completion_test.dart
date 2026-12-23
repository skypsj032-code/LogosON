import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

class _FakeVideoPlayerController extends VideoPlayerController {
  _FakeVideoPlayerController(this.label, String url, this.events)
      : super.networkUrl(Uri.parse(url));

  final String label;
  final List<String> events;
  bool disposed = false;

  @override
  Future<void> initialize() async {
    events.add('init:$label');
    value = VideoPlayerValue(
      duration: const Duration(minutes: 50),
      size: const Size(1280, 720),
      isInitialized: true,
      isPlaying: false,
    );
  }

  @override
  Future<void> play() async {
    if (disposed) throw StateError('play after dispose');
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    if (disposed) throw StateError('pause after dispose');
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    if (disposed) throw StateError('seekTo after dispose');
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    if (disposed) throw StateError('setPlaybackSpeed after dispose');
    value = value.copyWith(playbackSpeed: speed);
  }

  void simulateCompleted() {
    value = value.copyWith(
      position: value.duration,
      isPlaying: false,
      isCompleted: true,
    );
  }

  @override
  // ignore: must_call_super
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    events.add('dispose:$label');
    // Skip super.dispose() platform channel teardown in unit tests.
  }
}

class _ThrowingStore extends LocalStore {
  _ThrowingStore(super.prefs);

  @override
  Future<void> saveResumeRecord(ResumeRecord record) async {
    throw StateError('disk full');
  }
}

void main() {
  testWidgets(
    'Replay completion unmounts old controller before dispose and opens next video via fallback playlist',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = _ThrowingStore(prefs);
      final events = <String>[];
      final created = <String, _FakeVideoPlayerController>{};

      const v1 = VideoItem(
        title: '5부예배',
        date: '2026-12-20',
        url: 'https://cdn.yonsei.or.kr/sermon5.mp4',
        seq: '501',
      );
      const v2 = VideoItem(
        title: '주일 저녁예배',
        date: '2026-12-20',
        url: 'https://cdn.yonsei.or.kr/sermon6.mp4',
        seq: '502',
      );

      final playback = PlaybackController(
        store: store,
        controllerBuilder: (video, isLive) {
          final label = video.seq.isNotEmpty ? video.seq : video.title;
          final ctrl = _FakeVideoPlayerController(label, video.url, events);
          created[label] = ctrl;
          return ctrl;
        },
      );
      addTearDown(playback.dispose);

      // Observe controller nulling (surface unmount) vs dispose ordering.
      VideoPlayerController? observed;
      playback.addListener(() {
        final next = playback.controller;
        if (observed != null && next == null) {
          events.add('unmount:${(observed as _FakeVideoPlayerController).label}');
        }
        observed = next;
      });

      // Open 5부예배 without an explicit playlist, then register fallback related videos.
      await playback.open(v1);
      playback.setFallbackPlaylist(const [v1, v2]);

      expect(playback.currentVideo?.url, v1.url);
      expect(playback.nextVideo?.url, v2.url);
      expect(created['501']?.disposed, isFalse);

      // Simulate seeking to the end and reaching completion.
      created['501']!.simulateCompleted();
      expect(playback.autoplaySeconds, 10);

      // Advance fake clock through the 10-second countdown.
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(playback.currentVideo?.url, v2.url);
      expect(created['501']?.disposed, isTrue);
      expect(created['502']?.disposed, isFalse);

      final unmountIdx = events.indexOf('unmount:501');
      final disposeIdx = events.indexOf('dispose:501');
      final initNextIdx = events.indexOf('init:502');
      expect(unmountIdx, greaterThanOrEqualTo(0));
      expect(disposeIdx, greaterThan(unmountIdx));
      expect(initNextIdx, greaterThan(disposeIdx));
      expect(tester.takeException(), isNull);
    },
  );
}
