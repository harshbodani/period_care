import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../models/models.dart';
import '../services/backend.dart';
import '../services/providers.dart';
import '../widgets/common.dart';
import '../widgets/order_buttons.dart';

/// Suggested preparation items. Nothing is assumed needed: the tracker approves, edits or removes each.
const _suggested = [
  'Pads', 'Tampons', 'Menstrual cup or other product she prefers', 'Heating pad or hot-water bottle',
  'Favourite snacks', 'Warm drinks', 'Personal-care items',
];

class CareScreen extends ConsumerWidget {
  const CareScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).valueOrNull;
    final cid = ref.watch(coupleIdProvider);
    if (profile == null) return const SizedBox.shrink();
    if (cid == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text('Shared checklists and shopping lists appear once you and your partner are connected.', textAlign: TextAlign.center)),
      );
    }
    final tasks = ref.watch(tasksProvider).valueOrNull ?? const <CareTask>[];
    final shop = ref.watch(shoppingProvider).valueOrNull ?? const <ShopItem>[];
    final me = Backend.instance.uid;
    final isTracker = profile.isTracker;
    final pending = shop.where((s) => !s.approved).toList();

    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('Care and shopping', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
      const SectionTitle('Care checklist', ),
      for (final t in tasks)
        Dismissible(
          key: ValueKey(t.id),
          onDismissed: (_) => Backend.instance.deleteTask(cid, t.id),
          background: Container(color: Pc.blush),
          child: CheckboxListTile(
            value: t.done,
            onChanged: (v) => runGuarded(context, () => Backend.instance.toggleTask(cid, t.id, v ?? false)),
            title: Text(t.title, style: TextStyle(decoration: t.done ? TextDecoration.lineThrough : null)),
            subtitle: Text(t.owner == me ? 'Yours' : t.owner == 'both' ? 'Both' : 'Your partner'),
            controlAffinity: ListTileControlAffinity.leading,
          ),
        ),
      if (tasks.isEmpty) const Text('No tasks yet.'),
      TextButton.icon(onPressed: () => _add(context, 'New task', (t) => Backend.instance.addTask(cid, t, me)), icon: const Icon(Icons.add), label: const Text('Add task')),
      const SectionTitle('Period preparation list'),
      if (pending.isNotEmpty && isTracker)
        for (final s in pending)
          SoftCard(
            color: Pc.blush,
            child: Row(children: [
              Expanded(child: Text('Suggested: ${s.name}')),
              IconButton(icon: const Icon(Icons.check), onPressed: () => runGuarded(context, () => Backend.instance.approveShopItem(cid, s.id, true))),
              IconButton(icon: const Icon(Icons.close), onPressed: () => runGuarded(context, () => Backend.instance.approveShopItem(cid, s.id, false))),
            ]),
          ),
      for (final s in shop.where((s) => s.approved))
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.name + (s.brand == null ? '' : ' · ${s.brand}')),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.status.replaceAll('_', ' ')),
            if (s.status == 'needed') Padding(padding: const EdgeInsets.only(top: 4), child: OrderButtons(s.name)),
          ]),
          trailing: PopupMenuButton<String>(
            onSelected: (v) => runGuarded(context, () => Backend.instance.setShopStatus(cid, s.id, v)),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'needed', child: Text('Needed')),
              PopupMenuItem(value: 'purchased', child: Text('Purchased')),
              PopupMenuItem(value: 'not_required', child: Text('Not required')),
            ],
          ),
        ),
      Wrap(spacing: 8, children: [
        TextButton.icon(onPressed: () => _add(context, 'Item', (t) => Backend.instance.addShopItem(cid, t, approved: isTracker)), icon: const Icon(Icons.add), label: const Text('Add item')),
        TextButton.icon(
          onPressed: () => runGuarded(context, () async {
            for (final n in _suggested) {
              await Backend.instance.addShopItem(cid, n, approved: isTracker);
            }
          }, ok: isTracker ? 'Suggestions added' : 'Sent to her for approval'),
          icon: const Icon(Icons.auto_awesome_outlined),
          label: const Text('Suggest a starter list'),
        ),
      ]),
      const Disclaimer('Nothing is assumed to be needed. Suggestions from a partner wait for her approval.'),
    ]);
  }

  Future<void> _add(BuildContext context, String hint, Future<void> Function(String) onAdd) async {
    final ctl = TextEditingController();
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        content: TextField(controller: ctl, autofocus: true, decoration: InputDecoration(hintText: hint)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final t = ctl.text.trim();
              Navigator.pop(c);
              if (t.isNotEmpty) runGuarded(context, () => onAdd(t));
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }
}
