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

  String get key => localUri?.toString() ?? url;
}

typedef PreviewControllerFactory = VideoPlayerController Function(PreviewSource source);

/// 5.26.193: single global INLINE long-press preview (no floating window).
///
/// The [VideoPlayerController] lives here, not in a card State, so a locked
/// preview keeps playing with sound while its card is scrolled off-screen and
/// re-attaches when the card is built again.
///
/// Hold ~400 ms: inline preview starts with sound. Keep holding until ~3 s
/// total: preview locks (keeps playing after release / scroll). Releasing
/// earlier stops it. Never touches [PlaybackController].
class InlineVideoPreviewManager extends ChangeNotifier {
  InlineVideoPreviewManager._() {
    PlaybackController.onPlaybackOpened = stop;
  }

  static final InlineVideoPreviewManager instance = InlineVideoPreviewManager._();

  static const String blockedMessage = '녹화 중에는 미리보기를 사용할 수 없어요';
  static const Duration holdDuration = Duration(milliseconds: 400);

  /// Time after the 400 ms long-press trigger until the ~3 s lock.
  static const Duration lockDelay = Duration(milliseconds: 2600);

  /// Test hooks.
  @visibleForTesting
  static PreviewControllerFactory? debugControllerFactory;
  @visibleForTesting
  static Future<bool> Function()? debugCaptureActive;

  VideoPlayerController? _controller;
  PreviewSource? _source;
  Object? _owner;
  OverlayState? _overlay;
  OverlayEntry? _stopBar;
  Timer? _lockTimer;
  int _generation = 0;
  bool _loading = false;
  bool _failed = false;
  bool _muted = false;
  bool _locked = false;
  bool _holding = false;
  final Set<Object> _hosts = <Object>{};

  bool get isActive => _source != null;
  bool get isShowing => isActive;
  bool get isLocked => _locked;
  PreviewSource? get currentSource => _source;
  bool get isMuted => _muted;
  bool get isLoading => _loading;
  bool get failed => _failed;
  VideoPlayerController? get controller => _controller;
  @visibleForTesting
  VideoPlayerController? get debugController => _controller;
  @visibleForTesting
  int get generation => _generation;
  @visibleForTesting
  bool get debugLockTimerActive => _lockTimer?.isActive ?? false;

  bool isActiveFor(PreviewSource source) =>
      _source != null && !source.isAudio && _source!.key == source.key;

  /// Starts an inline preview for [owner]. Any earlier preview is disposed first.
  Future<void> start(BuildContext context, PreviewSource source, {required Object owner}) async {
    if (source.isAudio) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final state = AppStateScope.maybeOf(context);
    stop();
    final gen = ++_generation;
    final active = await (debugCaptureActive ?? liveCaptureActiveForPlayback)();
    if (gen != _generation) return;
    if (active) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text(blockedMessage)));
      return;
    }
    // 5.26.201: the preview starts with sound and does not mix with others, so
    // pause the main player first; otherwise its exclusive Android audio focus
    // would silence (or be fought by) the inline preview.
    final mainPlayback = state?.playback;
    if (mainPlayback != null && mainPlayback.isPlaying) {
      try {
        await mainPlayback.controller?.pause();
      } catch (_) {}
      if (gen != _generation) return;
    }
    _owner = owner;
    _source = source;
    _overlay = overlay;
    _loading = true;
    _failed = false;
    _muted = false;
    _locked = false;
    _holding = true;
    _lockTimer?.cancel();
    _lockTimer = Timer(lockDelay, _lock);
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
      await ctrl.setVolume(1.0);
      await ctrl.setLooping(true);
      if (gen != _generation) return;
      await ctrl.play();
      if (gen != _generation) return;
      // Re-apply the current mute state after play (the user may have toggled
      // sound while the preview was still loading).
      await ctrl.setVolume(_muted ? 0.0 : 1.0);
      if (gen != _generation) return;
      _loading = false;
      notifyListeners();
    } catch (_) {
      if (gen != _generation) return;
      _loading = false;
      _failed = true;
      notifyListeners();
    }
  }

  void _lock() {
    _lockTimer = null;
    if (_source == null || !_holding || _locked) return;
    _locked = true;
    unawaited(HapticFeedback.mediumImpact());
    notifyListeners();
    _syncStopBar();
  }

  Future<PreviewSource> _resolve(PreviewSource source, AppState? state) async {
    if (source.localUri != null) return source;
    final url = source.url;
    if (state != null && YbsCatalog.isOfficialUrl(url)) {
      final stream = await state.api.resolveYbsStream(url);
      return PreviewSource.video(title: source.title, url: stream, thumbnail: source.thumbnail);
    }
    return source;
  }

  static VideoPlayerController _defaultFactory(PreviewSource source) {
    // 5.26.201: unmuted previews take audio focus like the main player.
    final options = VideoPlayerOptions(mixWithOthers: instance._muted);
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
    notifyListeners();
    if (ctrl == null) return;
    try {
      await ctrl.setVolume(_muted ? 0.0 : 1.0);
    } catch (_) {}
  }

  /// Finger released / gesture cancelled by [owner].
  /// Before the 3 s lock this stops the preview; after the lock it keeps playing.
  void release(Object owner) {
    if (_owner != null && !identical(_owner, owner)) return;
    if (_locked && _source != null) {
      _holding = false;
      return;
    }
    stop();
  }

  /// 5.26.192 compatibility: same as [release].
  void end(Object owner) => release(owner);

  /// Stops and disposes the preview (any owner).
  void stop() {
    _generation++;
    _lockTimer?.cancel();
    _lockTimer = null;
    final ctrl = _controller;
    final had = _source != null || ctrl != null;
    _controller = null;
    _owner = null;
    _source = null;
    _loading = false;
    _failed = false;
    _locked = false;
    _holding = false;
    _removeStopBar();
    if (ctrl != null) unawaited(_safeDispose(ctrl));
    if (had) notifyListeners();
  }

  void dismiss() => stop();

  /// Inline hosts report whether the active preview is currently on screen.
  void hostAttached(Object host) {
    _hosts.add(host);
    _scheduleStopBarSync();
  }

  void hostDetached(Object host) {
    _hosts.remove(host);
    _scheduleStopBarSync();
  }

  void _scheduleStopBarSync() {
    scheduleMicrotask(_syncStopBar);
  }

  void _syncStopBar() {
    final want = _locked && _source != null && _hosts.isEmpty && _overlay != null;
    if (want && _stopBar == null) {
      final entry = OverlayEntry(builder: (_) => _PreviewStopBar(manager: this));
      _stopBar = entry;
      try {
        _overlay!.insert(entry);
      } catch (_) {
        _stopBar = null;
      }
    } else if (!want) {
      _removeStopBar();
    } else {
      _stopBar?.markNeedsBuild();
    }
  }

  void _removeStopBar() {
    final entry = _stopBar;
    _stopBar = null;
    if (entry == null) return;
    try {
      entry.remove();
    } catch (_) {}
    entry.dispose();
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
    stop();
    _hosts.clear();
    debugControllerFactory = null;
    debugCaptureActive = null;
  }
}

/// 5.26.192 compatibility name.
typedef VideoPreviewOverlay = InlineVideoPreviewManager;

/// Small control shown only while a locked preview's card is scrolled off-screen.
class _PreviewStopBar extends StatelessWidget {
  const _PreviewStopBar({required this.manager});

  final InlineVideoPreviewManager manager;

  @override
  Widget build(BuildContext context) {
    final source = manager.currentSource;
    if (source == null) return const SizedBox.shrink();
    final media = MediaQuery.of(context);
    return Positioned(
      left: 16,
      right: 16,
      bottom: media.padding.bottom + 84,
      child: Material(
        key: const ValueKey('inline-preview-stop-bar'),
        color: Colors.black.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: [
              const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '고정 재생 중 · ${source.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
              TextButton(
                key: const ValueKey('inline-preview-stop-bar-button'),
                onPressed: manager.stop,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                ),
                child: const Text('미리보기 중지'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 5.26.193: the inline 16:9 preview surface shown inside a card/row.
class InlinePreviewSurface extends StatelessWidget {
  const InlinePreviewSurface({super.key, required this.manager});

  final InlineVideoPreviewManager manager;

  @override
  Widget build(BuildContext context) {
    final source = manager.currentSource;
    if (source == null) return const SizedBox.shrink();
    final ctrl = manager.controller;
    final ready =
        !manager.isLoading && !manager.failed && ctrl != null && ctrl.value.isInitialized;
    final badge = manager.isLocked
        ? '고정 재생 중'
        : (manager.isMuted ? '미리보기 · 음소거' : '3초 누르면 계속 재생');
    return Stack(
      key: const ValueKey('inline-preview-surface'),
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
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
        if (manager.isLoading)
          ColoredBox(
            color: Colors.black.withValues(alpha: 0.45),
            child: const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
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
        if (manager.failed)
          const Center(
            child: Text(
              '미리보기를 불러오지 못했어요',
              style: TextStyle(fontSize: 12, color: Colors.white, decoration: TextDecoration.none),
            ),
          ),
        Positioned(
          top: 8,
          left: 8,
          child: Container(
            key: const ValueKey('inline-preview-badge'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badge,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                decoration: TextDecoration.none,
              ),
            ),
          ),
        ),
        if (manager.isLocked)
          Positioned(
            top: 0,
            right: 0,
            child: IconButton(
              key: const ValueKey('inline-preview-close'),
              tooltip: '미리보기 중지',
              onPressed: manager.stop,
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              style: IconButton.styleFrom(
                backgroundColor: Colors.black.withValues(alpha: 0.55),
                minimumSize: const Size(48, 48),
              ),
            ),
          ),
        Positioned(
          right: 4,
          bottom: 4,
          child: Semantics(
            button: true,
            label: manager.isMuted ? '소리 꺼짐, 탭하면 소리 켜기' : '소리 켜짐, 탭하면 음소거',
            child: GestureDetector(
              key: const ValueKey('inline-preview-sound'),
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(manager.toggleSound()),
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
                      manager.isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      manager.isMuted ? '🔇 소리 꺼짐' : '🔊 소리 켜짐',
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
    );
  }
}

/// Shows [InlinePreviewSurface] in place of [child] while this source plays.
class InlinePreviewSlot extends StatefulWidget {
  const InlinePreviewSlot({super.key, required this.source, required this.child});

  final PreviewSource source;
  final Widget child;

  @override
  State<InlinePreviewSlot> createState() => _InlinePreviewSlotState();
}

class _InlinePreviewSlotState extends State<InlinePreviewSlot> {
  final Object _host = Object();
  bool _registered = false;

  InlineVideoPreviewManager get _m => InlineVideoPreviewManager.instance;

  @override
  void initState() {
    super.initState();
    _m.addListener(_onChange);
  }

  void _onChange() {
    if (mounted) setState(() {});
    _syncHost();
  }

  void _syncHost() {
    final active = _m.isActiveFor(widget.source);
    if (active && !_registered) {
      _registered = true;
      _m.hostAttached(_host);
    } else if (!active && _registered) {
      _registered = false;
      _m.hostDetached(_host);
    }
  }

  @override
  void dispose() {
    _m.removeListener(_onChange);
    if (_registered) {
      _registered = false;
      _m.hostDetached(_host);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncHost();
    if (!_m.isActiveFor(widget.source)) return widget.child;
    return InlinePreviewSurface(manager: _m);
  }
}

/// 5.26.193: wraps a video card/row.
///
/// Hold 400 ms to start the inline preview; hold ~3 s to lock it.
/// For rows without a poster slot ([inlineBelow] = true) an inline 16:9 box
/// expands right under the row while this source is previewing.
class LongPressVideoPreview extends StatefulWidget {
  const LongPressVideoPreview({
    super.key,
    required this.source,
    required this.child,
    this.inlineBelow = false,
  });

  final PreviewSource source;
  final Widget child;
  final bool inlineBelow;

  @override
  State<LongPressVideoPreview> createState() => _LongPressVideoPreviewState();
}

class _LongPressVideoPreviewState extends State<LongPressVideoPreview> {
  final Object _owner = Object();
  bool _started = false;

  InlineVideoPreviewManager get _m => InlineVideoPreviewManager.instance;

  void _onStart(LongPressStartDetails _) {
    if (widget.source.isAudio) return;
    _started = true;
    unawaited(HapticFeedback.mediumImpact());
    unawaited(_m.start(context, widget.source, owner: _owner));
  }

  void _onEnd() {
    if (!_started) return;
    _started = false;
    _m.release(_owner);
  }

  @override
  void dispose() {
    // A locked preview outlives its card (scrolled off-screen keeps playing).
    if (_started && !(_m.isLocked && _m.isActiveFor(widget.source))) {
      _m.release(_owner);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.source.isAudio) return widget.child;
    final detector = RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: <Type, GestureRecognizerFactory>{
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(duration: InlineVideoPreviewManager.holdDuration),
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
    if (!widget.inlineBelow) return detector;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        detector,
        _InlineBelowBox(source: widget.source),
      ],
    );
  }
}

class _InlineBelowBox extends StatefulWidget {
  const _InlineBelowBox({required this.source});
  final PreviewSource source;

  @override
  State<_InlineBelowBox> createState() => _InlineBelowBoxState();
}

class _InlineBelowBoxState extends State<_InlineBelowBox> {
  final Object _host = Object();
  bool _registered = false;
  InlineVideoPreviewManager get _m => InlineVideoPreviewManager.instance;

  @override
  void initState() {
    super.initState();
    _m.addListener(_onChange);
  }

  void _onChange() {
    if (mounted) setState(() {});
    _sync();
  }

  void _sync() {
    final active = _m.isActiveFor(widget.source);
    if (active && !_registered) {
      _registered = true;
      _m.hostAttached(_host);
    } else if (!active && _registered) {
      _registered = false;
      _m.hostDetached(_host);
    }
  }

  @override
  void dispose() {
    _m.removeListener(_onChange);
    if (_registered) _m.hostDetached(_host);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _sync();
    if (!_m.isActiveFor(widget.source)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: InlinePreviewSurface(manager: _m),
        ),
      ),
    );
  }
}
