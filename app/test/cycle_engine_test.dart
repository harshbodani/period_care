import 'package:flutter_test/flutter_test.dart';
import 'package:period_care/core/cycle_engine.dart';

// Same scenarios as functions/test/logic.test.js, so server and app stay in agreement.
const regular = [
  PeriodSpan('2026-06-01', '2026-06-05'),
  PeriodSpan('2026-06-29', '2026-07-03'),
  PeriodSpan('2026-07-27', '2026-07-31'),
  PeriodSpan('2026-08-24', '2026-08-28'),
];

void main() {
  test('regular history -> 28 day cycle, high confidence', () {
    final s = CycleEngine.analyze(regular);
    expect(s.avgCycle, 28);
    expect(s.avgPeriod, 5);
    expect(s.confidence, 'high');
    expect(s.regularity, 'regular');
    expect(CycleEngine.predictNext(s), '2026-09-21');
  });

  test('no history -> defaults, low confidence, no prediction', () {
    final s = CycleEngine.analyze([]);
    expect(s.avgCycle, 28);
    expect(s.confidence, 'low');
    expect(CycleEngine.predictNext(s), isNull);
  });

  test('implausible gaps are ignored, irregular cycles are not forced to 28', () {
    final s = CycleEngine.analyze(const [
      PeriodSpan('2026-01-01'),
      PeriodSpan('2026-02-05'),
      PeriodSpan('2026-02-25'),
      PeriodSpan('2026-06-20'),
      PeriodSpan('2026-07-30'),
    ]);
    expect(s.cyclesUsed, 3);
    expect(s.confidence, isNot('high'));
  });

  test('phases and fertile window', () {
    final s = CycleEngine.analyze(regular);
    expect(CycleEngine.phaseFor('2026-08-24', s)!.phase, 'menstrual');
    expect(CycleEngine.phaseFor('2026-08-24', s)!.ovulationDate, '2026-09-06');
    expect(CycleEngine.phaseFor('2026-09-06', s)!.phase, 'ovulation');
    expect(CycleEngine.phaseFor('2026-08-31', s)!.phase, 'follicular');
    expect(CycleEngine.phaseFor('2026-09-12', s)!.phase, 'luteal');
  });

  test('overdue is 0 on the predicted day and counts up after', () {
    final s = CycleEngine.analyze(regular);
    expect(CycleEngine.phaseFor('2026-09-21', s)!.overdueDays, 0);
    expect(CycleEngine.phaseFor('2026-09-25', s)!.overdueDays, 4);
  });

  test('one-tap adjustment and manual solo mode', () {
    expect(CycleEngine.adjustStart('2026-08-24', -2), '2026-08-22');
    expect(CycleEngine.adjustStart('2026-08-24', 3), '2026-08-27');
    final m = CycleEngine.manual('2026-08-24', 30);
    expect(CycleEngine.predictNext(m), '2026-09-23');
    expect(m.confidence, 'low');
  });
}
