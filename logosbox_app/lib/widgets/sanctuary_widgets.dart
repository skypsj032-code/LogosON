import 'logos_motion.dart';
import 'tab_swipe_navigation.dart';
import 'dart:async';
import 'package:flutter/rendering.dart' show RenderOffstage;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../theme/logos_tokens.dart';
import '../services/audio_preferences_209.dart';
import '../services/bug_report_service.dart';
import '../screens/phone_features.dart';
import 'video_preview_overlay.dart';

enum SanctuaryCardTone { standard, featured, tonal }

class SanctuaryCard extends StatelessWidget {
  const SanctuaryCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.backgroundColor,
    this.borderColor,
    this.radius = LogosGeometry.cardRadius,
    this.onTap,
    this.tone = SanctuaryCardTone.standard,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;
  final SanctuaryCardTone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final bg = backgroundColor ?? c.surface;
    final sameAsCanvas = bg == c.canvas;

    final BorderSide side;
    if (borderColor != null) {
      side = BorderSide(
        color: borderColor!,
        width: tone == SanctuaryCardTone.featured ? 1.25 : LogosGeometry.cardStroke,
      );
    } else if (highContrast || sameAsCanvas) {
      side = BorderSide(
        color: c.cardBorder,
        width: highContrast ? 1.25 : LogosGeometry.cardStroke,
      );
    } else {
      side = switch (tone) {
        SanctuaryCardTone.featured => BorderSide(
            color: c.cardBorder,
            width: LogosGeometry.cardStroke,
          ),
        SanctuaryCardTone.tonal => isDark
            ? BorderSide(color: c.separator.withValues(alpha: 0.55), width: 1)
            : BorderSide.none,
        SanctuaryCardTone.standard => isDark
            ? BorderSide(color: c.cardBorder, width: LogosGeometry.cardStroke)
            : BorderSide(color: c.separator.withValues(alpha: 0.7), width: 1),
      };
    }

    final List<BoxShadow> shadow;
    if (isDark || highContrast) {
      shadow = const [];
    } else {
      shadow = switch (tone) {
        SanctuaryCardTone.featured => [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.065),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        SanctuaryCardTone.tonal => [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.025),
              blurRadius: 6,
              offset: const Offset(0, 1),
            ),
          ],
        SanctuaryCardTone.standard => [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
      };
    }

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: side,
    );

    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadow,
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
    return onTap == null ? card : PressSquash(child: card);
  }
}

class SanctuaryHeader extends StatelessWidget {
  const SanctuaryHeader({
    super.key,
    required this.title,
    this.onBack,
    this.trailing,
    this.collapsible = false,
    this.onTitleTap,
    this.titleKey,
  });

  final String title;
  final VoidCallback? onBack;
  final Widget? trailing;

  /// Hidden title tap (no ripple, no focus, no semantics action).
  final VoidCallback? onTitleTap;
  final Key? titleKey;

  /// 5.26.218: shrinks the title slightly as the list below scrolls.
  /// The header height never grows.
  final bool collapsible;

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
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
            children: [
              if (onBack != null)
                IconButton(
                  onPressed: onBack,
                  tooltip: '뒤로',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: Icon(Icons.arrow_back_ios_new_rounded, size: 19, color: c.ink),
                )
              else
                const SizedBox(width: 16),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Builder(
                    builder: (context) {
                      final t = collapsible ? HeaderCollapse.of(context) : 0.0;
                      final titleText = Text(
                        title,
                        key: titleKey,
                        maxLines: collapsible ? 2 : 1,
                        overflow: collapsible
                            ? TextOverflow.visible
                            : TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: c.ink,
                          letterSpacing: -0.25,
                        ),
                      );
                      return Transform.scale(
                        scale: 1 - 0.12 * t,
                        alignment: Alignment.centerLeft,
                        child: onTitleTap == null
                            ? titleText
                            : Align(
                                alignment: Alignment.centerLeft,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  excludeFromSemantics: true,
                                  onTap: onTitleTap,
                                  onLongPress: () {},
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                      horizontal: 2,
                                    ),
                                    child: titleText,
                                  ),
                                ),
                              ),
                      );
                    },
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
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.start,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 2,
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
                          color: c.secondary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 17, color: c.secondary),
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
      constraints: const BoxConstraints(minHeight: LogosButton.height),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.buttonFill,
        border: Border.all(color: c.buttonBorder, width: 1),
        borderRadius: BorderRadius.circular(LogosButton.radius),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
          final scroll = scale >= 1.4 || constraints.maxWidth < options.length * 76 * scale;
          Widget buildOption(SanctuarySegmentOption<T> opt) {
            final isSelected = opt.value == selected;
            final child = Semantics(
              button: true,
              selected: isSelected,
              child: GestureDetector(
                onTap: () => onChanged(opt.value),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 42),
                  alignment: Alignment.center,
                  padding: EdgeInsets.symmetric(horizontal: scroll ? 14 : 6, vertical: 6),
                  decoration: BoxDecoration(
                    color: isSelected ? c.softRed : Colors.transparent,
                    border: isSelected
                        ? Border.all(color: c.accent, width: 1)
                        : null,
                    borderRadius: BorderRadius.circular(LogosButton.radius - 3),
                  ),
                  child: Text(
                    opt.label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? c.accent : c.secondary,
                    ),
                  ),
                ),
              ),
            );
            return scroll ? child : Expanded(child: child);
          }

          if (scroll) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final opt in options) buildOption(opt),
                ],
              ),
            );
          }
          return Row(
            children: options.map(buildOption).toList(growable: false),
          );
        },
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
                      maxLines: 2,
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
                        maxLines: 2,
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
      tone: SanctuaryCardTone.tonal,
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
    this.icon,
  });

  final String label;
  final bool highlighted;
  final bool showDot;
  final Color? dotColor;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final fg = highlighted ? c.accent : c.secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: highlighted ? c.softRed : c.surfaceMuted,
        borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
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
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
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
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c.softRed : c.buttonFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LogosGeometry.pillRadius),
          side: c.buttonSide(selected: selected),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Center(
                widthFactor: 1,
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
    this.actionsOnThumbnail = false,
    this.thumbnailActionsAtBottom = false,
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
  final bool actionsOnThumbnail;
  final bool thumbnailActionsAtBottom;

  Widget _slimIcon(
    LogosColors c, {
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool onDark = true,
    bool overlay = false,
    bool prominentOverlay = false,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: overlay
          ? Container(
              width: prominentOverlay ? 40 : 32,
              height: prominentOverlay ? 40 : 32,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: prominentOverlay ? 0.88 : 0.75),
                shape: BoxShape.circle,
                border: prominentOverlay
                    ? Border.all(color: Colors.white.withValues(alpha: 0.18))
                    : null,
              ),
              child: Icon(icon, size: prominentOverlay ? 20 : 18),
            )
          : Icon(icon, size: 20),
      style: IconButton.styleFrom(
        foregroundColor: onDark ? Colors.white : c.ink,
        side: onDark ? null : c.buttonSide(),
        backgroundColor: overlay ? Colors.transparent : onDark
            ? Colors.black.withValues(alpha: 0.68)
            : c.buttonFill,
        minimumSize: Size(overlay ? 48 : 44, overlay ? 48 : 44),
        fixedSize: Size(overlay ? 48 : 44, overlay ? 48 : 44),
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
        backgroundColor: c.buttonFill,
        foregroundColor: c.ink,
        side: c.buttonSide(),
        minimumSize: const Size(0, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LogosButton.radius),
        ),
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
      useRootNavigator: true,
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
    final resumePos = resume != null && resume!.positionMs >= 10000 ? resume : null;

    // Separate thumbnail image from title/metadata/actions so baked-in thumbnail
    // text never collides with app overlays.
    final Widget background = _ThumbTarget(
      child: hasThumb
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
          ),
    );

    return _ThumbOrigin(
      thumbnail: video.thumbnail,
      child: LongPressVideoPreview(
      source: PreviewSource.video(
        title: video.title,
        url: video.url,
        thumbnail: video.thumbnail,
      ),
      child: SanctuaryCard(
        padding: EdgeInsets.zero,
        onTap: onPlay,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(LogosGeometry.cardRadius - 1),
              ),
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
                      if (actionsOnThumbnail &&
                          (onListen != null || onAddToPlaylist != null))
                        Positioned(
                          top: thumbnailActionsAtBottom ? null : 4,
                          bottom: thumbnailActionsAtBottom ? 11 : null,
                          right: thumbnailActionsAtBottom ? 8 : 4,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (onListen != null)
                                _slimIcon(c, key: const ValueKey('card-listen-button'),
                                  icon: Icons.headphones_rounded, tooltip: '듣기 모드',
                                  onPressed: onListen!, overlay: true, prominentOverlay: thumbnailActionsAtBottom),
                              if (onAddToPlaylist != null)
                                _slimIcon(c, key: const ValueKey('card-playlist-button'),
                                  icon: Icons.playlist_add_rounded, tooltip: '재생목록에 추가',
                                  onPressed: onAddToPlaylist!, overlay: true, prominentOverlay: thumbnailActionsAtBottom),
                              _slimIcon(c, key: const ValueKey('card-save-button'),
                                icon: Icons.download_rounded, tooltip: '저장',
                                onPressed: () => _showCardSaveSheet(context), overlay: true, prominentOverlay: thumbnailActionsAtBottom),
                            ],
                          ),
                        ),
                      // 5.26.209: 완청 배지 (90% 이상 시청 완료).
                      if (resumePos == null &&
                          AudioPreferences209.instance.isCompleted(video.resumeKey))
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
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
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
            Padding(
              padding: EdgeInsets.fromLTRB(
                14,
                actionsOnThumbnail ? 8 : (compact ? 10 : 12),
                10,
                actionsOnThumbnail ? 8 : (compact ? 10 : 12),
              ),
              child: Column(
                key: const ValueKey('video-card-stacked-overlay'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 14 : 14.5,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                      color: c.ink,
                    ),
                  ),
                  SizedBox(height: actionsOnThumbnail ? (thumbnailActionsAtBottom ? 4 : 2) : 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: (video.date.isNotEmpty || video.category.isNotEmpty)
                            ? Text(
                                [
                                  if (video.date.isNotEmpty) video.date,
                                  if (video.category.isNotEmpty) video.category,
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: c.secondary,
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      if (!actionsOnThumbnail && slimActions &&
                          (onListen != null || onAddToPlaylist != null)) ...[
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
                                onDark: false,
                              ),
                            if (onAddToPlaylist != null) ...[
                              if (onListen != null) const SizedBox(width: 4),
                              _slimIcon(
                                c,
                                key: const ValueKey('card-playlist-button'),
                                icon: Icons.playlist_add_rounded,
                                tooltip: '재생목록에 추가',
                                onPressed: onAddToPlaylist!,
                                onDark: false,
                              ),
                            ],
                            const SizedBox(width: 4),
                            _slimIcon(
                              c,
                              key: const ValueKey('card-save-button'),
                              icon: Icons.download_rounded,
                              tooltip: '저장',
                              onPressed: () => _showCardSaveSheet(context),
                              onDark: false,
                            ),
                          ],
                        ),
                      ] else if (!actionsOnThumbnail && !slimActions && onListen != null) ...[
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
                              onPressed: () => _showCardSaveSheet(context),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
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

/// Keeps static placeholders from overflowing a short bounded area.
class _SkeletonFit extends StatelessWidget {
  const _SkeletonFit({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedHeight) return child;
        return SingleChildScrollView(
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          child: child,
        );
      },
    );
  }
}

/// 5.26.218: static text-line skeleton for article / transcript style screens.
class SanctuaryTextSkeleton extends StatelessWidget {
  const SanctuaryTextSkeleton({super.key, this.lines = 6});
  final int lines;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '불러오는 중',
      child: _SkeletonFit(child: Padding(
        key: const ValueKey('text-skeleton'),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const SanctuarySkeletonBox(width: 200, height: 20),
            const SizedBox(height: 16),
            for (var i = 0; i < lines; i++) ...[
              SanctuarySkeletonBox(
                height: 13,
                width: i.isOdd ? 240 : double.infinity,
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      )),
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
        child: _SkeletonFit(child: Column(
          key: const ValueKey('video-list-skeleton'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < count; i++)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: SanctuaryVideoCardSkeleton(),
              ),
          ],
        )),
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


/// 5.26.218: remembers the tapped card's thumbnail for the shared transition.
class _ThumbOrigin extends StatefulWidget {
  const _ThumbOrigin({required this.thumbnail, required this.child});
  final String thumbnail;
  final Widget child;

  @override
  State<_ThumbOrigin> createState() => _ThumbOriginState();
}

class _ThumbOriginState extends State<_ThumbOrigin> {
  BuildContext? target;

  Rect? locate() {
    final t = target;
    if (!mounted || t == null || !t.mounted) return null;
    final route = ModalRoute.of(t);
    if (route != null && (!route.isActive || !route.isCurrent)) return null;
    final box = t.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final viewport = Scrollable.maybeOf(t);
    final rect = box.localToGlobal(Offset.zero) & box.size;
    if (viewport != null) {
      final vp = viewport.context.findRenderObject();
      if (vp is RenderBox && vp.attached && vp.hasSize) {
        final area = vp.localToGlobal(Offset.zero) & vp.size;
        if (!area.overlaps(rect)) return null;
      }
    }
    RenderObject? parent = box.parent;
    while (parent != null) {
      if (parent is RenderOffstage && parent.offstage) return null;
      parent = parent.parent;
    }
    return rect;
  }

  @override
  Widget build(BuildContext context) {
    return _ThumbScope(
      state: this,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          final rect = locate();
          if (rect == null) return;
          LastTap.pointer = e.pointer;
          LastTap.rect = rect;
          LastTap.thumbnail = widget.thumbnail;
          final thumb = widget.thumbnail;
          LastTap.locate = () =>
              mounted && widget.thumbnail == thumb ? locate() : null;
        },
        child: widget.child,
      ),
    );
  }
}

class _ThumbScope extends InheritedWidget {
  const _ThumbScope({required this.state, required super.child});
  final _ThumbOriginState state;

  @override
  bool updateShouldNotify(_ThumbScope oldWidget) => false;
}

class _ThumbTarget extends StatefulWidget {
  const _ThumbTarget({required this.child});
  final Widget child;

  @override
  State<_ThumbTarget> createState() => _ThumbTargetState();
}

class _ThumbTargetState extends State<_ThumbTarget> {
  _ThumbOriginState? _owner;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _owner = context.getInheritedWidgetOfExactType<_ThumbScope>()?.state;
    _owner?.target = context;
  }

  @override
  void dispose() {
    if (_owner?.target == context) _owner?.target = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
