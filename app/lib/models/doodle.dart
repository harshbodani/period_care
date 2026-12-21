import 'dart:ui';

/// One pen stroke. Points are stored normalised (0..1) so any screen or widget size can draw it.
class Stroke {
  final int color; // ARGB
  final double width; // logical pixels on a 360 wide canvas
  final List<Offset> points;
  const Stroke(this.color, this.width, this.points);

  /// Firestore cannot hold nested arrays, so points are packed into one string of 0..1000 integers.
  Map<String, dynamic> toMap() => {
        'c': color,
        'w': (width * 10).round(),
        'p': points.map((o) => '${(o.dx * 1000).round()} ${(o.dy * 1000).round()}').join(' '),
      };

  static Stroke fromMap(Map<String, dynamic> m) {
    final nums = (m['p'] as String? ?? '').split(' ').where((e) => e.isNotEmpty).map(int.parse).toList();
    final pts = <Offset>[for (var i = 0; i + 1 < nums.length; i += 2) Offset(nums[i] / 1000, nums[i + 1] / 1000)];
    return Stroke((m['c'] as num).toInt(), (m['w'] as num).toInt() / 10, pts);
  }
}

class Doodle {
  final String from;
  final List<Stroke> strokes;
  final DateTime? at;
  const Doodle({required this.from, required this.strokes, this.at});

  static Doodle fromMap(Map<String, dynamic> m) => Doodle(
        from: m['from'] as String? ?? '',
        strokes: [for (final s in (m['strokes'] as List? ?? const [])) Stroke.fromMap(Map<String, dynamic>.from(s as Map))],
        at: (m['at'] as dynamic)?.toDate() as DateTime?,
      );
}
