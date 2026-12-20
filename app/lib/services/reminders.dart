import 'package:timezone/timezone.dart' as tz;

import '../core/cycle_engine.dart';
import '../models/models.dart';

/// A reminder the phone will schedule locally (no server, no push).
class PlannedReminder {
  final String type;
  final tz.TZDateTime at;
  final String body;
  const PlannedReminder(this.type, this.at, this.body);
}

const _explicit = <String, String>{
  'pre3': 'Period expected in about 3 days (estimate).',
  'pre1': 'Period expected tomorrow (estimate).',
  'preDay': 'Period estimated to start today.',
  'luteal': 'A new phase may be starting (estimate).',
  'ovulation': 'Estimated fertile window begins. This is an estimate and not contraception.',
  'periodEnd': 'Period is expected to end around now.',
  'logPeriod': 'Has your period started? You can log it when you are ready.',
  'late': 'Your period may be later than estimated. Cycles vary, and you can talk to a clinician if you are worried.',
  'logSymptoms': 'Time for a quick log.',
};
const _discreet = 'Check-in reminder';

int _mins(String t) {
  final p = t.split(':').map(int.parse).toList();
  return p[0] * 60 + p[1];
}

tz.TZDateTime _at(String date, String time, tz.Location loc) {
  final d = parseDate(date);
  final m = _mins(time);
  return tz.TZDateTime(loc, d.year, d.month, d.day, m ~/ 60, m % 60);
}

/// If [when] falls inside quiet hours, move it to the end of quiet hours (handles overnight windows).
tz.TZDateTime applyQuietHours(tz.TZDateTime when, NotificationPrefs p) {
  final s = _mins(p.quietStart), e = _mins(p.quietEnd);
  if (s == e) return when;
  final m = when.hour * 60 + when.minute;
  final inQuiet = s <= e ? (m >= s && m < e) : (m >= s || m < e);
  if (!inQuiet) return when;
  final nextDay = s > e && m >= s;
  final base = nextDay ? tz.TZDateTime(when.location, when.year, when.month, when.day + 1) : when;
  return tz.TZDateTime(when.location, base.year, base.month, base.day, e ~/ 60, e % 60);
}

/// Her own reminders, from her recorded history (or a supporter's manual solo estimate).
List<PlannedReminder> planOwnReminders({
  required CycleStats? stats,
  required NotificationPrefs prefs,
  required tz.Location loc,
  required DateTime now,
}) {
  if (stats == null || stats.lastStart == null) return const [];
  final next = CycleEngine.predictNext(stats)!;
  final ph = CycleEngine.phaseFor(stats.lastStart!, stats)!;
  final nowTz = tz.TZDateTime.from(now, loc);
  final today = fmtDate(nowTz);

  final ev = <({String type, String date, bool on})>[
    (type: 'pre3', date: addDays(next, -3), on: prefs.preHeadsUp),
    (type: 'pre1', date: addDays(next, -1), on: prefs.preHeadsUp),
    (type: 'preDay', date: next, on: prefs.preHeadsUp),
    (type: 'luteal', date: ph.lutealStart, on: prefs.luteal),
    (type: 'ovulation', date: ph.fertileStart, on: prefs.ovulation),
    (type: 'periodEnd', date: addDays(stats.lastStart!, stats.avgPeriod), on: prefs.periodEnd),
    // Opt-in, owner only. Dropped automatically the next time a period is logged (re-planned).
    (type: 'logPeriod', date: addDays(next, 2), on: prefs.periodLogging),
    (type: 'late', date: addDays(next, 7), on: prefs.periodLogging),
    for (var i = 1; i <= 7; i++) (type: 'logSymptoms', date: addDays(today, i), on: prefs.symptomLogging),
  ];
  return _build(ev, prefs, loc, nowTz);
}

/// The supporter's reminders from what she SHARES: only the pre-period heads-ups, and only if she allowed
/// partner notifications about the expected period.
List<PlannedReminder> planPartnerReminders({
  required String? sharedNextDate,
  required bool shePermitsExpectedAlerts,
  required NotificationPrefs prefs,
  required tz.Location loc,
  required DateTime now,
}) {
  if (sharedNextDate == null || !shePermitsExpectedAlerts) return const [];
  final nowTz = tz.TZDateTime.from(now, loc);
  final ev = <({String type, String date, bool on})>[
    (type: 'pre3', date: addDays(sharedNextDate, -3), on: prefs.preHeadsUp),
    (type: 'pre1', date: addDays(sharedNextDate, -1), on: prefs.preHeadsUp),
    (type: 'preDay', date: sharedNextDate, on: prefs.preHeadsUp),
  ];
  return _build(ev, prefs, loc, nowTz);
}

List<PlannedReminder> _build(
    List<({String type, String date, bool on})> events, NotificationPrefs prefs, tz.Location loc, tz.TZDateTime nowTz) {
  final out = <PlannedReminder>[];
  for (final e in events) {
    if (!e.on) continue;
    final when = applyQuietHours(_at(e.date, prefs.time, loc), prefs);
    if (!when.isAfter(nowTz)) continue;
    out.add(PlannedReminder(e.type, when, prefs.discreet ? _discreet : _explicit[e.type]!));
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}
