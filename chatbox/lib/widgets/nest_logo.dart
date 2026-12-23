import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Vector "fingerprint nest" mark matching `NEST logo-project/Main.dc.html`.
class NestLogo extends StatelessWidget {
  final double size;
  final List<double> ringProgress;
  final double eggScale;
  final double keyholeOpacity;
  final double keyholeRotationRadians;

  static const Color backgroundColor = Color(0xFF0E2F35);
  static const Color ringColor = Color(0xFF5FD3BC);
  static const Color eggColor = Color(0xFFFF7A59);

  const NestLogo({
    super.key,
    this.size = 180,
    this.ringProgress = const [1.0, 1.0, 1.0, 1.0],
    this.eggScale = 1.0,
    this.keyholeOpacity = 1.0,
    this.keyholeRotationRadians = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _NestLogoPainter(
          ringProgress: ringProgress,
          eggScale: eggScale,
          keyholeOpacity: keyholeOpacity,
          keyholeRotationRadians: keyholeRotationRadians,
        ),
      ),
    );
  }
}

class _RingSpec {
  final double cx;
  final double cy;
  final double rx;
  final double ry;
  final double rotationDeg;
  final List<double> dashArray;

  const _RingSpec({
    required this.cx,
    required this.cy,
    required this.rx,
    required this.ry,
    required this.rotationDeg,
    required this.dashArray,
  });
}

class _NestLogoPainter extends CustomPainter {
  final List<double> ringProgress;
  final double eggScale;
  final double keyholeOpacity;
  final double keyholeRotationRadians;

  const _NestLogoPainter({
    required this.ringProgress,
    required this.eggScale,
    required this.keyholeOpacity,
    required this.keyholeRotationRadians,
  });

  static const List<_RingSpec> _rings = [
    _RingSpec(cx: 100, cy: 112, rx: 46, ry: 46, rotationDeg: 100, dashArray: [150, 18, 60, 14]),
    _RingSpec(cx: 100, cy: 107, rx: 60, ry: 57, rotationDeg: 20, dashArray: [230, 22, 40, 16]),
    _RingSpec(cx: 100, cy: 102, rx: 74, ry: 68, rotationDeg: -30, dashArray: [120, 16, 190, 20]),
    _RingSpec(cx: 100, cy: 97, rx: 88, ry: 79, rotationDeg: -8, dashArray: [90, 24, 70, 18, 150, 500]),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width, size.height) / 200.0;
    canvas.save();
    canvas.scale(scale, scale);

    final ringPaint = Paint()
      ..color = NestLogo.ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < _rings.length; i++) {
      final progress = (i < ringProgress.length ? ringProgress[i] : 1.0).clamp(0.0, 1.0);
      if (progress <= 0) continue;

      final spec = _rings[i];
      canvas.save();
      canvas.translate(spec.cx, spec.cy);
      canvas.rotate(spec.rotationDeg * math.pi / 180.0);

      final ellipsePath = Path()
        ..addOval(Rect.fromCenter(
          center: Offset.zero,
          width: spec.rx * 2,
          height: spec.ry * 2,
        ));
      final dashed = _buildDashedPath(ellipsePath, spec.dashArray, progress);
      canvas.drawPath(dashed, ringPaint);
      canvas.restore();
    }

    if (eggScale > 0) {
      // Egg path centered around (100, 110) for balanced bounce scaling.
      canvas.save();
      canvas.translate(100, 110);
      canvas.scale(eggScale, eggScale);
      canvas.translate(-100, -110);

      final eggPath = Path()
        ..moveTo(100, 74)
        ..cubicTo(83, 74, 71, 100, 71, 117)
        ..cubicTo(71, 136, 84, 146, 100, 146)
        ..cubicTo(116, 146, 129, 136, 129, 117)
        ..cubicTo(129, 100, 117, 74, 100, 74)
        ..close();
      canvas.drawPath(eggPath, Paint()..color = NestLogo.eggColor);

      if (keyholeOpacity > 0) {
        canvas.save();
        canvas.translate(100, 114);
        canvas.rotate(keyholeRotationRadians);
        canvas.translate(-100, -114);

        final keyholePaint = Paint()
          ..color = NestLogo.backgroundColor.withValues(alpha: keyholeOpacity.clamp(0.0, 1.0));
        canvas.drawCircle(const Offset(100, 112), 8, keyholePaint);
        final slotPath = Path()
          ..moveTo(96, 115)
          ..lineTo(104, 115)
          ..lineTo(108, 133)
          ..lineTo(92, 133)
          ..close();
        canvas.drawPath(slotPath, keyholePaint);
        canvas.restore();
      }

      canvas.restore();
    }

    canvas.restore();
  }

  Path _buildDashedPath(Path source, List<double> dashArray, double progress) {
    final result = Path();
    for (final metric in source.computeMetrics()) {
      final targetLength = metric.length * progress;
      var distance = 0.0;
      var index = 0;
      var draw = true;
      while (distance < targetLength) {
        final segLen = dashArray[index % dashArray.length];
        final end = math.min(distance + segLen, targetLength);
        if (draw && end > distance) {
          result.addPath(metric.extractPath(distance, end), Offset.zero);
        }
        distance += segLen;
        index++;
        draw = !draw;
      }
    }
    return result;
  }

  @override
  bool shouldRepaint(covariant _NestLogoPainter oldDelegate) {
    if (oldDelegate.eggScale != eggScale ||
        oldDelegate.keyholeOpacity != keyholeOpacity ||
        oldDelegate.keyholeRotationRadians != keyholeRotationRadians) {
      return true;
    }
    for (var i = 0; i < 4; i++) {
      final a = i < oldDelegate.ringProgress.length ? oldDelegate.ringProgress[i] : 1.0;
      final b = i < ringProgress.length ? ringProgress[i] : 1.0;
      if (a != b) return true;
    }
    return false;
  }
}
