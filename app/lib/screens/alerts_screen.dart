import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';
import '../services/backend.dart';
import '../services/providers.dart';
import '../widgets/common.dart';

/// In-app notification history with read/unread status.
class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(alertsProvider).valueOrNull ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: items.isEmpty
          ? const Center(child: Text('Nothing here yet.'))
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (c, i) {
                final a = items[i];
                return SoftCard(
                  color: a.read ? null : Pc.blush,
                  onTap: () => runGuarded(c, () => Backend.instance.markAlertRead(a.id)),
                  child: Row(children: [
                    Icon(a.read ? Icons.notifications_none : Icons.notifications_active, color: Pc.rose),
                    const SizedBox(width: 12),
                    Expanded(child: Text(a.body)),
                    Text(a.at == null ? '' : DateFormat.MMMd().add_jm().format(a.at!), style: const TextStyle(fontSize: 11)),
                  ]),
                );
              },
            ),
    );
  }
}
