import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../screens/library_screen.dart';
import '../services/app_state.dart';
import '../services/live_relay.dart';
import '../services/server_capture_service.dart';
import '../theme/logos_tokens.dart';
import 'sanctuary_widgets.dart';
import 'saved_capture_222.dart';

/// 5.26.225: Admin-only manual server audio/video capture card shared between
/// the Live tab and PlayerScreen. Hidden completely unless [LiveRelay.isAdmin].
class ServerCaptureCard extends StatelessWidget {
  const ServerCaptureCard({
    super.key,
    this.service,
    this.margin = const EdgeInsets.only(top: 12),
  });

  final ServerCaptureService? service;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: LiveRelay.adminChanges,
      builder: (context, isAdmin, _) {
        if (!isAdmin) return const SizedBox.shrink();
        return Padding(
          padding: margin,
          child: _ServerCaptureCardBody(
            service: service ?? ServerCaptureService.instance,
          ),
        );
      },
    );
  }
}

class _ServerCaptureCardBody extends StatefulWidget {
  const _ServerCaptureCardBody({required this.service});

  final ServerCaptureService service;

  @override
  State<_ServerCaptureCardBody> createState() => _ServerCaptureCardBodyState();
}

class _ServerCaptureCardBodyState extends State<_ServerCaptureCardBody>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final life = WidgetsBinding.instance.lifecycleState;
    widget.service.setForeground(
      life == null || life == AppLifecycleState.resumed,
    );
    widget.service.attachCard();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final api = AppStateScope.maybeOf(context)?.api;
      if (api != null) widget.service.setClient(api.httpClient);
      unawaited(widget.service.refreshStatus(silent: true));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final api = AppStateScope.maybeOf(context)?.api;
    if (api != null) widget.service.setClient(api.httpClient);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.service.setForeground(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.service.detachCard();
    super.dispose();
  }

  Future<void> _confirmAndStop(ServerCaptureStatus status) async {
    final isVideo = status.isVideo;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        key: const ValueKey('server-capture-stop-dialog'),
        title: Text(isVideo ? '서버 녹화를 끝낼까요?' : '서버 녹음을 끝낼까요?'),
        content: Text(
          isVideo
              ? '지금까지 녹화한 영상을 마무리해 보관함으로 받아요.'
              : '지금까지 녹음한 파일을 마무리해 보관함으로 받아요.',
        ),
        actions: [
          TextButton(
            key: const ValueKey('server-capture-stop-cancel'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('계속 진행'),
          ),
          FilledButton(
            key: const ValueKey('server-capture-stop-confirm'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('끝내기'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      unawaited(HapticFeedback.selectionClick());
      unawaited(widget.service.stop());
    }
  }

  void _openLibrary() {
    final uri = widget.service.savedUri ?? '';
    if (uri.isNotEmpty) {
      LibraryShortcut218.showSaved(uri);
    }
    final openTab = openSavedLibraryTab222;
    if (openTab != null) {
      openTab();
      final nav = Navigator.of(context);
      if (nav.canPop()) nav.popUntil((route) => route.isFirst);
    } else {
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(
              body: SafeArea(child: LibraryScreen()),
            ),
          ),
        ),
      );
    }
  }

  Widget _responsivePair(Widget first, Widget second) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final em = MediaQuery.textScalerOf(context).scale(14);
        final stack = constraints.maxWidth < 120 + 15 * em;
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              first,
              const SizedBox(height: 8),
              second,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: first),
            const SizedBox(width: 8),
            Expanded(child: second),
          ],
        );
      },
    );
  }

  Widget _startButtons({required bool enabled}) {
    final audioBtn = OutlinedButton.icon(
      key: const ValueKey('server-capture-start-audio'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      ),
      onPressed: enabled
          ? () {
              unawaited(HapticFeedback.selectionClick());
              unawaited(widget.service.start('audio'));
            }
          : null,
      icon: const Icon(Icons.graphic_eq_rounded, size: 18),
      label: const Text('서버 녹음 시작', softWrap: true),
    );
    final videoBtn = OutlinedButton.icon(
      key: const ValueKey('server-capture-start-video'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      ),
      onPressed: enabled
          ? () {
              unawaited(HapticFeedback.selectionClick());
              unawaited(widget.service.start('video'));
            }
          : null,
      icon: const Icon(Icons.videocam_outlined, size: 18),
      label: const Text('서버 녹화 시작', softWrap: true),
    );
    return _responsivePair(audioBtn, videoBtn);
  }

  Widget _downloadSection(LogosColors c) {
    final dl = widget.service.downloadState;
    if (dl == ServerCaptureDownloadState.idle) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        key: const ValueKey('server-capture-download-box'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: c.accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (dl == ServerCaptureDownloadState.downloading)
              Row(
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '보관함으로 받는 중…',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                  ),
                ],
              ),
            if (dl == ServerCaptureDownloadState.saved) ...[
              Text(
                '보관함에 받아 뒀어요',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.ink,
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('server-capture-open-library'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: _openLibrary,
                  icon: const Icon(Icons.video_library_outlined, size: 18),
                  label: const Text('보관함 열기'),
                ),
              ),
            ],
            if (dl == ServerCaptureDownloadState.failed) ...[
              Text(
                '보관함에 받지 못했어요',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('server-capture-retry-download'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => unawaited(widget.service.retryDownload()),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('다시 받기'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return AnimatedBuilder(
      animation: widget.service,
      builder: (context, _) {
        final status = widget.service.status;
        final busy = widget.service.busy;
        final clock = ServerCaptureService.formatDuration(
          widget.service.elapsed,
        );
        final isVideo = status.isVideo;

        return SanctuaryCard(
          key: const ValueKey('server-capture-card'),
          tone: SanctuaryCardTone.tonal,
          borderColor: status.state == ServerCaptureState.recording
              ? c.softAccentBorder
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.cloud_done_outlined,
                    size: 18,
                    color: status.isActive ? c.accent : c.secondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '서버 녹음·녹화',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: c.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              switch (status.state) {
                ServerCaptureState.idle => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '폰을 꺼도 서버에서 계속 저장해요',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: c.secondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _startButtons(enabled: !busy),
                    ],
                  ),
                ServerCaptureState.requested => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: c.accent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                isVideo ? '서버 녹화 준비 중' : '서버 녹음 준비 중',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: c.ink,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _startButtons(enabled: false),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const ValueKey('server-capture-stop-btn'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: (busy || status.stopRequested)
                            ? null
                            : () => unawaited(_confirmAndStop(status)),
                        icon: const Icon(Icons.stop_rounded, size: 18),
                        label: Text(
                          status.stopRequested
                              ? '중지 요청 중…'
                              : (isVideo ? '서버 녹화 끝' : '서버 녹음 끝'),
                        ),
                      ),
                    ],
                  ),
                ServerCaptureState.recording => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: c.liveDot,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${isVideo ? '녹화 중' : '녹음 중'} · $clock',
                              key: const ValueKey('server-capture-recording-clock'),
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: c.ink,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '방송이 끝나면 3분 뒤 자동으로 멈춰요 · 최대 4시간',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: c.secondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        key: const ValueKey('server-capture-stop-btn'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: (busy || status.stopRequested)
                            ? null
                            : () => unawaited(_confirmAndStop(status)),
                        icon: const Icon(Icons.stop_rounded, size: 18),
                        label: Text(
                          status.stopRequested
                              ? '중지 요청 중…'
                              : (isVideo ? '서버 녹화 끝' : '서버 녹음 끝'),
                        ),
                      ),
                    ],
                  ),
                ServerCaptureState.uploading => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          '파일 올리는 중',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      LinearProgressIndicator(
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ],
                  ),
                ServerCaptureState.done => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          '✓ 저장 완료 · $clock',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: c.ink,
                          ),
                        ),
                      ),
                      _downloadSection(c),
                      const SizedBox(height: 12),
                      _startButtons(enabled: !busy),
                    ],
                  ),
                ServerCaptureState.error => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          isVideo ? '녹화하지 못했어요' : '녹음하지 못했어요',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: c.accent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        sanitizeServerCaptureError(
                          status.err,
                          kind: status.kind,
                          hasPartialKey: status.key != null,
                        ),
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: c.secondary,
                        ),
                      ),
                      if (status.key != null) _downloadSection(c),
                      const SizedBox(height: 12),
                      _responsivePair(
                        FilledButton.tonalIcon(
                          key: const ValueKey('server-capture-retry'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: busy
                              ? null
                              : () {
                                  unawaited(HapticFeedback.selectionClick());
                                  unawaited(widget.service.start(status.kind));
                                },
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('다시 시도', softWrap: true),
                        ),
                        OutlinedButton.icon(
                          key: ValueKey(
                            isVideo
                                ? 'server-capture-start-audio'
                                : 'server-capture-start-video',
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: busy
                              ? null
                              : () {
                                  unawaited(HapticFeedback.selectionClick());
                                  unawaited(
                                    widget.service.start(
                                      isVideo ? 'audio' : 'video',
                                    ),
                                  );
                                },
                          icon: Icon(
                            isVideo
                                ? Icons.graphic_eq_rounded
                                : Icons.videocam_outlined,
                            size: 18,
                          ),
                          label: Text(
                            isVideo ? '서버 녹음 시작' : '서버 녹화 시작',
                            softWrap: true,
                          ),
                        ),
                      ),
                    ],
                  ),
              },
              if (widget.service.localError != null) ...[
                const SizedBox(height: 8),
                Text(
                  widget.service.localError!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.accent,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
