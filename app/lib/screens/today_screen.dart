import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/cycle_engine.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/backend.dart';
import '../services/providers.dart';
import '../widgets/common.dart';
import '../widgets/doodle_card.dart';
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
    final upcoming = ref.watch(plannedRemindersProvider).length;
    final name = ref.watch(profileProvider).valueOrNull?.displayName ?? '';

    final overdue = phase?.overdueDays ?? 0;
    String headline;
    String sub;
    if (phase == null || next == null) {
      headline = 'Welcome';
      sub = 'Log the first day of your last period and your estimates will appear here.';
    } else {
      final d = diffDays(next, today);
      headline = overdue > 0
          ? 'Running $overdue day${overdue == 1 ? '' : 's'} later'
          : d == 0
              ? 'Period expected today'
              : d < 0
                  ? 'Around ${DateFormat.MMMd().format(parseDate(next))}'
                  : 'Period in $d day${d == 1 ? '' : 's'}';
      sub = 'Day ${phase.cycleDay} · ${Pc.phaseLabel(phase.phase)} phase · estimate';
    }
    final cid = ref.watch(coupleIdProvider);

    return ListView(padding: const EdgeInsets.all(20), children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(DateFormat.MMMMEEEEd().format(DateTime.now()), style: const TextStyle(fontSize: 13, color: Pc.mist)),
            const SizedBox(height: 2),
            Text('${greeting()}${name.isEmpty ? '' : ', $name'}',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          ]),
        ),
        IconButton.filledTonal(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AlertsScreen())),
          tooltip: 'Upcoming reminders ($upcoming)',
          icon: const Icon(Icons.notifications_none),
        ),
      ]),
      const SizedBox(height: 16),
      HeroCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(headline, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, height: 1.1)),
          const SizedBox(height: 8),
          Text(sub, style: const TextStyle(fontSize: 14, color: Colors.white70)),
        ]),
      ),
      const SizedBox(height: 14),
      if (phase != null) ...[
        _SelfCareCard(phase: phase.phase),
        const SizedBox(height: 14),
      ],
      if (cid != null) ...[
        _CheckInCard(coupleId: cid),
        const SizedBox(height: 14),
        const DoodleCard(),
        const SizedBox(height: 14),
      ],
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

const _selfCare = <String, List<String>>{
  'menstrual': ['Warmth can help cramps: a heating pad or warm drink.', 'Rest is allowed. Gentle movement such as a walk can help some people.', 'Iron-rich foods and plenty of water are kind to your body.'],
  'follicular': ['Many people feel more energetic now. A good time to plan something you enjoy.', 'Try some movement you like, at your own pace.'],
  'ovulation': ['Energy often peaks around now for some people, but not everyone.', 'Stay hydrated and listen to your body.'],
  'luteal': ['You may feel more tired or sensitive, and many people do not. Be gentle with your schedule.', 'Magnesium-rich snacks, sleep and light exercise help some people.'],
};

class _SelfCareCard extends StatelessWidget {
  final String phase;
  const _SelfCareCard({required this.phase});
  @override
  Widget build(BuildContext context) {
    final tips = _selfCare[phase];
    if (tips == null) return const SizedBox.shrink();
    final tip = tips[DateTime.now().day % tips.length];
    return SoftCard(
      child: Row(children: [
        CircleAvatar(radius: 20, backgroundColor: Pc.phaseColor(phase).withOpacity(0.18), child: Icon(Icons.spa_outlined, color: Pc.phaseColor(phase))),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('For you today', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(tip),
          ]),
        ),
      ]),
    );
  }
}

/// One tap to tell your partner how you are, using the shared message box (nothing else is shared).
class _CheckInCard extends StatelessWidget {
  final String coupleId;
  const _CheckInCard({required this.coupleId});
  static const _options = {
    '😣  Rough day': 'Rough day today. A little extra kindness would help.',
    '🫶  Need a hug': 'I could really use a hug today.',
    '🌙  Need some space': 'I need a bit of space today. Nothing wrong, I will tell you when I am ready.',
    '😊  Feeling good': 'Feeling good today!',
  };
  @override
  Widget build(BuildContext context) => SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Let your partner know', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('Sends one short message. Nothing else is shared.', style: TextStyle(fontSize: 12, color: Pc.mist)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in _options.entries)
              ActionChip(
                label: Text(e.key),
                onPressed: () => runGuarded(context, () => Backend.instance.sendMessage(coupleId, e.value), ok: 'Sent'),
              ),
          ]),
        ]),
      );
}
