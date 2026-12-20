/// On-device cycle estimation. Mirrors functions/lib/cycle.js so the app and the server
/// agree. Everything here is an ESTIMATE: not contraception, not a pregnancy test, not a diagnosis.
library;

import 'dart:math';

const int kDefaultCycle = 28;
const int kDefaultPeriod = 5;

DateTime parseDate(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime.utc(p[0], p[1], p[2]);
}

String fmtDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String addDays(String d, int n) => fmtDate(parseDate(d).add(Duration(days: n)));
int diffDays(String a, String b) => parseDate(a).difference(parseDate(b)).inDays;

class PeriodSpan {
  final String start;
  final String? end;
  const PeriodSpan(this.start, [this.end]);
}

class CycleStats {
  final String? lastStart;
  final int avgCycle;
  final int avgPeriod;
  final double spread;
  final int cyclesUsed;
  final String confidence; // low | medium | high
  final String regularity; // unknown | regular | somewhat_variable | irregular
  const CycleStats({
    required this.lastStart,
    required this.avgCycle,
    required this.avgPeriod,
    required this.spread,
    required this.cyclesUsed,
    required this.confidence,
    required this.regularity,
  });
}

class PhaseInfo {
  final int cycleDay;
  final String phase; // menstrual | follicular | ovulation | luteal
  final int overdueDays;
  final String ovulationDate;
  final String fertileStart;
  final String fertileEnd;
  final String lutealStart;
  const PhaseInfo({
    required this.cycleDay,
    required this.phase,
    required this.overdueDays,
    required this.ovulationDate,
    required this.fertileStart,
    required this.fertileEnd,
    required this.lutealStart,
  });
}

class CycleEngine {
  static double _mean(List<num> xs) => xs.fold<num>(0, (a, b) => a + b) / xs.length;
  static double _std(List<num> xs) {
    if (xs.length < 2) return 0;
    final m = _mean(xs);
    return sqrt(_mean(xs.map((x) => (x - m) * (x - m)).toList()));
  }

  /// Uses up to the last 6 plausible cycle lengths (15..60 days); outliers are ignored
  /// rather than forcing a fixed length. Falls back to defaults with low confidence.
  static CycleStats analyze(List<PeriodSpan> periods) {
    final sorted = [...periods]..sort((a, b) => a.start.compareTo(b.start));
    final gaps = <int>[];
    for (var i = 1; i < sorted.length; i++) {
      gaps.add(diffDays(sorted[i].start, sorted[i - 1].start));
    }
    var plausible = gaps.where((g) => g >= 15 && g <= 60).toList();
    if (plausible.length > 6) plausible = plausible.sublist(plausible.length - 6);

    var durations = sorted
        .where((p) => p.end != null)
        .map((p) => diffDays(p.end!, p.start) + 1)
        .where((n) => n >= 1 && n <= 14)
        .toList();
    if (durations.length > 6) durations = durations.sublist(durations.length - 6);

    final avgCycle = plausible.isEmpty ? kDefaultCycle : _mean(plausible).round();
    final avgPeriod = durations.isEmpty ? kDefaultPeriod : _mean(durations).round();
    final spread = _std(plausible);

    var confidence = 'low';
    if (plausible.length >= 3 && spread <= 3) {
      confidence = 'high';
    } else if (plausible.length >= 2 && spread <= 6) {
      confidence = 'medium';
    }
    final regularity = plausible.length < 2
        ? 'unknown'
        : spread <= 3
            ? 'regular'
            : spread <= 7
                ? 'somewhat_variable'
                : 'irregular';

    return CycleStats(
      lastStart: sorted.isEmpty ? null : sorted.last.start,
      avgCycle: avgCycle,
      avgPeriod: avgPeriod,
      spread: (spread * 10).round() / 10,
      cyclesUsed: plausible.length,
      confidence: confidence,
      regularity: regularity,
    );
  }

  static String? predictNext(CycleStats s) =>
      s.lastStart == null ? null : addDays(s.lastStart!, s.avgCycle);

  static PhaseInfo? phaseFor(String date, CycleStats s) {
    if (s.lastStart == null) return null;
    final cycleDay = diffDays(date, s.lastStart!) + 1;
    if (cycleDay < 1) return null;
    final ovDay = max(s.avgPeriod + 1, s.avgCycle - 14);
    String phase;
    if (cycleDay <= s.avgPeriod) {
      phase = 'menstrual';
    } else if (cycleDay < ovDay - 1) {
      phase = 'follicular';
    } else if (cycleDay <= ovDay + 1) {
      phase = 'ovulation';
    } else {
      phase = 'luteal';
    }
    return PhaseInfo(
      cycleDay: cycleDay,
      phase: phase,
      // Day avgCycle+1 is the predicted start, so that day is 0 days late.
      overdueDays: max(0, cycleDay - s.avgCycle - 1),
      ovulationDate: addDays(s.lastStart!, ovDay - 1),
      fertileStart: addDays(s.lastStart!, ovDay - 1 - 5),
      fertileEnd: addDays(s.lastStart!, ovDay - 1 + 1),
      lutealStart: addDays(s.lastStart!, ovDay + 1),
    );
  }

  /// One-tap "started earlier / later" correction.
  static String adjustStart(String currentStart, int deltaDays) => addDays(currentStart, deltaDays);

  /// Solo mode: partner enters last start + average length manually. Always labelled manual.
  static CycleStats manual(String lastStart, int avgCycle, {int avgPeriod = kDefaultPeriod}) => CycleStats(
        lastStart: lastStart,
        avgCycle: avgCycle.clamp(15, 60),
        avgPeriod: avgPeriod,
        spread: 0,
        cyclesUsed: 0,
        confidence: 'low',
        regularity: 'unknown',
      );
}
