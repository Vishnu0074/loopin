import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Animated equalizer widget that continuously morphs between bouncing EQ
/// bars, a flowing soundwave, a concentric pulse ring, and a figure-8 loop.
class AnimatedMorphingEq extends StatefulWidget {
  final double size;
  final Color? color;
  final bool animate;
  final Duration duration;

  const AnimatedMorphingEq({
    super.key,
    this.size = 24,
    this.color,
    this.animate = true,
    this.duration = const Duration(seconds: 8),
  });

  @override
  State<AnimatedMorphingEq> createState() => _AnimatedMorphingEqState();
}

class _AnimatedMorphingEqState extends State<AnimatedMorphingEq>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    if (widget.animate) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant AnimatedMorphingEq oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.animate != oldWidget.animate) {
      if (widget.animate) {
        _controller.repeat();
      } else {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final resolvedColor =
        widget.color ?? IconTheme.of(context).color ?? context.palette.accent;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return CustomPaint(
              size: Size.square(widget.size),
              painter: _MorphingEqPainter(
                progress: widget.animate ? _controller.value : 0.08,
                color: resolvedColor,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MorphingEqPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _MorphingEqPainter({required this.progress, required this.color});

  double _smoothWindow(double t, double center) {
    // Distance on the unit circle [0, 1) so 0.0 and 1.0 wrap seamlessly.
    var d = (t - center).abs();
    if (d > 0.5) d = 1.0 - d;
    if (d >= 0.25) return 0.0;
    return Curves.easeInOutCubic.transform(1.0 - d / 0.25);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;
    final phase = progress * math.pi * 2;
    final stroke = (w * 0.095).clamp(1.2, 10.0);

    // Compute smooth blend weights across 4 shapes:
    // 0: EQ bars, 1: Soundwave, 2: Concentric pulse, 3: Infinity loop.
    final eqWeight = _smoothWindow(progress, 0.0);
    final waveWeight = _smoothWindow(progress, 0.25);
    final pulseWeight = _smoothWindow(progress, 0.50);
    final loopWeight = _smoothWindow(progress, 0.75);

    if (eqWeight > 0.01) {
      _paintEqBars(canvas, w, h, cy, phase, stroke, eqWeight);
    }
    if (waveWeight > 0.01) {
      _paintWave(canvas, w, h, cy, phase, stroke, waveWeight);
    }
    if (pulseWeight > 0.01) {
      _paintPulse(canvas, w, h, cx, cy, phase, stroke, pulseWeight);
    }
    if (loopWeight > 0.01) {
      _paintInfinityLoop(canvas, w, h, cx, cy, phase, stroke, loopWeight);
    }
  }

  void _paintEqBars(
    Canvas canvas,
    double w,
    double h,
    double cy,
    double phase,
    double stroke,
    double weight,
  ) {
    const barCount = 5;
    final barPaint = Paint()
      ..color = color.withValues(alpha: (color.a * weight).clamp(0.0, 1.0))
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke * (0.65 + 0.35 * weight);

    final usableW = w * 0.76;
    final startX = (w - usableW) / 2;
    final step = usableW / (barCount - 1);
    final maxHalfH = h * 0.36 * weight;

    for (var i = 0; i < barCount; i++) {
      final x = startX + step * i;
      final amp =
          0.32 +
          0.68 * (0.5 + 0.5 * math.sin(phase * 3.0 + i * 1.15));
      final halfH = (maxHalfH * amp).clamp(stroke * 0.35, maxHalfH);
      canvas.drawLine(
        Offset(x, cy - halfH),
        Offset(x, cy + halfH),
        barPaint,
      );
    }
  }

  void _paintWave(
    Canvas canvas,
    double w,
    double h,
    double cy,
    double phase,
    double stroke,
    double weight,
  ) {
    final wavePaint = Paint()
      ..color = color.withValues(alpha: (color.a * weight).clamp(0.0, 1.0))
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = stroke;

    final startX = w * 0.1;
    final endX = w * 0.9;
    final span = endX - startX;
    final amplitude = h * 0.28 * weight;
    const samples = 24;
    final path = Path();

    for (var i = 0; i <= samples; i++) {
      final u = i / samples;
      final x = startX + span * u;
      // Taper ends smoothly toward the centerline.
      final envelope = math.sin(u * math.pi);
      final y =
          cy +
          math.sin(u * math.pi * 2.5 + phase * 4.0) * amplitude * envelope;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, wavePaint);
  }

  void _paintPulse(
    Canvas canvas,
    double w,
    double h,
    double cx,
    double cy,
    double phase,
    double stroke,
    double weight,
  ) {
    final alpha = (color.a * weight).clamp(0.0, 1.0);
    final ringPulse = 0.85 + 0.15 * math.sin(phase * 4.0);
    final outerRadius = w * 0.34 * weight * ringPulse;
    final innerRadius = w * 0.12 * weight * (1.15 - 0.15 * ringPulse);

    final ringPaint = Paint()
      ..color = color.withValues(alpha: alpha * 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke * 0.9;
    canvas.drawCircle(Offset(cx, cy), outerRadius, ringPaint);

    final corePaint = Paint()
      ..color = color.withValues(alpha: alpha)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(cx, cy), innerRadius, corePaint);
  }

  void _paintInfinityLoop(
    Canvas canvas,
    double w,
    double h,
    double cx,
    double cy,
    double phase,
    double stroke,
    double weight,
  ) {
    final loopPaint = Paint()
      ..color = color.withValues(alpha: (color.a * weight).clamp(0.0, 1.0))
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = stroke * 0.92;

    final rx = w * 0.35 * weight;
    final ry = h * 0.24 * weight;
    const samples = 36;
    final path = Path();

    for (var i = 0; i <= samples; i++) {
      final a = (i / samples) * math.pi * 2 + phase * 2.0;
      final x = cx + math.sin(a) * rx;
      final y = cy + math.sin(a * 2.0) * ry * 0.85;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, loopPaint);
  }

  @override
  bool shouldRepaint(covariant _MorphingEqPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}
