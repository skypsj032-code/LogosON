import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../theme/logos_tokens.dart';
import '../services/audio_preferences_209.dart';
import '../services/bug_report_service.dart';
import '../screens/phone_features.dart';
import 'video_preview_overlay.dart';

class SanctuaryCard extends StatelessWidget {
  const SanctuaryCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.backgroundColor,
    this.borderColor,
    this.radius = LogosGeometry.cardRadius,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(
        color: borderColor ?? c.cardBorder,
        width: LogosGeometry.cardStroke,
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor ?? c.surface,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : InkWell(
                onTap: onTap,
                child: Padding(padding: padding, child: child),
              ),
      ),
    );
  }
}

class SanctuaryHeader extends StatelessWidget {
  const SanctuaryHeader({
    super.key,
    required this.title,
    this.onBack,
    this.trailing,
  });

  final String title;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    // 5.26.208: remember the visible screen title for anonymous bug reports.
    final ownerTab = ScreenTabScope.of(context);
    if ((ownerTab == null || ownerTab == CurrentScreenTracker.activeTab) &&
        (ModalRoute.of(context)?.isCurrent ?? true)) {
      CurrentScreenTracker.set(title);
    }
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.separator, width: 1)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 54,
          child: Row(
            children: [
              if (onBack != null)
                IconButton(
                  onPressed: onBack,
                  tooltip: '뒤로',
                  icon: Icon(Icons.arrow_back_ios_new_rounded, size: 19, color: c.ink),
                )
              else
                const SizedBox(width: 16),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: c.ink,
                    letterSpacing: -0.25,
                  ),
                ),
              ),
              if (trailing != null) ...[
                trailing!,
                const SizedBox(width: 8),
              ] else
                const SizedBox(width: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class SanctuarySectionHeader extends StatelessWidget {
  const SanctuarySectionHeader({
    super.key,
    required this.title,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Padding(
      padding: EdgeInsets.only(top: compact ? 8 : 14, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 13.5 : 16,
                fontWeight: FontWeight.w700,
                color: compact ? c.guideOnCanvas : c.ink,
                letterSpacing: -0.2,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            InkWell(
              onTap: onAction,
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        actionLabel!,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.accent,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 17, color: c.accent),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class SanctuarySegmentOption<T> {
  const SanctuarySegmentOption({
    required this.value,
    required this.label,
  });

  final T value;
  final String label;
}

class SanctuarySegmentBar<T> extends StatelessWidget {
  const SanctuarySegmentBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<SanctuarySegmentOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Container(
      height: 48,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.surfaceMuted,
        borderRadius: BorderRadius.circular(LogosGeometry.buttonRadius),
        border: Border.all(color: c.cardBorder, width: 1),
      ),
      child: Row(
        children: options.map((opt) {
          final isSelected = opt.value == selected;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(opt.value),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: isSelected ? c.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(LogosGeometry.buttonRadius - 3),
                  border: isSelected ? Border.all(color: c.cardBorder, width: 0.8) : null,
                ),
                child: Text(
                  opt.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? c.ink : c.secondary,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class SanctuaryIconTile extends StatelessWidget {
  const SanctuaryIconTile({
    super.key,
    required this.icon,
    this.size = 36,
    this.backgroundColor,
    this.iconColor,
  });

  final IconData icon;
  final double size;
  final Color? backgroundColor;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor ?? c.iconTileBg,
        borderRadius: BorderRadius.circular(LogosGeometry.iconTileRadius),
      ),
      child: Icon(
        icon,
        size: size * 0.52,
        color: iconColor ?? c.iconTileInk,
      ),
    );
  }
}

class SanctuaryMenuRow extends StatelessWidget {
  const SanctuaryMenuRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              SanctuaryIconTile(icon: icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: c.secondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else if (onTap != null)
                Icon(Icons.chevron_right_rounded, size: 21, color: c.tertiary),
            ],
          ),
        ),
      ),
    );
  }
}

class SanctuaryMenuGroup extends StatelessWidget {
  const SanctuaryMenuGroup({
    super.key,
    required this.children,
  });

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      items.add(children[i]);
      if (i < children.length - 1) {
        items.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: 62,
            endIndent: 14,
            color: c.separator,
          ),
        );
      }
    }
    return SanctuaryCard(
      padding: EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: items,
      ),
    );
  }
}

class SanctuaryStatusBadge extends StatelessWidget {
  const SanctuaryStatusBadge({
    super.key,
    required this.label,
    this.highlighted = false,
    this.showDot = false,
    this.dotColor,
  });

  final String label;
  final bool highlighted;
  final bool showDot;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: highlighted ? c.softRed : c.surfaceMuted,
        borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
        border: Border.all(
          color: highlighted ? c.softAccentBorder : c.cardBorder,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: dotColor ?? (highlighted ? c.liveDot : c.tertiary),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: highlighted ? c.accent : c.secondary,
            ),
          ),
        ],
      ),
    );
  }
}

class SanctuaryFilterChip extends StatelessWidget {
  const SanctuaryFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Material(
      color: selected ? c.softRed : c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
        side: BorderSide(
          color: selected ? c.accent.withValues(alpha: 0.45) : c.cardBorder,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.accent : c.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class VideoPosterCard extends StatelessWidget {
  const VideoPosterCard({
    super.key,
    required this.video,
    required this.onPlay,
    this.onListen,
    this.onDownloadVideo,
    this.onDownloadAudio,
    this.onAddToPlaylist,
    this.resume,
    this.compact = false,
    this.slimActions = true,
  });

  final VideoItem video;
  final VoidCallback onPlay;
  final VoidCallback? onListen;
  final VoidCallback? onDownloadVideo;
  final VoidCallback? onDownloadAudio;
  final VoidCallback? onAddToPlaylist;
  final ResumeRecord? resume;
  final bool compact;

  /// 5.26.199: 예배 다시보기 uses a slim row of icon-only buttons
  /// (듣기 모드 · 재생목록에 추가 · 저장) instead of large text pills.
  final bool slimActions;

  Widget _slimIcon(
    LogosColors c, {
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool onDark = true,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(
        foregroundColor: onDark ? Colors.white : c.ink,
        backgroundColor: onDark
            ? Colors.black.withValues(alpha: 0.52)
            : c.surfaceMuted,
        minimumSize: const Size(44, 44),
        fixedSize: const Size(44, 44),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: const CircleBorder(),
      ),
    );
  }

  Widget _tonePill(
    LogosColors c, {
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return FilledButton.tonalIcon(
      key: key,
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: c.surfaceMuted,
        foregroundColor: c.ink,
        minimumSize: const Size(0, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: const StadiumBorder(),
        elevation: 0,
        textStyle: const TextStyle(
          fontFamily: 'Pretendard',
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Future<void> _showCardSaveSheet(BuildContext context) async {
    final c = context.logos;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('card-save-sheet'),
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const LogosSheetDragHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Text(
                  '저장',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                ),
              ),
              ListTile(
                key: const ValueKey('card-save-video'),
                minTileHeight: 48,
                leading: const Icon(Icons.download_rounded),
                title: const Text('영상 받기'),
                onTap: () {
                  Navigator.pop(sheet);
                  if (onDownloadVideo != null) {
                    onDownloadVideo!();
                  } else {
                    queueDirectDownload(context, video, audio: false);
                  }
                },
              ),
              if (onAddToPlaylist != null)
                ListTile(
                  key: const ValueKey('card-save-playlist'),
                  minTileHeight: 48,
                  leading: const Icon(Icons.playlist_add_rounded),
                  title: const Text('재생목록에 추가'),
                  onTap: () {
                    Navigator.pop(sheet);
                    onAddToPlaylist!();
                  },
                ),
              ListTile(
                key: const ValueKey('card-save-audio'),
                minTileHeight: 48,
                leading: const Icon(Icons.audiotrack_rounded),
                title: const Text('음성 받기'),
                onTap: () {
                  Navigator.pop(sheet);
                  if (onDownloadAudio != null) {
                    onDownloadAudio!();
                  } else {
                    queueDirectDownload(context, video, audio: true);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final hasThumb = video.thumbnail.isNotEmpty;
    final resumePos = resume != null && resume!.positionMs > 1000 ? resume : null;

    // 5.26.206: overlay title, metadata, resume badge and action icons directly
    // on the 16:9 thumbnail (or fallback gradient) so there is zero whitespace
    // below the poster image.
    final Widget background = hasThumb
        ? Image.network(
            video.thumbnail,
            width: double.infinity,
            height: double.infinity,
            cacheWidth: 640,
            fit: BoxFit.cover,
            frameBuilder: (context, image, frame, _) =>
                frame == null ? ColoredBox(color: c.posterFallbackStart) : image,
            errorBuilder: (_, _, _) => Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [c.posterFallbackStart, c.overlay],
                ),
              ),
            ),
          )
        : Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [c.posterFallbackStart, c.overlay],
              ),
            ),
          );

    return LongPressVideoPreview(
      source: PreviewSource.video(
        title: video.title,
        url: video.url,
        thumbnail: video.thumbnail,
      ),
      child: SanctuaryCard(
        padding: EdgeInsets.zero,
        onTap: onPlay,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(LogosGeometry.cardRadius - 1),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: InlinePreviewSlot(
              source: PreviewSource.video(
                title: video.title,
                url: video.url,
                thumbnail: video.thumbnail,
              ),
              child: Stack(
                key: const ValueKey('card-overlay-stack'),
                fit: StackFit.expand,
                children: [
                  background,
                  // Bottom dark gradient scrim for crisp text & icon legibility.
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.35, 0.7, 1.0],
                        colors: [
                          Colors.black.withValues(alpha: 0.12),
                          Colors.black.withValues(alpha: 0.18),
                          Colors.black.withValues(alpha: 0.68),
                          Colors.black.withValues(alpha: 0.88),
                        ],
                      ),
                    ),
                  ),
                  // 5.26.209: 완청 배지 (90% 이상 시청 완료).
                  if (resumePos == null && AudioPreferences209.instance.isCompleted(video.resumeKey))
                    Positioned(
                      left: 12,
                      top: 10,
                      child: Container(
                        key: const ValueKey('card-completed-badge'),
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.68),
                          borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
                        ),
                        child: const Text(
                          '완청',
                          style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  if (resumePos != null)
                    Positioned(
                      left: 12,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.68),
                          borderRadius:
                              BorderRadius.circular(LogosGeometry.pillRadius),
                        ),
                        child: Text(
                          '이어보기 ${formatDurationMs(resumePos.positionMs)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: resumePos != null && resumePos.durationMs > 0 ? 10 : 8,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    video.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: compact ? 14 : 15,
                                      fontWeight: FontWeight.w700,
                                      height: 1.3,
                                      color: Colors.white,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  if (video.date.isNotEmpty ||
                                      video.category.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      [
                                        if (video.date.isNotEmpty) video.date,
                                        if (video.category.isNotEmpty)
                                          video.category,
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white
                                            .withValues(alpha: 0.85),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (slimActions &&
                                (onListen != null ||
                                    onAddToPlaylist != null)) ...[
                              const SizedBox(width: 6),
                              Row(
                                key: const ValueKey('card-slim-actions'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (onListen != null)
                                    _slimIcon(
                                      c,
                                      key: const ValueKey('card-listen-button'),
                                      icon: Icons.headphones_rounded,
                                      tooltip: '듣기 모드',
                                      onPressed: onListen!,
                                    ),
                                  if (onAddToPlaylist != null) ...[
                                    if (onListen != null)
                                      const SizedBox(width: 4),
                                    _slimIcon(
                                      c,
                                      key:
                                          const ValueKey('card-playlist-button'),
                                      icon: Icons.playlist_add_rounded,
                                      tooltip: '재생목록에 추가',
                                      onPressed: onAddToPlaylist!,
                                    ),
                                  ],
                                  const SizedBox(width: 4),
                                  _slimIcon(
                                    c,
                                    key: const ValueKey('card-save-button'),
                                    icon: Icons.download_rounded,
                                    tooltip: '저장',
                                    onPressed: () =>
                                        _showCardSaveSheet(context),
                                  ),
                                ],
                              ),
                            ] else if (!slimActions && onListen != null) ...[
                              const SizedBox(width: 6),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _tonePill(
                                    c,
                                    key: const ValueKey('card-listen-button'),
                                    icon: Icons.headphones_rounded,
                                    label: '듣기 모드',
                                    onPressed: onListen!,
                                  ),
                                  const SizedBox(width: 6),
                                  _tonePill(
                                    c,
                                    key: const ValueKey('card-save-button'),
                                    icon: Icons.download_rounded,
                                    label: '저장',
                                    onPressed: () =>
                                        _showCardSaveSheet(context),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (resumePos != null && resumePos.durationMs > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        key: const ValueKey('card-resume-progress'),
                        value: resumePos.progress,
                        minHeight: 3,
                        backgroundColor: Colors.black.withValues(alpha: 0.35),
                        valueColor: AlwaysStoppedAnimation<Color>(c.liveDot),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String formatDurationMs(int ms) {
  final clamped = ms < 0 ? 0 : ms;
  final totalSec = clamped ~/ 1000;
  final hours = totalSec ~/ 3600;
  final minutes = (totalSec % 3600) ~/ 60;
  final seconds = totalSec % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:${two(minutes)}:${two(seconds)}';
  return '${two(minutes)}:${two(seconds)}';
}

/// 5.26.190: static muted placeholder block (zero continuous animation tickers).
class SanctuarySkeletonBox extends StatelessWidget {
  const SanctuarySkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 8,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Container(
      width: width ?? double.infinity,
      height: height,
      decoration: BoxDecoration(
        color: c.surfaceMuted,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// 5.26.186: skeleton shaped like [VideoPosterCard] (16:9 thumbnail + 2 title lines).
class SanctuaryVideoCardSkeleton extends StatelessWidget {
  const SanctuaryVideoCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const SanctuaryCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: SanctuarySkeletonBox(height: double.infinity, radius: 0),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SanctuarySkeletonBox(height: 14),
                SizedBox(height: 8),
                SanctuarySkeletonBox(width: 180, height: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 5.26.186: initial-loading placeholder list of [count] skeleton video cards.
class SanctuaryVideoListSkeleton extends StatelessWidget {
  const SanctuaryVideoListSkeleton({super.key, this.count = 3});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '불러오는 중',
      child: ExcludeSemantics(
        child: Column(
          key: const ValueKey('video-list-skeleton'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < count; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: SanctuaryVideoCardSkeleton(),
              ),
          ],
        ),
      ),
    );
  }
}

/// 5.26.186: KakaoTalk-friendly bookmark text.
/// `[제목] (MM:SS)` + memo line (if any) + link line (if any).
String bookmarkShareText(SermonBookmark mark) {
  final lines = <String>['[${mark.video.title}] (${formatDurationMs(mark.positionMs)})'];
  final memo = mark.memo.trim();
  if (memo.isNotEmpty) lines.add(memo);
  final url = mark.video.url.trim();
  if (url.isNotEmpty) lines.add(url);
  return lines.join('\n');
}

/// 5.26.186: 48dp `복사` action for a bookmark row.
class BookmarkCopyButton extends StatelessWidget {
  const BookmarkCopyButton({
    super.key,
    required this.bookmark,
    this.messengerContext,
  });

  final SermonBookmark bookmark;

  /// Context whose [ScaffoldMessenger] shows the confirmation (e.g. the sheet).
  final BuildContext? messengerContext;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(messengerContext ?? context);
    unawaited(HapticFeedback.selectionClick());
    await Clipboard.setData(ClipboardData(text: bookmarkShareText(bookmark)));
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('북마크 내용을 복사했어요.')));
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: ValueKey('bookmark-copy-${bookmark.id}'),
      tooltip: '북마크 복사',
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: const Icon(Icons.content_copy_rounded),
      onPressed: () => _copy(context),
    );
  }
}

/// 5.26.193: cards without a thumbnail still get an inline 16:9 preview slot
/// while their preview is active (nothing is shown otherwise).
class LogosSheetDragHandle extends StatelessWidget {
  const LogosSheetDragHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 6, bottom: 10),
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: c.separator,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

/// 5.26.206: show a floating snackbar after clearing any queued ones so rapid
/// taps never stack multiple snackbars.
void showLogosSnackBar(
  BuildContext context,
  String message, {
  SnackBarAction? action,
  Duration duration = const Duration(seconds: 3),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        action: action,
        duration: duration,
      ),
    );
}
