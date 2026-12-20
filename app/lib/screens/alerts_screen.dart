import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';
import '../services/providers.dart';
import '../widgets/common.dart';

/// Reminders scheduled on this phone. They are re-planned whenever your data, consent or settings change.
class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(plannedRemindersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Upcoming reminders')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No reminders scheduled. Turn some on under More → Notification settings, and log a period so there is something to estimate.'),
          ),
        for (final r in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SoftCard(
              child: Row(children: [
                const Icon(Icons.notifications_none, color: Pc.rose),
                const SizedBox(width: 12),
                Expanded(child: Text(r.body)),
                Text(DateFormat.MMMd().add_jm().format(r.at), style: const TextStyle(fontSize: 11)),
              ]),
            ),
          ),
        const Disclaimer('Reminders are scheduled on this phone only. Lock-screen text stays generic unless you turn discreet mode off.'),
      ]),
    );
  }
}
