import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/elaraby_theme.dart';

/// Returns `true` only during the New Year celebration window
/// (December 30 through January 3, inclusive, local calendar date).
bool isNewYearCelebrationWindow(DateTime now) {
  return (now.month == DateTime.december && now.day >= 30) ||
      (now.month == DateTime.january && now.day <= 3);
}

/// Calm, text-free New Year celebration sparkle burst around the connect button
/// using ELARABY VPN's geometric 8-pointed star motif.
///
/// Behavior:
/// - Activates automatically only when [active] is `true` AND the current date
///   falls within [isNewYearCelebrationWindow] (Dec 30 – Jan 3).
/// - Plays a single gentle radial burst (~2.4s) when transitioning to connected
///   and fades out cleanly, respecting `MediaQuery.disableAnimations`.
/// - Zero layout impact, zero pointer interception, and zero text.
class NewYearSparkleRing extends StatefulWidget {
  const NewYearSparkleRing({
    super.key,
    required this.active,
    required this.child,
    this.clock,
    this.duration = const Duration(milliseconds: 2400),
  });

  static const Key painterKey = Key('new_year_sparkle_painter');

  final bool active;
  final Widget child;
  final DateTime Function()? clock;
  final Duration duration;

  @override
  State<NewYearSparkleRing> createState() => _NewYearSparkleRingState();
}

class _NewYearSparkleRingState extends State<NewYearSparkleRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _hasEvaluatedInitialBurst = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..addStatusListener(_handleAnimationStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasEvaluatedInitialBurst) {
      _hasEvaluatedInitialBurst = true;
      if (widget.active && _shouldTriggerNow()) {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void didUpdateWidget(covariant NewYearSparkleRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }

    if (!oldWidget.active && widget.active) {
      if (_shouldTriggerNow()) {
        _controller.forward(from: 0);
      }
    } else if (oldWidget.active && !widget.active) {
      if (_controller.isAnimating || _controller.value > 0) {
        _controller.stop();
        _controller.reset();
        setState(() {});
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleAnimationStatus);
    _controller.dispose();
    super.dispose();
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      _controller.reset();
      setState(() {});
    }
  }

  bool _shouldTriggerNow() {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return false;
    }
    final now = (widget.clock ?? DateTime.now)();
    return isNewYearCelebrationWindow(now);
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final showBurst =
        !disableAnimations &&
        widget.active &&
        (_controller.isAnimating || _controller.value > 0);

    if (!showBurst) {
      return widget.child;
    }

    final tokens = ElarabyVisualTokens.of(context);

    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (BuildContext context, Widget? _) {
                  return CustomPaint(
                    key: NewYearSparkleRing.painterKey,
                    painter: _NewYearSparklePainter(
                      progress: _controller.value,
                      isDark: tokens.isDark,
                      connectedAccent: tokens.connectedAccent,
                      brandAccent: tokens.accent,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _SparkleSpec {
  const _SparkleSpec({
    required this.angleDeg,
    required this.travelDistance,
    required this.size,
    required this.delay,
    required this.isEightPointStar,
    required this.colorSlot,
    required this.rotationDelta,
  });

  final double angleDeg;
  final double travelDistance;
  final double size;
  final double delay;
  final bool isEightPointStar;
  final int colorSlot;
  final double rotationDelta;
}

class _NewYearSparklePainter extends CustomPainter {
  const _NewYearSparklePainter({
    required this.progress,
    required this.isDark,
    required this.connectedAccent,
    required this.brandAccent,
  });

  final double progress;
  final bool isDark;
  final Color connectedAccent;
  final Color brandAccent;

  // Distributed along the left and right arcs (away from -90° timer and +90°
  // profile card) so no star or sparkle ever overlaps surrounding UI.
  static const List<_SparkleSpec> _specs = <_SparkleSpec>[
    // Right arc: 3 geometric 8-point ELARABY stars + 3 fine 4-point glints.
    _SparkleSpec(
      angleDeg: -42,
      travelDistance: 22,
      size: 16.0,
      delay: 0.00,
      isEightPointStar: true,
      colorSlot: 0,
      rotationDelta: 0.32,
    ),
    _SparkleSpec(
      angleDeg: -21,
      travelDistance: 17,
      size: 9.0,
      delay: 0.07,
      isEightPointStar: false,
      colorSlot: 2,
      rotationDelta: 0.0,
    ),
    _SparkleSpec(
      angleDeg: 0,
      travelDistance: 24,
      size: 17.0,
      delay: 0.03,
      isEightPointStar: true,
      colorSlot: 1,
      rotationDelta: -0.28,
    ),
    _SparkleSpec(
      angleDeg: 21,
      travelDistance: 18,
      size: 9.5,
      delay: 0.09,
      isEightPointStar: false,
      colorSlot: 0,
      rotationDelta: 0.0,
    ),
    _SparkleSpec(
      angleDeg: 42,
      travelDistance: 22,
      size: 15.5,
      delay: 0.05,
      isEightPointStar: true,
      colorSlot: 2,
      rotationDelta: 0.30,
    ),
    _SparkleSpec(
      angleDeg: -52,
      travelDistance: 14,
      size: 7.5,
      delay: 0.11,
      isEightPointStar: false,
      colorSlot: 1,
      rotationDelta: 0.0,
    ),
    // Left arc: 3 geometric 8-point ELARABY stars + 3 fine 4-point glints.
    _SparkleSpec(
      angleDeg: 138,
      travelDistance: 22,
      size: 15.5,
      delay: 0.02,
      isEightPointStar: true,
      colorSlot: 0,
      rotationDelta: -0.32,
    ),
    _SparkleSpec(
      angleDeg: 159,
      travelDistance: 18,
      size: 9.5,
      delay: 0.08,
      isEightPointStar: false,
      colorSlot: 1,
      rotationDelta: 0.0,
    ),
    _SparkleSpec(
      angleDeg: 180,
      travelDistance: 24,
      size: 17.0,
      delay: 0.04,
      isEightPointStar: true,
      colorSlot: 1,
      rotationDelta: 0.28,
    ),
    _SparkleSpec(
      angleDeg: 201,
      travelDistance: 17,
      size: 9.0,
      delay: 0.10,
      isEightPointStar: false,
      colorSlot: 0,
      rotationDelta: 0.0,
    ),
    _SparkleSpec(
      angleDeg: 222,
      travelDistance: 22,
      size: 16.0,
      delay: 0.01,
      isEightPointStar: true,
      colorSlot: 2,
      rotationDelta: -0.30,
    ),
    _SparkleSpec(
      angleDeg: 128,
      travelDistance: 14,
      size: 7.5,
      delay: 0.12,
      isEightPointStar: false,
      colorSlot: 2,
      rotationDelta: 0.0,
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;

    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = math.min(size.width, size.height) / 2;

    final palette = isDark
        ? <Color>[
            const Color(0xFFFBBF24), // calm warm gold
            const Color(0xFF38BDF8), // ELARABY logo highlight
            connectedAccent, // connected teal
          ]
        : <Color>[
            const Color(0xFFD97706), // rich warm gold for light theme
            brandAccent, // ELARABY primary blue
            connectedAccent, // connected teal
          ];

    // Subtle expanding halo ring right outside the button border (stays well
    // clear of the duration timer above and active profile card below).
    final haloCurve = Curves.easeOutCubic.transform(progress);
    final haloAlpha = ((1.0 - progress) * (isDark ? 68 : 48)).round().clamp(
      0,
      255,
    );
    if (haloAlpha > 0) {
      final haloPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = palette[0].withAlpha(haloAlpha);
      canvas.drawCircle(center, baseRadius + 3 + (haloCurve * 14), haloPaint);
    }

    for (final spec in _specs) {
      final localT = ((progress - spec.delay) / (1.0 - spec.delay)).clamp(
        0.0,
        1.0,
      );
      if (localT <= 0.0 || localT >= 1.0) continue;

      final moveCurve = Curves.easeOutCubic.transform(localT);
      final opacity = _envelopeOpacity(localT);
      if (opacity <= 0.005) continue;

      final angleRad = spec.angleDeg * math.pi / 180.0;
      final radius = baseRadius + 7.0 + (spec.travelDistance * moveCurve);
      final pos = Offset(
        center.dx + math.cos(angleRad) * radius,
        center.dy + math.sin(angleRad) * radius,
      );

      final color = palette[spec.colorSlot % palette.length];
      final scale = 0.72 + (0.28 * math.sin(localT * math.pi));
      final drawSize = spec.size * scale;

      if (spec.isEightPointStar) {
        _drawHollowEightPointStar(
          canvas: canvas,
          center: pos,
          outerRadius: drawSize / 2,
          rotation: spec.rotationDelta * moveCurve,
          color: color,
          opacity: opacity,
          isDark: isDark,
        );
      } else {
        // Gentle twinkle modulation on 4-point sparkle glints.
        final twinkle = 0.72 + (0.28 * math.sin(localT * math.pi * 3.0));
        _drawFourPointSparkle(
          canvas: canvas,
          center: pos,
          radius: drawSize / 2,
          color: color.withAlpha(
            (opacity * twinkle * (isDark ? 235 : 205)).round().clamp(0, 255),
          ),
        );
      }
    }
  }

  /// Smooth fade-in (first 18%) then gentle fade-out to zero.
  static double _envelopeOpacity(double t) {
    if (t < 0.18) {
      return Curves.easeOut.transform(t / 0.18);
    }
    return 1.0 - Curves.easeInOutCubic.transform((t - 0.18) / 0.82);
  }

  /// Draws an ELARABY-identity 8-pointed geometric star with a hollow inner
  /// octagon cutout and a soft halo glow.
  static void _drawHollowEightPointStar({
    required Canvas canvas,
    required Offset center,
    required double outerRadius,
    required double rotation,
    required Color color,
    required double opacity,
    required bool isDark,
  }) {
    final squareA = _regularPolygonPath(center, outerRadius, 4, rotation);
    final squareB = _regularPolygonPath(
      center,
      outerRadius,
      4,
      rotation + (math.pi / 4),
    );
    final outerStar = Path.combine(PathOperation.union, squareA, squareB);

    final innerOctagon = _regularPolygonPath(
      center,
      outerRadius * 0.44,
      8,
      rotation + (math.pi / 8),
    );
    final hollowStar = Path.combine(
      PathOperation.difference,
      outerStar,
      innerOctagon,
    );

    // Subtle soft glow behind the star.
    final glowAlpha = (opacity * (isDark ? 70 : 42)).round().clamp(0, 255);
    if (glowAlpha > 0) {
      final glowPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = color.withAlpha(glowAlpha);
      canvas.drawCircle(center, outerRadius * 1.15, glowPaint);
    }

    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = color.withAlpha(
        (opacity * (isDark ? 240 : 220)).round().clamp(0, 255),
      );
    canvas.drawPath(hollowStar, fillPaint);
  }

  /// Draws a fine 4-pointed sparkle glint (concave diamond star).
  static void _drawFourPointSparkle({
    required Canvas canvas,
    required Offset center,
    required double radius,
    required Color color,
  }) {
    final waist = radius * 0.24;
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..quadraticBezierTo(
        center.dx + waist,
        center.dy - waist,
        center.dx + radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx + waist,
        center.dy + waist,
        center.dx,
        center.dy + radius,
      )
      ..quadraticBezierTo(
        center.dx - waist,
        center.dy + waist,
        center.dx - radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx - waist,
        center.dy - waist,
        center.dx,
        center.dy - radius,
      )
      ..close();

    final paint = Paint()
      ..style = PaintingStyle.fill
      ..color = color;
    canvas.drawPath(path, paint);
  }

  static Path _regularPolygonPath(
    Offset center,
    double radius,
    int sides,
    double rotationRadians,
  ) {
    final path = Path();
    for (var i = 0; i < sides; i++) {
      final angle = rotationRadians + (2.0 * math.pi * i / sides);
      final point = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(covariant _NewYearSparklePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isDark != isDark ||
        oldDelegate.connectedAccent != connectedAccent ||
        oldDelegate.brandAccent != brandAccent;
  }
}
