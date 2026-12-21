import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../screens/doodle_screen.dart';
import '../services/providers.dart';
import 'common.dart';

/// Shows the latest drawing from your partner and a button to draw back.
class DoodleCard extends ConsumerWidget {
  const DoodleCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(coupleIdProvider) == null) return const SizedBox.shrink();
    final d = ref.watch(partnerDoodleProvider).valueOrNull;
    void open() => Navigator.push(context, MaterialPageRoute(builder: (_) => const DoodleScreen()));
    return SoftCard(
      child: Row(children: [
        if (d != null) ...[DoodleThumb(d, size: 96), const SizedBox(width: 14)],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d == null ? 'Draw something' : 'A drawing for you', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(d == null ? 'Doodle a little note. It appears in their app and on their home-screen widget.' : 'It also shows on your home-screen widget.',
                style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(onPressed: open, icon: const Icon(Icons.brush), label: Text(d == null ? 'Draw' : 'Draw back')),
          ]),
        ),
      ]),
    );
  }
}
