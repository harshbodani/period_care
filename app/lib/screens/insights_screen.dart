import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../core/cycle_engine.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../services/providers.dart';
import '../widgets/common.dart';

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final periods = ref.watch(periodsProvider).valueOrNull ?? const <PeriodEntry>[];
    final stats = ref.watch(ownStatsProvider);
    final logs = ref.watch(recentLogsProvider).valueOrNull ?? const <DailyLog>[];
    final premium = ref.watch(isPremiumProvider).valueOrNull ?? false;

    // Cycle lengths oldest -> newest (free tier shows the last 6 cycles).
    final sorted = [...periods]..sort((a, b) => a.start.compareTo(b.start));
    var lengths = <int>[];
    for (var i = 1; i < sorted.length; i++) {
      lengths.add(diffDays(sorted[i].start, sorted[i - 1].start));
    }
    if (!premium && lengths.length > Entitlements.freeHistoryCycles) {
      lengths = lengths.sublist(lengths.length - Entitlements.freeHistoryCycles);
    }

    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('Insights', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _stat('Average cycle', '${stats.avgCycle} days')),
        const SizedBox(width: 12),
        Expanded(child: _stat('Average period', '${stats.avgPeriod} days')),
      ]),
      const SizedBox(height: 12),
      SoftCard(
        child: Row(children: [
          const Icon(Icons.timeline, color: Pc.rose),
          const SizedBox(width: 12),
          Expanded(child: Text(_regularityText(stats))),
          EstimateBadge(confidence: stats.confidence),
        ]),
      ),
      const SectionTitle('Cycle length by cycle'),
      SoftCard(
        child: SizedBox(
          height: 180,
          child: lengths.isEmpty
              ? const Center(child: Text('Log at least two periods to see this chart.'))
              : BarChart(BarChartData(
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(), rightTitles: const AxisTitles(),
                    leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 28)),
                    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, getTitlesWidget: (v, m) => Text('${v.toInt() + 1}', style: const TextStyle(fontSize: 10)))),
                  ),
                  barGroups: [
                    for (var i = 0; i < lengths.length; i++)
                      BarChartGroupData(x: i, barRods: [BarChartRodData(toY: lengths[i].toDouble(), color: Pc.rose, width: 16, borderRadius: BorderRadius.circular(6))]),
                  ],
                )),
        ),
      ),
      if (!premium && sorted.length > Entitlements.freeHistoryCycles + 1) ...[
        const SizedBox(height: 10),
        const PremiumGate(feature: 'extended_history', child: SizedBox.shrink()),
      ],
      const SectionTitle('Symptom patterns'),
      _symptomSummary(logs, premium, periods, stats),
      const SectionTitle('Monthly summary'),
      _monthly(periods, logs),
      const SectionTitle('Reports'),
      SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Share a symptom history with a healthcare provider. This is exported only by you; it is never sent to your partner automatically.'),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Share.share(_report(periods, logs, stats, detailed: false), subject: 'Period Care summary'),
            icon: const Icon(Icons.ios_share),
            label: const Text('Export basic summary'),
          ),
          const SizedBox(height: 8),
          PremiumGate(
            feature: 'detailed_reports',
            child: OutlinedButton.icon(
              onPressed: () => Share.share(_report(periods, logs, stats, detailed: true), subject: 'Period Care detailed report'),
              icon: const Icon(Icons.description_outlined),
              label: const Text('Export detailed report (CSV)'),
            ),
          ),
        ]),
      ),
      const Disclaimer('Patterns shown are observational, drawn only from what you logged. They are not diagnoses.'),
    ]);
  }

  Widget _stat(String label, String value) => SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Pc.mist)),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        ]),
      );

  String _regularityText(CycleStats s) => switch (s.regularity) {
        'regular' => 'Your recorded cycles have been fairly consistent.',
        'somewhat_variable' => 'Your recorded cycles vary somewhat. That is common.',
        'irregular' => 'Your recorded cycles vary a lot. Predictions will be less certain. A clinician can help if this worries you.',
        _ => 'Not enough history yet. Estimates improve as you log more cycles.',
      };

  Widget _symptomSummary(List<DailyLog> logs, bool premium, List<PeriodEntry> periods, CycleStats stats) {
    final counts = <String, List<int>>{};
    for (final l in logs) {
      for (final s in l.symptoms) {
        counts.putIfAbsent(s.type, () => []).add(s.intensity);
      }
    }
    if (counts.isEmpty) return const SoftCard(child: Text('Log symptoms to see frequency and intensity here.'));
    final top = counts.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
    return Column(children: [
      SoftCard(
        child: Column(children: [
          for (final e in top.take(premium ? 8 : 3))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text(e.key)),
                Text('${e.value.length} days · avg ${(e.value.reduce((a, b) => a + b) / e.value.length).toStringAsFixed(1)}/10'),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      PremiumGate(feature: 'advanced_trends', child: _phaseCorrelation(logs, periods, stats)),
    ]);
  }

  /// Observational only: for each symptom, the share of its logged days that fall in each estimated phase.
  /// Each logged day is assigned using the most recent recorded period start on or before that day.
  Widget _phaseCorrelation(List<DailyLog> logs, List<PeriodEntry> periods, CycleStats stats) {
    final starts = periods.map((p) => p.start).toList()..sort();
    final byType = <String, Map<String, int>>{};
    var placed = 0;
    for (final l in logs) {
      final prior = starts.where((s) => s.compareTo(l.date) <= 0).toList();
      if (prior.isEmpty || l.symptoms.isEmpty) continue;
      final ph = CycleEngine.phaseFor(
          l.date,
          CycleStats(lastStart: prior.last, avgCycle: stats.avgCycle, avgPeriod: stats.avgPeriod, spread: stats.spread,
              cyclesUsed: stats.cyclesUsed, confidence: stats.confidence, regularity: stats.regularity));
      if (ph == null || ph.cycleDay > stats.avgCycle + 10) continue; // skip days far past any plausible cycle
      placed++;
      for (final s in l.symptoms) {
        final m = byType.putIfAbsent(s.type, () => {});
        m[ph.phase] = (m[ph.phase] ?? 0) + 1;
      }
    }
    if (placed < 10) {
      return const SoftCard(child: Text('Phase patterns appear once you have logged symptoms on at least 10 days across a few cycles.'));
    }
    final rows = byType.entries.where((e) => e.value.values.reduce((a, b) => a + b) >= 4).toList();
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Where symptoms were logged in your cycle', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        if (rows.isEmpty) const Text('Not enough repeated symptoms yet.'),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Builder(builder: (_) {
              final total = r.value.values.reduce((a, b) => a + b);
              final parts = r.value.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
              return Text('${r.key}: ${parts.map((p) => '${(p.value * 100 / total).round()}% ${Pc.phaseLabel(p.key).toLowerCase()}').join(', ')}');
            }),
          ),
        const Disclaimer('Observational only, based on estimated phases and what you chose to log. Not a cause and not a diagnosis.'),
      ]),
    );
  }

  Widget _monthly(List<PeriodEntry> periods, List<DailyLog> logs) {
    final now = DateTime.now();
    final prefix = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final monthLogs = logs.where((l) => l.date.startsWith(prefix)).toList();
    final days = monthLogs.length;
    final symptomDays = monthLogs.where((l) => l.symptoms.isNotEmpty).length;
    final sleeps = monthLogs.where((l) => l.sleepHours != null).map((l) => l.sleepHours!).toList();
    final avgSleep = sleeps.isEmpty ? null : sleeps.reduce((a, b) => a + b) / sleeps.length;
    return SoftCard(
      child: Text('This month: $days day${days == 1 ? '' : 's'} logged, $symptomDays with symptoms'
          '${avgSleep == null ? '' : ', average sleep ${avgSleep.toStringAsFixed(1)} h'}.'),
    );
  }

  String _report(List<PeriodEntry> periods, List<DailyLog> logs, CycleStats stats, {required bool detailed}) {
    final b = StringBuffer()
      ..writeln('Period Care summary (self-reported; estimates are not diagnoses)')
      ..writeln('Average cycle: ${stats.avgCycle} days; average period: ${stats.avgPeriod} days; regularity: ${stats.regularity}')
      ..writeln();
    if (!detailed) {
      for (final p in periods.take(6)) {
        b.writeln('Period: ${p.start} to ${p.end ?? 'ongoing'} (${p.flow})');
      }
      return b.toString();
    }
    b.writeln('date,symptom,category,intensity,mood,sleep_hours,flow');
    for (final l in logs.reversed) {
      if (l.symptoms.isEmpty) {
        b.writeln('${l.date},,,,${l.mood ?? ''},${l.sleepHours ?? ''},${l.flow ?? ''}');
      }
      for (final s in l.symptoms) {
        b.writeln('${l.date},${s.type},${s.category},${s.intensity},${l.mood ?? ''},${l.sleepHours ?? ''},${l.flow ?? ''}');
      }
    }
    b.writeln();
    for (final p in periods) {
      b.writeln('period,${p.start},${p.end ?? ''},${p.flow}');
    }
    return b.toString(); // journal text is intentionally never exported in reports
  }
}
