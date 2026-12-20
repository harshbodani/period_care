import 'package:flutter_test/flutter_test.dart';
import 'package:period_care/core/cycle_engine.dart';
import 'package:period_care/models/models.dart';
import 'package:period_care/services/projection_sync.dart';
import 'package:period_care/services/reminders.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

// Same scenarios as reference/test/logic.test.js (which passes), so the Dart port stays faithful.
const regular = [
  PeriodSpan('2026-06-01', '2026-06-05'),
  PeriodSpan('2026-06-29', '2026-07-03'),
  PeriodSpan('2026-07-27', '2026-07-31'),
  PeriodSpan('2026-08-24', '2026-08-28'),
];

void main() {
  late tz.Location loc;
  late CycleStats stats;
  final now = DateTime.utc(2026, 9, 1);

  setUpAll(() {
    tzdata.initializeTimeZones();
    loc = tz.getLocation('Asia/Kolkata');
    stats = CycleEngine.analyze(regular);
  });

  test('own reminders: pre-period heads-ups at the chosen local time, discreet wording by default', () {
    final plan = planOwnReminders(stats: stats, prefs: const NotificationPrefs(), loc: loc, now: now);
    final pre3 = plan.firstWhere((r) => r.type == 'pre3');
    expect(pre3.at, tz.TZDateTime(loc, 2026, 9, 18, 9));
    expect(pre3.body, 'Check-in reminder');
    expect(plan.where((r) => r.type == 'pre1' || r.type == 'preDay').length, 2);
  });

  test('explicit wording only when discreet mode is off', () {
    final plan = planOwnReminders(stats: stats, prefs: const NotificationPrefs(discreet: false), loc: loc, now: now);
    expect(plan.firstWhere((r) => r.type == 'pre3').body, contains('estimate'));
  });

  test('opt-in reminders (luteal, ovulation, logging, late) appear only when enabled', () {
    final off = planOwnReminders(stats: stats, prefs: const NotificationPrefs(), loc: loc, now: now);
    for (final t in ['luteal', 'ovulation', 'periodEnd', 'logPeriod', 'late', 'logSymptoms']) {
      expect(off.any((r) => r.type == t), false, reason: t);
    }
    final on = planOwnReminders(
      stats: stats,
      prefs: const NotificationPrefs(luteal: true, ovulation: true, periodLogging: true, symptomLogging: true),
      loc: loc,
      now: now,
    );
    for (final t in ['luteal', 'ovulation', 'logPeriod', 'late', 'logSymptoms']) {
      expect(on.any((r) => r.type == t), true, reason: t);
    }
  });

  test('quiet hours defer delivery to the end of the quiet window (overnight)', () {
    final plan = planOwnReminders(stats: stats, prefs: const NotificationPrefs(time: '23:30'), loc: loc, now: now);
    expect(plan.firstWhere((r) => r.type == 'pre3').at, tz.TZDateTime(loc, 2026, 9, 19, 7));
    final early = planOwnReminders(stats: stats, prefs: const NotificationPrefs(time: '03:00'), loc: loc, now: now);
    expect(early.firstWhere((r) => r.type == 'pre3').at, tz.TZDateTime(loc, 2026, 9, 18, 7));
    final noon = planOwnReminders(stats: stats, prefs: const NotificationPrefs(time: '12:00'), loc: loc, now: now);
    expect(noon.firstWhere((r) => r.type == 'pre3').at, tz.TZDateTime(loc, 2026, 9, 18, 12));
  });

  test('past reminders are skipped and no history means no reminders', () {
    final late = planOwnReminders(stats: stats, prefs: const NotificationPrefs(), loc: loc, now: DateTime.utc(2026, 9, 20));
    expect(late.any((r) => r.type == 'pre3'), false);
    expect(planOwnReminders(stats: null, prefs: const NotificationPrefs(), loc: loc, now: now), isEmpty);
  });

  test('partner reminders need her permission and only cover the period heads-up', () {
    final denied = planPartnerReminders(
        sharedNextDate: '2026-09-21', shePermitsExpectedAlerts: false, prefs: const NotificationPrefs(), loc: loc, now: now);
    expect(denied, isEmpty);
    final noDate = planPartnerReminders(
        sharedNextDate: null, shePermitsExpectedAlerts: true, prefs: const NotificationPrefs(), loc: loc, now: now);
    expect(noDate, isEmpty);
    final ok = planPartnerReminders(
        sharedNextDate: '2026-09-21', shePermitsExpectedAlerts: true, prefs: const NotificationPrefs(luteal: true, periodLogging: true), loc: loc, now: now);
    expect(ok.map((r) => r.type).toSet(), {'pre3', 'pre1', 'preDay'});
  });

  group('projection', () {
    final periods = [
      for (final p in regular) PeriodEntry(id: '', start: p.start, end: p.end),
    ];
    Map<String, dynamic> build(Consent c) => buildProjection(
          c,
          periods: periods,
          today: '2026-09-10',
          periodActive: false,
          symptomsToday: const [SymptomEntry('physical', 'Cramps', 6), SymptomEntry('emotional', 'Anxiety', 4)],
          moodToday: 'Calm',
          comfort: const {'snacks': 'dark chocolate', 'heating': 'heating pad', 'dislikes': 'private'},
        );

    test('nothing is shared by default', () {
      final r = build(const Consent());
      expect(r['fields'], isEmpty);
      expect(r['unavailable'], containsAll(['nextPeriod', 'symptoms', 'mood', 'preferences']));
    });

    test('only consented fields, categories and preferences leak through', () {
      final r = build(const Consent(
        flags: {'shareNextPeriod': true, 'shareSymptoms': true, 'sharePreferences': true},
        symptomCategories: ['physical'],
        preferenceFields: ['snacks', 'heating'],
      ));
      final f = r['fields'] as Map<String, dynamic>;
      expect((f['nextPeriod'] as Map)['estimatedDate'], '2026-09-21');
      expect((f['nextPeriod'] as Map)['isEstimate'], true);
      expect((f['symptoms'] as List).length, 1);
      expect((f['symptoms'] as List).first['type'], 'Cramps');
      expect((f['preferences'] as Map).keys.toSet(), {'snacks', 'heating'});
      expect(f.containsKey('mood'), false);
      expect(f.containsKey('phase'), false);
      expect(f.toString().contains('Anxiety'), false);
      expect(f.toString().contains('private'), false);
    });
  });
}
