import 'package:material_ui/material_ui.dart';

import '../theme/logos_tokens.dart';

/// 5.26.215: 3-tier minimal button system (Primary / Secondary Tonal / Tertiary Ghost / Icon).
/// - Default height 48dp (compact 44dp), minimum touch target 48dp.
/// - Radius 14dp, elevation 0, no borders, no emoji.

class LogosPrimaryButton extends StatelessWidget {
  const LogosPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.compact = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool compact;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final h = compact ? LogosButton.compactHeight : LogosButton.height;
    final style = FilledButton.styleFrom(
      backgroundColor: c.primaryFill,
      foregroundColor: Colors.white,
      elevation: 0,
      shadowColor: Colors.transparent,
      minimumSize: Size(expand ? double.infinity : 0, h),
      tapTargetSize: MaterialTapTargetSize.padded,
      padding: EdgeInsets.fromLTRB(icon != null ? 12 : 16, 10, 16, 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LogosButton.radius),
      ),
      textStyle: const TextStyle(
        fontFamily: 'Pretendard',
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    );
    final child = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (icon != null) {
      return FilledButton.icon(
        onPressed: onPressed,
        style: style,
        icon: Icon(icon, size: LogosButton.iconSize),
        label: child,
      );
    }
    return FilledButton(onPressed: onPressed, style: style, child: child);
  }
}

class LogosSecondaryButton extends StatelessWidget {
  const LogosSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.selected = false,
    this.compact = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool selected;
  final bool compact;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final h = compact ? LogosButton.compactHeight : LogosButton.height;
    final style = FilledButton.styleFrom(
      backgroundColor: selected ? c.softRed : c.buttonFill,
      disabledBackgroundColor: selected ? c.softRed : c.buttonFill,
      foregroundColor: selected ? c.accent : c.ink,
      disabledForegroundColor: (selected ? c.accent : c.ink).withValues(
        alpha: 0.38,
      ),
      side: c.buttonSide(selected: selected, disabled: onPressed == null),
      elevation: 0,
      shadowColor: Colors.transparent,
      minimumSize: Size(expand ? double.infinity : 0, h),
      tapTargetSize: MaterialTapTargetSize.padded,
      padding: EdgeInsets.fromLTRB(icon != null ? 12 : 16, 10, 16, 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LogosButton.radius),
      ),
      textStyle: const TextStyle(
        fontFamily: 'Pretendard',
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    );
    final child = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (icon != null) {
      return FilledButton.tonalIcon(
        onPressed: onPressed,
        style: style,
        icon: Icon(icon, size: LogosButton.iconSize),
        label: child,
      );
    }
    return FilledButton.tonal(onPressed: onPressed, style: style, child: child);
  }
}

class LogosGhostButton extends StatelessWidget {
  const LogosGhostButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.compact = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final h = compact ? LogosButton.compactHeight : LogosButton.height;
    final style = TextButton.styleFrom(
      foregroundColor: c.secondary,
      elevation: 0,
      shadowColor: Colors.transparent,
      minimumSize: Size(0, h),
      tapTargetSize: MaterialTapTargetSize.padded,
      padding: EdgeInsets.fromLTRB(icon != null ? 8 : 12, 8, 12, 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LogosButton.radius),
      ),
      textStyle: const TextStyle(
        fontFamily: 'Pretendard',
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
    final child = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (icon != null) {
      return TextButton.icon(
        onPressed: onPressed,
        style: style,
        icon: Icon(icon, size: LogosButton.iconSize),
        label: child,
      );
    }
    return TextButton(onPressed: onPressed, style: style, child: child);
  }
}

class LogosIconButton extends StatelessWidget {
  const LogosIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.tonal = false,
    this.selected = false,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool tonal;
  final bool selected;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      constraints: const BoxConstraints(
        minWidth: LogosButton.compactHeight,
        minHeight: LogosButton.compactHeight,
      ),
      style: IconButton.styleFrom(
        backgroundColor: selected
            ? c.softRed
            : (tonal ? c.buttonFill : Colors.transparent),
        foregroundColor: color ?? (selected ? c.accent : c.secondary),
        side: (selected || tonal)
            ? c.buttonSide(selected: selected, disabled: onPressed == null)
            : null,
        shape: const CircleBorder(),
      ),
      icon: Icon(icon, size: 20),
    );
  }
}
