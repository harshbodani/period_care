import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Cycle phase wheel. Days already recorded are drawn solid; future days (estimates) are lighter,
/// so recorded dates and predictions are visually distinct.
class PhaseWheel extends StatelessWidget {
  final int cycleLength;
  final int periodLength;
  final int cycleDay; // 1-based, recorded
  final String centerTop;
  final String centerBottom;
  final double size;
  const PhaseWheel({
    super.key,
    required this.cycleLength,
    required this.periodLength,
    required this.cycleDay,
    required this.centerTop,
    required this.centerBottom,
    this.size = 240,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          CustomPaint(
            size: Size.square(size),
            painter: _WheelPainter(cycleLength, periodLength, cycleDay, Theme.of(context).colorScheme.surface),
          ),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Text(centerTop, style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(centerBottom, style: Theme.of(context).textTheme.bodyMedium),
          ]),
        ]),
      );
}

class _WheelPainter extends CustomPainter {
  final int len, period, day;
  final Color bg;
  _WheelPainter(this.len, this.period, this.day, this.bg);

  String _phase(int d) {
    final ov = max(period + 1, len - 14);
    if (d <= period) return 'menstrual';
    if (d < ov - 1) return 'follicular';
    if (d <= ov + 1) return 'ovulation';
    return 'luteal';
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final stroke = size.width * 0.11;
    final r = size.width / 2 - stroke;
    final seg = 2 * pi / len;
    const gap = 0.025;
    for (var d = 1; d <= len; d++) {
      final recorded = d <= day;
      final color = Pc.phaseColor(_phase(d)).withOpacity(recorded ? 1 : 0.35);
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..color = color;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), -pi / 2 + (d - 1) * seg + gap, seg - gap * 2, false, p);
    }
    if (day >= 1 && day <= len) {
      final a = -pi / 2 + (day - 0.5) * seg;
      final pos = c + Offset(cos(a), sin(a)) * r;
      canvas.drawCircle(pos, stroke * 0.62, Paint()..color = bg);
      canvas.drawCircle(pos, stroke * 0.42, Paint()..color = Pc.plum);
    }
  }

  @override
  bool shouldRepaint(covariant _WheelPainter o) => o.len != len || o.period != period || o.day != day;
}

class PhaseLegend extends StatelessWidget {
  const PhaseLegend({super.key});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 14, runSpacing: 6, children: [
        for (final p in ['menstrual', 'follicular', 'ovulation', 'luteal'])
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: Pc.phaseColor(p), shape: BoxShape.circle)),
            const SizedBox(width: 6),
            Text(Pc.phaseLabel(p), style: const TextStyle(fontSize: 12)),
          ]),
        const Text('Solid = recorded · light = estimated', style: TextStyle(fontSize: 12)),
      ]);
}
