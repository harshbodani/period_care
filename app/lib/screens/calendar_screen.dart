import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../core/cycle_engine.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/backend.dart';
import '../services/providers.dart';
import '../widgets/common.dart';
import 'log_screen.dart';

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});
  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime _focused = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final periods = ref.watch(periodsProvider).valueOrNull ?? const <PeriodEntry>[];
    final stats = ref.watch(ownStatsProvider);

    // Recorded period days (solid) vs estimated days (light).
    final recorded = <String>{};
    for (final p in periods) {
      final end = p.end ?? addDays(p.start, stats.avgPeriod - 1);
      for (var d = p.start; d.compareTo(end) <= 0; d = addDays(d, 1)) {
        recorded.add(d);
      }
    }
    final estPeriod = <String>{};
    final estFertile = <String>{};
    final next = CycleEngine.predictNext(stats);
    if (next != null) {
      for (var i = 0; i < stats.avgPeriod; i++) {
        estPeriod.add(addDays(next, i));
      }
      final ph = CycleEngine.phaseFor(stats.lastStart!, stats)!;
      var d = ph.fertileStart;
      while (d.compareTo(ph.fertileEnd) <= 0) {
        estFertile.add(d);
        d = addDays(d, 1);
      }
      // next cycle's fertile window too
      final nextStats = CycleStats(
          lastStart: next, avgCycle: stats.avgCycle, avgPeriod: stats.avgPeriod, spread: stats.spread,
          cyclesUsed: stats.cyclesUsed, confidence: stats.confidence, regularity: stats.regularity);
      final ph2 = CycleEngine.phaseFor(next, nextStats)!;
      d = ph2.fertileStart;
      while (d.compareTo(ph2.fertileEnd) <= 0) {
        estFertile.add(d);
        d = addDays(d, 1);
      }
    }

    BoxDecoration dot(Color c, {bool solid = true}) =>
        BoxDecoration(color: solid ? c : c.withOpacity(0.25), shape: BoxShape.circle, border: solid ? null : Border.all(color: c, width: 1.2));

    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(child: Text('Calendar', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700))),
        IconButton(
          tooltip: 'Add or correct a past period',
          onPressed: () => _editPeriod(context, null),
          icon: const Icon(Icons.add_circle_outline),
        ),
      ]),
      SoftCard(
        padding: const EdgeInsets.all(8),
        child: TableCalendar(
          firstDay: DateTime.utc(2015),
          lastDay: DateTime.utc(2035),
          focusedDay: _focused,
          startingDayOfWeek: StartingDayOfWeek.monday,
          headerStyle: const HeaderStyle(formatButtonVisible: false, titleCentered: true),
          onPageChanged: (d) => _focused = d,
          onDaySelected: (d, f) => Navigator.push(context, MaterialPageRoute(builder: (_) => LogScreen(date: fmtDate(d)))),
          calendarBuilders: CalendarBuilders(
            defaultBuilder: (c, d, f) => _cell(d, recorded, estPeriod, estFertile, dot),
            todayBuilder: (c, d, f) => _cell(d, recorded, estPeriod, estFertile, dot, today: true),
            outsideBuilder: (c, d, f) => Opacity(opacity: 0.35, child: _cell(d, recorded, estPeriod, estFertile, dot)),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 16, runSpacing: 6, children: [
        _key(dot(Pc.rose), 'Recorded period'),
        _key(dot(Pc.rose, solid: false), 'Estimated period'),
        _key(dot(Pc.amber, solid: false), 'Estimated fertile window'),
      ]),
      const Disclaimer(kCycleDisclaimer),
      const SectionTitle('Period history'),
      if (periods.isEmpty) const Text('No periods logged yet.'),
      for (final p in periods.take(12))
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SoftCard(
            onTap: () => _editPeriod(context, p),
            child: Row(children: [
              const Icon(Icons.water_drop, color: Pc.rose, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text('${DateFormat.yMMMd().format(parseDate(p.start))}'
                    '${p.end == null ? ' (ongoing)' : ' to ${DateFormat.MMMd().format(parseDate(p.end!))}'}'),
              ),
              Text(p.flow, style: const TextStyle(fontSize: 12)),
              const Icon(Icons.chevron_right),
            ]),
          ),
        ),
    ]);
  }

  Widget _key(BoxDecoration deco, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 14, height: 14, decoration: deco),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12)),
      ]);

  Widget _cell(DateTime d, Set<String> rec, Set<String> estP, Set<String> estF, BoxDecoration Function(Color, {bool solid}) dot,
      {bool today = false}) {
    final k = fmtDate(d);
    BoxDecoration? deco;
    Color text = Pc.plum;
    if (rec.contains(k)) {
      deco = dot(Pc.rose);
      text = Colors.white;
    } else if (estP.contains(k)) {
      deco = dot(Pc.rose, solid: false);
    } else if (estF.contains(k)) {
      deco = dot(Pc.amber, solid: false);
    }
    return Container(
      margin: const EdgeInsets.all(4),
      alignment: Alignment.center,
      decoration: deco ?? (today ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Pc.plum.withOpacity(0.5))) : null),
      child: Text('${d.day}', style: TextStyle(color: text, fontWeight: today ? FontWeight.w800 : FontWeight.w500)),
    );
  }

  Future<void> _editPeriod(BuildContext context, PeriodEntry? p) async {
    var start = p?.start ?? fmtDate(DateTime.now());
    String? end = p?.end;
    var flow = p?.flow ?? 'medium';
    var spotting = p?.spotting ?? false;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.of(c).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p == null ? 'Add a period' : 'Edit period', style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 12),
            ListTile(
              title: const Text('Start'),
              trailing: Text(DateFormat.yMMMd().format(parseDate(start))),
              onTap: () async {
                final d = await showDatePicker(context: c, initialDate: parseDate(start), firstDate: DateTime(2015), lastDate: DateTime.now());
                if (d != null) set(() => start = fmtDate(d));
              },
            ),
            ListTile(
              title: const Text('End'),
              trailing: Text(end == null ? 'Not set' : DateFormat.yMMMd().format(parseDate(end!))),
              onTap: () async {
                final d = await showDatePicker(
                    context: c, initialDate: parseDate(end ?? start), firstDate: parseDate(start), lastDate: DateTime.now());
                if (d != null) set(() => end = fmtDate(d));
              },
            ),
            Wrap(spacing: 8, children: [
              for (final f in ['light', 'medium', 'heavy'])
                ChoiceChip(label: Text(f), selected: flow == f, onSelected: (_) => set(() => flow = f)),
            ]),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Spotting'), value: spotting, onChanged: (v) => set(() => spotting = v)),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () async {
                Navigator.pop(c);
                await runGuarded(context, () => Backend.instance.savePeriod(PeriodEntry(id: p?.id ?? '', start: start, end: end, flow: flow, spotting: spotting)),
                    ok: 'Saved. Estimates updated.');
              },
              child: const Text('Save'),
            ),
            if (p != null)
              TextButton(
                onPressed: () async {
                  Navigator.pop(c);
                  await runGuarded(context, () => Backend.instance.deletePeriod(p.id), ok: 'Deleted');
                },
                child: const Text('Delete this entry'),
              ),
          ]),
        ),
      ),
    );
  }
}
