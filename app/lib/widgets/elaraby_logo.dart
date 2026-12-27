import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/elaraby_theme.dart';

/// Geometric 8-pointed star emblem for ELARABY VPN.
///
/// Rendered with a lightweight [CustomPainter] using the brand palette
/// (`#2563EB` primary with `#38BDF8` highlight) so it stays crisp across
/// headers, About cards, and `showLicensePage`.
class ElarabyLogo extends StatelessWidget {
  const ElarabyLogo({super.key, this.size = 40, this.showGlow = false});

  final double size;
  final bool showGlow;

  static const Color _highlightColor = Color(0xFF38BDF8);
  static const Color _coreColor = Color(0xFFE0F2FE);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = theme.extension<ElarabyVisualTokens>();
    final primary = tokens?.accent ?? ElarabyTheme.accentColor;
    final innerColor = theme.colorScheme.surface;

    final Widget emblem = RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _ElarabyLogoPainter(
          primaryColor: primary,
          highlightColor: _highlightColor,
          innerColor: innerColor,
          coreColor: _coreColor,
        ),
      ),
    );

    if (!showGlow) {
      return SizedBox.square(dimension: size, child: emblem);
    }

    final shadows = tokens != null
        ? tokens.glowFor(primary, intensity: 0.7)
        : <BoxShadow>[
            BoxShadow(
              color: primary.withAlpha(70),
              blurRadius: 16,
              spreadRadius: 1,
            ),
          ];

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: shadows),
      child: emblem,
    );
  }
}

class _ElarabyLogoPainter extends CustomPainter {
  const _ElarabyLogoPainter({
    required this.primaryColor,
    required this.highlightColor,
    required this.innerColor,
    required this.coreColor,
  });

  final Color primaryColor;
  final Color highlightColor;
  final Color innerColor;
  final Color coreColor;

  @override
  void paint(Canvas canvas, Size size) {
    final dimension = math.min(size.width, size.height);
    if (dimension <= 0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = dimension * 0.46;

    // Two overlapping rotated squares form the classic 8-pointed geometric star.
    final squareA = _regularPolygonPath(
      center: center,
      radius: outerRadius,
      sides: 4,
      rotationRadians: 0,
    );
    final squareB = _regularPolygonPath(
      center: center,
      radius: outerRadius,
      sides: 4,
      rotationRadians: math.pi / 4,
    );
    final starPath = Path.combine(PathOperation.union, squareA, squareB);

    final bounds = Rect.fromCircle(center: center, radius: outerRadius);
    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[highlightColor, primaryColor],
      ).createShader(bounds);

    canvas.drawPath(starPath, fillPaint);

    final outlinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, dimension * 0.032)
      ..strokeJoin = StrokeJoin.round
      ..color = highlightColor.withAlpha(180);

    canvas.drawPath(starPath, outlinePaint);

    // Inner octagon cutout creates depth and keeps the emblem sharp at small sizes.
    final innerOctagon = _regularPolygonPath(
      center: center,
      radius: outerRadius * 0.52,
      sides: 8,
      rotationRadians: math.pi / 8,
    );
    final innerFillPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = innerColor.withAlpha(230);
    canvas.drawPath(innerOctagon, innerFillPaint);

    final innerStrokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, dimension * 0.025)
      ..color = highlightColor.withAlpha(150);
    canvas.drawPath(innerOctagon, innerStrokePaint);

    // Center diamond node.
    final coreDiamond = _regularPolygonPath(
      center: center,
      radius: outerRadius * 0.21,
      sides: 4,
      rotationRadians: 0,
    );
    final corePaint = Paint()
      ..style = PaintingStyle.fill
      ..color = coreColor;
    canvas.drawPath(coreDiamond, corePaint);
  }

  Path _regularPolygonPath({
    required Offset center,
    required double radius,
    required int sides,
    required double rotationRadians,
  }) {
    final path = Path();
    for (var i = 0; i < sides; i++) {
      final angle = rotationRadians + (2 * math.pi * i / sides);
      final dx = center.dx + radius * math.cos(angle);
      final dy = center.dy + radius * math.sin(angle);
      if (i == 0) {
        path.moveTo(dx, dy);
      } else {
        path.lineTo(dx, dy);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(covariant _ElarabyLogoPainter oldDelegate) {
    return oldDelegate.primaryColor != primaryColor ||
        oldDelegate.highlightColor != highlightColor ||
        oldDelegate.innerColor != innerColor ||
        oldDelegate.coreColor != coreColor;
  }
}
