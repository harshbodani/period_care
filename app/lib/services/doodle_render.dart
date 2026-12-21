import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/doodle.dart';

const doodlePaper = Color(0xFFFFF8F5);

/// Draws strokes scaled to [size]. Used by the on-screen canvas, the preview and the widget image.
void paintStrokes(Canvas canvas, Size size, List<Stroke> strokes) {
  for (final s in strokes) {
    final paint = Paint()
      ..color = Color(s.color)
      ..strokeWidth = s.width * size.width / 360
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (s.points.isEmpty) continue;
    if (s.points.length == 1) {
      canvas.drawCircle(Offset(s.points.first.dx * size.width, s.points.first.dy * size.height), paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
      continue;
    }
    final path = Path()..moveTo(s.points.first.dx * size.width, s.points.first.dy * size.height);
    for (final p in s.points.skip(1)) {
      path.lineTo(p.dx * size.width, p.dy * size.height);
    }
    canvas.drawPath(path, paint);
  }
}

class DoodlePainter extends CustomPainter {
  final List<Stroke> strokes;
  const DoodlePainter(this.strokes);
  @override
  void paint(Canvas canvas, Size size) => paintStrokes(canvas, size, strokes);
  @override
  bool shouldRepaint(covariant DoodlePainter old) => true;
}

/// Renders the drawing to a PNG file the Android home-screen widget can load.
Future<String> renderDoodleFile(List<Stroke> strokes, String dir, {int px = 600}) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  final size = Size(px.toDouble(), px.toDouble());
  canvas.drawRect(Offset.zero & size, Paint()..color = doodlePaper);
  paintStrokes(canvas, size, strokes);
  final img = await rec.endRecording().toImage(px, px);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  final bytes = data!.buffer.asUint8List();
  final file = File('$dir/doodle_${DateTime.now().millisecondsSinceEpoch}.png');
  await file.writeAsBytes(Uint8List.fromList(bytes));
  return file.path;
}
