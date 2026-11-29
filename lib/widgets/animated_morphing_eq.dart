import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Animated equalizer widget that animates each audio shape for 3 seconds
/// before smoothly transitioning through EQ bars, a soundwave, a pulse ring,
/// an infinity loop, an audio starburst, and rotating vinyl arcs.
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
    // 6 shapes x (3.0s active animation + 0.6s transition) = 21.6s full cycle.
    this.duration = const Duration(milliseconds: 21600),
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
                progress: widget.animate ? _controller.value : 0.04,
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

  static const int _shapeCount = 6;
  static const double _holdFraction = 3.0 / 3.6;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;
    // Integer multiple of 2*pi so the cycle wraps seamlessly at progress 1 -> 0.
    final motionPhase = progress * math.pi * 2 * 18;
    final stroke = (w * 0.095).clamp(1.2, 10.0);

    final scaled = (progress * _shapeCount) % _shapeCount;
    final currentIdx = scaled.floor() % _shapeCount;
    final local = scaled - scaled.floor();

    if (local <= _holdFraction) {
      _paintShape(
        canvas,
        currentIdx,
        w,
        h,
        cx,
        cy,
        motionPhase,
        stroke,
        alphaFactor: 1.0,
        scaleFactor: 1.0,
      );
      return;
    }

    final rawT = (local - _holdFraction) / (1.0 - _holdFraction);
    final t = Curves.easeInOutCubic.transform(rawT.clamp(0.0, 1.0));
    final nextIdx = (currentIdx + 1) % _shapeCount;

    // Equal-power crossfade (cos / sin) keeps total visual energy constant
    // so the icon never dims or disappears during transitions.
    final outAlpha = math.cos(t * math.pi / 2);
    final inAlpha = math.sin(t * math.pi / 2);

    _paintShape(
      canvas,
      currentIdx,
      w,
      h,
      cx,
      cy,
      motionPhase,
      stroke,
      alphaFactor: outAlpha,
      scaleFactor: 1.0 - 0.14 * t,
    );
    _paintShape(
      canvas,
      nextIdx,
      w,
      h,
      cx,
      cy,
      motionPhase,
      stroke,
      alphaFactor: inAlpha,
      scaleFactor: 0.86 + 0.14 * t,
    );
  }

  void _paintShape(
    Canvas canvas,
    int index,
    double w,
    double h,
    double cx,
    double cy,
    double phase,
    double stroke, {
    required double alphaFactor,
    required double scaleFactor,
  }) {
    if (alphaFactor <= 0.01) return;
    final effectiveColor = color.withValues(
      alpha: (color.a * alphaFactor).clamp(0.0, 1.0),
    );
    switch (index) {
      case 0:
        _paintEqBars(canvas, w, h, cy, phase, stroke, effectiveColor, scaleFactor);
      case 1:
        _paintWave(canvas, w, h, cy, phase, stroke, effectiveColor, scaleFactor);
      case 2:
        _paintPulse(canvas, w, cx, cy, phase, stroke, effectiveColor, scaleFactor);
      case 3:
        _paintInfinityLoop(canvas, w, h, cx, cy, phase, stroke, effectiveColor, scaleFactor);
      case 4:
        _paintStarburst(canvas, w, cx, cy, phase, stroke, effectiveColor, scaleFactor);
      case 5:
        _paintVinylArcs(canvas, w, cx, cy, phase, stroke, effectiveColor, scaleFactor);
    }
  }

  void _paintEqBars(
    Canvas canvas,
    double w,
    double h,
    double cy,
    double phase,
    double stroke,
    Color c,
    double scale,
  ) {
    const barCount = 5;
    final barPaint = Paint()
      ..color = c
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;

    final usableW = w * 0.76 * scale;
    final startX = (w - usableW) / 2;
    final step = usableW / (barCount - 1);
    final maxHalfH = h * 0.36 * scale;

    for (var i = 0; i < barCount; i++) {
      final x = startX + step * i;
      final amp = 0.32 + 0.68 * (0.5 + 0.5 * math.sin(phase + i * 1.15));
      final halfH = (maxHalfH * amp).clamp(stroke * 0.35, maxHalfH);
      canvas.drawLine(Offset(x, cy - halfH), Offset(x, cy + halfH), barPaint);
    }
  }

  void _paintWave(
    Canvas canvas,
    double w,
    double h,
    double cy,
    double phase,
    double stroke,
    Color c,
    double scale,
  ) {
    final wavePaint = Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = stroke;

    final span = w * 0.80 * scale;
    final startX = (w - span) / 2;
    final amplitude = h * 0.28 * scale;
    const samples = 24;
    final path = Path();

    for (var i = 0; i <= samples; i++) {
      final u = i / samples;
      final x = startX + span * u;
      final envelope = math.sin(u * math.pi);
      final y = cy + math.sin(u * math.pi * 2.5 + phase * 1.2) * amplitude * envelope;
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
    double cx,
    double cy,
    double phase,
    double stroke,
    Color c,
    double scale,
  ) {
    final ringPulse = 0.84 + 0.16 * math.sin(phase);
    final outerRadius = w * 0.34 * scale * ringPulse;
    final innerRadius = w * 0.12 * scale * (1.15 - 0.15 * ringPulse);

    final ringPaint = Paint()
      ..color = c.withValues(alpha: (c.a * 0.88).clamp(0.0, 1.0))
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke * 0.9;
    canvas.drawCircle(Offset(cx, cy), outerRadius, ringPaint);

    final corePaint = Paint()
      ..color = c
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
    Color c,
    double scale,
  ) {
    final loopPaint = Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = stroke * 0.92;

    final rx = w * 0.35 * scale;
    final ry = h * 0.23 * scale;
    const samples = 36;
    final path = Path();

    for (var i = 0; i <= samples; i++) {
      final a = (i / samples) * math.pi * 2 + phase * 0.35;
      final x = cx + math.sin(a) * rx;
      final y = cy + math.sin(a * 2.0) * ry;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, loopPaint);
  }

  void _paintStarburst(
    Canvas canvas,
    double w,
    double cx,
    double cy,
    double phase,
    double stroke,
    Color c,
    double scale,
  ) {
    final rayPaint = Paint()
      ..color = c
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke * 0.85;

    const rayCount = 8;
    final innerR = w * 0.13 * scale;
    final baseOuterR = w * 0.34 * scale;

    for (var i = 0; i < rayCount; i++) {
      final angle = (i / rayCount) * math.pi * 2 + phase * 0.25;
      final pulse = 0.7 + 0.3 * math.sin(phase * 1.3 + i * 0.9);
      final outerR = innerR + (baseOuterR - innerR) * pulse;
      canvas.drawLine(
        Offset(cx + math.cos(angle) * innerR, cy + math.sin(angle) * innerR),
        Offset(cx + math.cos(angle) * outerR, cy + math.sin(angle) * outerR),
        rayPaint,
      );
    }

    canvas.drawCircle(
      Offset(cx, cy),
      stroke * 0.55,
      Paint()..color = c,
    );
  }

  void _paintVinylArcs(
    Canvas canvas,
    double w,
    double cx,
    double cy,
    double phase,
    double stroke,
    Color c,
    double scale,
  ) {
    final arcPaint = Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke * 0.9;

    final outerR = w * 0.35 * scale;
    final innerR = w * 0.20 * scale;
    final spin = phase * 0.5;

    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: outerR),
      spin,
      math.pi * 0.65,
      false,
      arcPaint,
    );
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: outerR),
      spin + math.pi,
      math.pi * 0.65,
      false,
      arcPaint,
    );
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: innerR),
      -spin * 1.2,
      math.pi * 0.75,
      false,
      arcPaint,
    );
    canvas.drawCircle(
      Offset(cx, cy),
      stroke * 0.65,
      Paint()..color = c,
    );
  }

  @override
  bool shouldRepaint(covariant _MorphingEqPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}
