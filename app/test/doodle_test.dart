import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:period_care/models/doodle.dart';

void main() {
  test('stroke survives the Firestore-safe encoding', () {
    final s = Stroke(0xFFC9617D, 5.5, const [Offset(0.1, 0.2), Offset(0.5, 0.75), Offset(1, 0)]);
    final back = Stroke.fromMap(s.toMap());
    expect(back.color, s.color);
    expect(back.width, closeTo(5.5, 0.01));
    expect(back.points.length, 3);
    expect(back.points[1].dx, closeTo(0.5, 0.001));
    expect(back.points[1].dy, closeTo(0.75, 0.001));
  });

  test('doodle map has no nested arrays (Firestore restriction)', () {
    final m = Stroke(1, 3, const [Offset(0, 0), Offset(1, 1)]).toMap();
    expect(m['p'], isA<String>());
    expect(m.values.any((v) => v is List), false);
  });
}
