import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../data/ybs_catalog.dart';
import '../services/app_state.dart';
import '../services/playback_controller.dart';

/// 5.26.192: what a long-press preview should play.
@immutable
class PreviewSource {
  const PreviewSource.video({
    required this.title,
    required this.url,
    this.thumbnail = '',
  })  : localUri = null,
        isAudio = false;

  const PreviewSource.localVideo({required this.title, required Uri uri})
      : url = '',
        thumbnail = '',
        localUri = uri,
        isAudio = false;

  /// Audio-only items never open a video preview.
  const PreviewSource.audio({this.title = ''})
      : url = '',
        thumbnail = '',
        localUri = null,
        isAudio = true;

  final String title;
  final String url;
  final String thumbnail;
  final Uri? localUri;
  final bool isAudio;
}

typedef PreviewControllerFactory = VideoPlayerController Function(PreviewSource source);

/// 5.26.192: single global floating 16:9 long-press preview.
///
/// Owns its own [VideoPlayerController]; never touches [PlaybackController],
/// so the mini-player / background audio session keeps playing untouched.
class VideoPreviewOverlay extends ChangeNotifier {
  VideoPreviewOverlay._();

  static final VideoPreviewOverlay instance = VideoPreviewOverlay._();

  static const String blockedMessage = '녹화 중에는 미리보기를 사용할 수 없어요';
  static const Duration holdDuration = Duration(milliseconds: 400);

  /// Test hooks.
  @visibleForTesting
  static PreviewControllerFactory? debugControllerFactory;
  @visibleForTesting
  static Future<bool> Function()? debugCaptureActive;

  OverlayEntry? _entry;
  VideoPlayerController? _controller;
  PreviewSource? _source;
  Object? _owner;
  int _generation = 0;
  bool _loading = false;
  bool _muted = true;
  bool _failed = false;

  bool get isShowing => _entry != null;
  PreviewSource? get currentSource => _source;
  bool get isMuted => _muted;
  bool get isLoading => _loading;
  @visibleForTesting
  VideoPlayerController? get debugController => _controller;
  @visibleForTesting
  int get generation => _generation;

  /// Starts a preview for [owner]. Any earlier preview is disposed first.
  Future<void> start(BuildContext context, PreviewSource source, {required Object owner}) async {
    if (source.isAudio) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final state = AppStateScope.maybeOf(context);
    dismiss();
    final gen = ++_generation;
    final active = await (debugCaptureActive ?? liveCaptureActiveForPlayback)();
    if (gen != _generation) return;
    if (active) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text(blockedMessage)));
      return;
    }
    _owner = owner;
    _source = source;
    _loading = true;
    _failed = false;
    _muted = true;
    final entry = OverlayEntry(builder: (_) => _PreviewOverlayView(service: this));
    _entry = entry;
    overlay.insert(entry);
    notifyListeners();

    try {
      final resolved = await _resolve(source, state);
      if (gen != _generation) return;
      final ctrl = (debugControllerFactory ?? _defaultFactory)(resolved);
      _controller = ctrl;
      await ctrl.initialize();
      if (gen != _generation) {
        unawaited(_safeDispose(ctrl));
        return;
      }
      await ctrl.setVolume(0.0);
      await ctrl.setLooping(true);
      if (gen != _generation) return;
      await ctrl.play();
      if (gen != _generation) return;
      _loading = false;
      _entry?.markNeedsBuild();
      notifyListeners();
    } catch (_) {
      if (gen != _generation) return;
      _loading = false;
      _failed = true;
      _entry?.markNeedsBuild();
      notifyListeners();
    }
  }

  Future<PreviewSource> _resolve(PreviewSource source, AppState? state) async {
    if (source.localUri != null) return source;
    final url = source.url;
    // YBSTV list cards carry the page URL; resolve the stream like the player does.
    if (state != null && YbsCatalog.isOfficialUrl(url)) {
      final stream = await state.api.resolveYbsStream(url);
      return PreviewSource.video(title: source.title, url: stream, thumbnail: source.thumbnail);
    }
    return source;
  }

  static VideoPlayerController _defaultFactory(PreviewSource source) {
    final options = VideoPlayerOptions(mixWithOthers: true);
    final local = source.localUri;
    if (local != null) {
      if (local.scheme == 'content') {
        return VideoPlayerController.contentUri(local, videoPlayerOptions: options);
      }
      return VideoPlayerController.file(
        File(local.scheme == 'file' ? local.toFilePath() : local.path),
        videoPlayerOptions: options,
      );
    }
    final uri = Uri.parse(source.url);
    if (uri.scheme == 'content') {
      return VideoPlayerController.contentUri(uri, videoPlayerOptions: options);
    }
    if (uri.scheme == 'file' || (uri.scheme.isEmpty && source.url.startsWith('/'))) {
      return VideoPlayerController.file(File(uri.path), videoPlayerOptions: options);
    }
    return VideoPlayerController.networkUrl(uri, videoPlayerOptions: options);
  }

  Future<void> toggleSound() async {
    final ctrl = _controller;
    _muted = !_muted;
    _entry?.markNeedsBuild();
    notifyListeners();
    if (ctrl == null) return;
    try {
      await ctrl.setVolume(_muted ? 0.0 : 1.0);
    } catch (_) {}
  }

  /// Ends the preview started by [owner] (no-op if another owner took the slot).
  void end(Object owner) {
    if (_owner != null && !identical(_owner, owner)) return;
    dismiss();
  }

  /// Removes the overlay and disposes the preview controller immediately.
  void dismiss() {
    _generation++;
    final entry = _entry;
    final ctrl = _controller;
    _entry = null;
    _controller = null;
    _owner = null;
    _source = null;
    _loading = false;
    _failed = false;
    if (entry != null) {
      try {
        entry.remove();
      } catch (_) {}
      entry.dispose();
    }
    if (ctrl != null) unawaited(_safeDispose(ctrl));
    if (entry != null || ctrl != null) notifyListeners();
  }

  static Future<void> _safeDispose(VideoPlayerController ctrl) async {
    try {
      await ctrl.pause();
    } catch (_) {}
    try {
      await ctrl.dispose();
    } catch (_) {}
  }

  @visibleForTesting
  void resetForTest() {
    dismiss();
    debugControllerFactory = null;
    debugCaptureActive = null;
  }
}

class _PreviewOverlayView extends StatelessWidget {
  const _PreviewOverlayView({required this.service});

  final VideoPreviewOverlay service;

  @override
  Widget build(BuildContext context) {
    final source = service.currentSource;
    if (source == null) return const SizedBox.shrink();
    final media = MediaQuery.of(context);
    final width = media.size.width - 32;
    final ctrl = service.debugController;
    final ready = !service.isLoading && !service._failed && ctrl != null && ctrl.value.isInitialized;
    return Positioned.fill(
      key: const ValueKey('long-press-preview-overlay'),
      child: IgnorePointer(
        ignoring: false,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(color: Colors.black.withValues(alpha: 0.72)),
              ),
            ),
            Positioned(
              top: media.padding.top + 24,
              left: 16,
              width: width,
              child: IgnorePointer(
                ignoring: false,
                child: Material(
                  color: Colors.transparent,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ColoredBox(color: Colors.black),
                              if (!ready && source.thumbnail.isNotEmpty)
                                Image.network(
                                  source.thumbnail,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                ),
                              if (ready)
                                FittedBox(
                                  fit: BoxFit.contain,
                                  child: SizedBox(
                                    width: ctrl.value.size.width > 0 ? ctrl.value.size.width : 16,
                                    height: ctrl.value.size.height > 0 ? ctrl.value.size.height : 9,
                                    child: VideoPlayer(ctrl),
                                  ),
                                ),
                              if (service.isLoading)
                                ColoredBox(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  child: const Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.4,
                                            color: Colors.white,
                                          ),
                                        ),
                                        SizedBox(height: 8),
                                        Text(
                                          '미리보기 불러오는 중',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                            decoration: TextDecoration.none,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (service._failed)
                                const Center(
                                  child: Text(
                                    '미리보기를 불러오지 못했어요',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.white,
                                      decoration: TextDecoration.none,
                                    ),
                                  ),
                                ),
                              if (ready)
                                Positioned(
                                  top: 8,
                                  left: 8,
                                  child: Container(
                                    key: const ValueKey('long-press-preview-badge'),
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.6),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          service.isMuted
                                              ? Icons.volume_off_rounded
                                              : Icons.volume_up_rounded,
                                          size: 14,
                                          color: Colors.white,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          service.isMuted ? '미리보기 · 음소거' : '미리보기 · 소리 켜짐',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                            decoration: TextDecoration.none,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (ready)
                                Positioned(
                                  right: 8,
                                  bottom: 8,
                                  child: Semantics(
                                    button: true,
                                    label: service.isMuted ? '소리 켜기' : '음소거',
                                    child: GestureDetector(
                                      key: const ValueKey('long-press-preview-sound'),
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => unawaited(service.toggleSound()),
                                      child: Container(
                                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                        padding: const EdgeInsets.symmetric(horizontal: 12),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.6),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              service.isMuted
                                                  ? Icons.volume_up_rounded
                                                  : Icons.volume_off_rounded,
                                              size: 18,
                                              color: Colors.white,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              service.isMuted ? '소리 켜기' : '음소거',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.white,
                                                decoration: TextDecoration.none,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                source.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              '손을 떼면 닫힘',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white70,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 5.26.192: wraps a video card/row; holding it for 400 ms shows the floating
/// muted preview, releasing (or cancelling, e.g. by scrolling) closes it.
class LongPressVideoPreview extends StatefulWidget {
  const LongPressVideoPreview({
    super.key,
    required this.source,
    required this.child,
  });

  final PreviewSource source;
  final Widget child;

  @override
  State<LongPressVideoPreview> createState() => _LongPressVideoPreviewState();
}

class _LongPressVideoPreviewState extends State<LongPressVideoPreview> {
  final Object _owner = Object();
  bool _started = false;

  void _onStart(LongPressStartDetails _) {
    if (widget.source.isAudio) return;
    _started = true;
    unawaited(HapticFeedback.mediumImpact());
    unawaited(VideoPreviewOverlay.instance.start(context, widget.source, owner: _owner));
  }

  void _onEnd() {
    if (!_started) return;
    _started = false;
    VideoPreviewOverlay.instance.end(_owner);
  }

  @override
  void dispose() {
    if (_started) VideoPreviewOverlay.instance.end(_owner);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.source.isAudio) return widget.child;
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: <Type, GestureRecognizerFactory>{
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(duration: VideoPreviewOverlay.holdDuration),
          (recognizer) {
            recognizer
              ..onLongPressStart = _onStart
              ..onLongPressEnd = ((_) => _onEnd())
              ..onLongPressCancel = _onEnd;
          },
        ),
      },
      child: widget.child,
    );
  }
}
