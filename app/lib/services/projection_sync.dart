import '../core/cycle_engine.dart';
import '../models/models.dart';

/// Builds the partner-visible view from her private data and HER consent. Port of reference/lib/projection.js.
/// Only fields whose consent flag is on are included; Firestore rules also refuse any other field.
/// Returns {'fields': {...}, 'unavailable': [...]}.
Map<String, dynamic> buildProjection(
  Consent c, {
  required List<PeriodEntry> periods,
  required String today,
  required bool periodActive,
  required List<SymptomEntry> symptomsToday,
  required String? moodToday,
  required Map<String, dynamic> comfort,
}) {
  final stats = CycleEngine.analyze(periods.map((p) => PeriodSpan(p.start, p.end)).toList());
  final next = CycleEngine.predictNext(stats);
  final ph = stats.lastStart == null ? null : CycleEngine.phaseFor(today, stats);

  final fields = <String, dynamic>{};
  final unavailable = <String>[];
  void gate(String flag, String key, dynamic Function() value) {
    if (c.on(flag)) {
      fields[key] = value();
    } else {
      unavailable.add(key);
    }
  }

  gate('shareNextPeriod', 'nextPeriod', () => {
        'estimatedDate': next,
        'daysUntil': next == null ? null : diffDays(next, today),
        'isEstimate': true,
        'confidence': stats.confidence,
      });
  gate('sharePhase', 'phase', () => ph == null ? null : {'cycleDay': ph.cycleDay, 'phase': ph.phase, 'isEstimate': true});
  gate('sharePeriodStatus', 'periodStatus', () => {'onPeriod': periodActive});
  gate('shareFertileWindow', 'fertileWindow', () => ph == null
      ? null
      : {
          'start': ph.fertileStart,
          'end': ph.fertileEnd,
          'ovulation': ph.ovulationDate,
          'isEstimate': true,
          'note': 'Estimate only. Not contraception.',
        });
  gate('shareSymptoms', 'symptoms', () => symptomsToday
      .where((s) => c.symptomCategories.contains(s.category))
      .map((s) => {'category': s.category, 'type': s.type, 'intensity': s.intensity})
      .toList());
  gate('shareMood', 'mood', () => moodToday == null ? null : {'mood': moodToday});
  gate('sharePreferences', 'preferences', () => {
        for (final f in c.preferenceFields)
          if (comfort.containsKey(f)) f: comfort[f],
      });
  return {'fields': fields, 'unavailable': unavailable};
}
