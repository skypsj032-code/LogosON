import 'package:material_ui/material_ui.dart';

import '../theme/logos_tokens.dart';

class LogosBrandMark extends StatelessWidget {
  const LogosBrandMark({super.key, this.size = 38});

  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _LogosBrandMarkPainter(
          primary: c.primaryFill,
          accentHighlight: c.brand,
          ivory: const Color(0xFFFFFDF9),
        ),
      ),
    );
  }
}

class _LogosBrandMarkPainter extends CustomPainter {
  const _LogosBrandMarkPainter({
    required this.primary,
    required this.accentHighlight,
    required this.ivory,
  });

  final Color primary;
  final Color accentHighlight;
  final Color ivory;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final rect = Offset.zero & Size(side, side);
    final radius = Radius.circular(side * 0.25);

    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [primary, accentHighlight],
      ).createShader(rect);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), bgPaint);

    final insetRect = rect.deflate(side * 0.04);
    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = side * 0.025;
    canvas.drawRRect(
      RRect.fromRectAndRadius(insetRect, Radius.circular(side * 0.22)),
      borderPaint,
    );

    final cx = side / 2;
    final cy = side / 2;
    final boxW = side * 0.56;
    final boxH = boxW * 0.84;
    final boxRect = Rect.fromCenter(
      center: Offset(cx, cy + side * 0.02),
      width: boxW,
      height: boxH,
    );

    final notchRect = Rect.fromCenter(
      center: Offset(cx, boxRect.top - side * 0.065),
      width: boxW * 0.44,
      height: side * 0.048,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(notchRect, Radius.circular(side * 0.024)),
      Paint()..color = ivory.withValues(alpha: 0.85),
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(boxRect, Radius.circular(side * 0.11)),
      Paint()..color = ivory,
    );

    final triH = boxH * 0.48;
    final triW = triH * 0.88;
    final playPath = Path()
      ..moveTo(cx - triW * 0.34, boxRect.center.dy - triH * 0.5)
      ..lineTo(cx - triW * 0.34, boxRect.center.dy + triH * 0.5)
      ..lineTo(cx + triW * 0.62, boxRect.center.dy)
      ..close();
    canvas.drawPath(playPath, Paint()..color = primary);
  }

  @override
  bool shouldRepaint(covariant _LogosBrandMarkPainter oldDelegate) {
    return primary != oldDelegate.primary ||
        accentHighlight != oldDelegate.accentHighlight ||
        ivory != oldDelegate.ivory;
  }
}

class LogosWordmark extends StatelessWidget {
  const LogosWordmark({
    super.key,
    this.subtitle = '연세중앙교회',
    this.title = '로고스온',
  });

  final String subtitle;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const LogosBrandMark(size: 38),
        const SizedBox(width: 11),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.guideOnCanvas,
                  letterSpacing: -0.1,
                ),
              ),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 19,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: c.ink,
                  letterSpacing: -0.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
