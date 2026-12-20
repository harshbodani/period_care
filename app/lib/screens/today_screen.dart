import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/cycle_engine.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/backend.dart';
import '../services/providers.dart';
import '../widgets/common.dart';
import '../widgets/phase_wheel.dart';
import 'alerts_screen.dart';
import 'log_screen.dart';

String todayStr() => fmtDate(DateTime.now());

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(ownStatsProvider);
    final periods = ref.watch(periodsProvider).valueOrNull ?? const <PeriodEntry>[];
    final today = todayStr();
    final phase = CycleEngine.phaseFor(today, stats);
    final next = CycleEngine.predictNext(stats);
    final latest = periods.isEmpty ? null : periods.first;
    final onPeriod = latest != null && latest.end == null && latest.start.compareTo(today) <= 0 && diffDays(today, latest.start) < 14;
    final msgs = ref.watch(messagesProvider).valueOrNull ?? const <CoupleMessage>[];
    final me = Backend.instance.uid;
    final fromPartner = msgs.where((m) => m.from != me).toList();
    final unread = (ref.watch(alertsProvider).valueOrNull ?? const []).where((a) => !a.read).length;
    final name = ref.watch(profileProvider).valueOrNull?.displayName ?? '';

    return ListView(padding: const EdgeInsets.all(20), children: [
      Row(children: [
        Expanded(
          child: Text('Hello${name.isEmpty ? '' : ', $name'}', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        ),
        IconButton(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlertsScreen())),
          icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_none)),
        ),
      ]),
      const SizedBox(height: 8),
      SoftCard(
        child: Column(children: [
          if (phase == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Log the first day of your last period to see your cycle wheel and estimates.', textAlign: TextAlign.center),
            )
          else ...[
            PhaseWheel(
              cycleLength: stats.avgCycle,
              periodLength: stats.avgPeriod,
              cycleDay: phase.cycleDay,
              centerTop: 'Day ${phase.cycleDay}',
              centerBottom: Pc.phaseLabel(phase.phase),
            ),
            const SizedBox(height: 12),
            const PhaseLegend(),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      if (next != null)
        SoftCard(
          child: Row(children: [
            const Icon(Icons.event_outlined, color: Pc.rose),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Next period (estimate)', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(_nextLine(next, today, phase?.overdueDays ?? 0)),
              ]),
            ),
            EstimateBadge(confidence: stats.confidence),
          ]),
        ),
      const SizedBox(height: 14),
      SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Period', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          if (!onPeriod)
            FilledButton.icon(
              onPressed: () => runGuarded(context, () => Backend.instance.startPeriod(today), ok: 'Period start recorded'),
              icon: const Icon(Icons.water_drop_outlined),
              label: const Text('My period started today'),
            )
          else
            FilledButton.icon(
              onPressed: () => runGuarded(context, () => Backend.instance.endPeriod(latest!.id, today), ok: 'Period end recorded'),
              icon: const Icon(Icons.check),
              label: const Text('My period ended today'),
            ),
          if (latest != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _confirmAdjust(context, latest, -1),
                  child: const Text('Started earlier'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _confirmAdjust(context, latest, 1),
                  child: const Text('Started later'),
                ),
              ),
            ]),
            Text('Latest start: ${DateFormat.MMMd().format(parseDate(latest.start))}. Corrections update your estimates and reminders.',
                style: const TextStyle(fontSize: 12)),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      SoftCard(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LogScreen(date: today))),
        child: const Row(children: [
          Icon(Icons.edit_note, color: Pc.rose),
          SizedBox(width: 14),
          Expanded(child: Text('Log symptoms, mood, sleep and notes for today', style: TextStyle(fontWeight: FontWeight.w600))),
          Icon(Icons.chevron_right),
        ]),
      ),
      if (phase != null) ...[
        const SizedBox(height: 14),
        SoftCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('Estimated fertile window', style: TextStyle(fontWeight: FontWeight.w700))),
              EstimateBadge(confidence: stats.confidence),
            ]),
            const SizedBox(height: 6),
            Text('${DateFormat.MMMd().format(parseDate(phase.fertileStart))} to ${DateFormat.MMMd().format(parseDate(phase.fertileEnd))}, '
                'ovulation around ${DateFormat.MMMd().format(parseDate(phase.ovulationDate))}.'),
            const Disclaimer('Not reliable contraception and not a way to prevent pregnancy. Ovulation timing can vary, even when cycles are regular.'),
          ]),
        ),
      ],
      if (fromPartner.isNotEmpty) ...[
        const SizedBox(height: 14),
        SoftCard(
          color: Pc.blush,
          child: Row(children: [
            const Icon(Icons.favorite, color: Pc.rose),
            const SizedBox(width: 12),
            Expanded(child: Text(fromPartner.first.text)),
          ]),
        ),
      ],
      const Disclaimer(kCycleDisclaimer),
    ]);
  }

  String _nextLine(String next, String today, int overdue) {
    final d = diffDays(next, today);
    final date = DateFormat.MMMEd().format(parseDate(next));
    if (overdue > 0) return '$date. Running $overdue day${overdue == 1 ? '' : 's'} later than estimated. Cycles vary.';
    if (d == 0) return '$date (estimated today)';
    if (d < 0) return '$date';
    return '$date · in $d day${d == 1 ? '' : 's'}';
  }

  Future<void> _confirmAdjust(BuildContext context, PeriodEntry p, int delta) async {
    final newDate = CycleEngine.adjustStart(p.start, delta);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(delta < 0 ? 'Started earlier?' : 'Started later?'),
        content: Text('Change the start date from ${DateFormat.MMMd().format(parseDate(p.start))} to ${DateFormat.MMMd().format(parseDate(newDate))}? '
            'Estimates and reminders will be recalculated.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await runGuarded(context, () => Backend.instance.adjustPeriodStart(p, delta), ok: 'Date updated');
    }
  }
}
