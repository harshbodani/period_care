import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../models/doodle.dart';
import '../services/backend.dart';
import '../services/doodle_render.dart';
import '../services/providers.dart';
import '../widgets/common.dart';

const _colors = [0xFFC9617D, 0xFF3B2A35, 0xFF7FA58F, 0xFFE5A663, 0xFF6C8EBF, 0xFFB9A7D6];

/// Draw something small and send it. Your partner sees it in the app and on their home-screen widget.
class DoodleScreen extends ConsumerStatefulWidget {
  const DoodleScreen({super.key});
  @override
  ConsumerState<DoodleScreen> createState() => _DoodleScreenState();
}

class _DoodleScreenState extends ConsumerState<DoodleScreen> {
  final List<Stroke> _strokes = [];
  int _color = _colors.first;
  double _width = 5;
  bool _sending = false;

  int get _pointCount => _strokes.fold(0, (a, s) => a + s.points.length);

  Offset _norm(Offset p, Size size) => Offset((p.dx / size.width).clamp(0.0, 1.0), (p.dy / size.height).clamp(0.0, 1.0));

  void _start(Offset p, Size size) {
    if (_strokes.length >= 80 || _pointCount > 4000) return;
    setState(() => _strokes.add(Stroke(_color, _width, [_norm(p, size)])));
  }

  void _move(Offset p, Size size) {
    if (_strokes.isEmpty || _pointCount > 4000) return;
    final n = _norm(p, size);
    final last = _strokes.last.points.last;
    if ((n - last).distance < 0.004) return;
    setState(() => _strokes.last.points.add(n));
  }

  Future<void> _send(String cid) async {
    if (_strokes.isEmpty) return;
    setState(() => _sending = true);
    await runGuarded(context, () => Backend.instance.sendDoodle(cid, _strokes), ok: 'Sent. It will show in their app and widget.');
    if (mounted) {
      setState(() => _sending = false);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cid = ref.watch(coupleIdProvider);
    final theirs = ref.watch(partnerDoodleProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Draw for your partner')),
      body: SafeArea(
        child: cid == null
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Connect with your partner first.')))
            : SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  LayoutBuilder(builder: (context, c) {
                    final side = c.maxWidth;
                    final size = Size(side, side);
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: GestureDetector(
                        onPanStart: (d) => _start(d.localPosition, size),
                        onPanUpdate: (d) => _move(d.localPosition, size),
                        onTapUp: (d) => _start(d.localPosition, size),
                        child: Container(
                          width: side,
                          height: side,
                          color: doodlePaper,
                          child: CustomPaint(painter: DoodlePainter(_strokes)),
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 12),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    for (final c in _colors)
                      GestureDetector(
                        onTap: () => setState(() => _color = c),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          width: _color == c ? 36 : 30,
                          height: _color == c ? 36 : 30,
                          decoration: BoxDecoration(
                            color: Color(c),
                            shape: BoxShape.circle,
                            border: Border.all(color: _color == c ? Colors.white : Colors.transparent, width: 3),
                            boxShadow: _color == c ? [BoxShadow(color: Color(c).withOpacity(0.5), blurRadius: 8)] : null,
                          ),
                        ),
                      ),
                  ]),
                  Row(children: [
                    const Icon(Icons.brush, size: 18, color: Pc.mist),
                    Expanded(child: Slider(min: 2, max: 14, value: _width, onChanged: (v) => setState(() => _width = v))),
                  ]),
                  Row(children: [
                    IconButton.filledTonal(
                      tooltip: 'Undo',
                      onPressed: _strokes.isEmpty ? null : () => setState(_strokes.removeLast),
                      icon: const Icon(Icons.undo),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'Clear',
                      onPressed: _strokes.isEmpty ? null : () => setState(_strokes.clear),
                      icon: const Icon(Icons.delete_outline),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _strokes.isEmpty || _sending ? null : () => _send(cid),
                        icon: const Icon(Icons.send),
                        label: const Text('Send'),
                      ),
                    ),
                  ]),
                  if (theirs != null) ...[
                    const SizedBox(height: 14),
                    const Align(alignment: Alignment.centerLeft, child: Text('Their latest drawing', style: TextStyle(fontWeight: FontWeight.w700))),
                    const SizedBox(height: 8),
                    DoodleThumb(theirs, size: 140),
                  ],
                ]),
              ),
      ),
    );
  }
}

class DoodleThumb extends StatelessWidget {
  final Doodle doodle;
  final double size;
  const DoodleThumb(this.doodle, {super.key, this.size = 160});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Container(width: size, height: size, color: doodlePaper, child: CustomPaint(painter: DoodlePainter(doodle.strokes))),
      );
}
