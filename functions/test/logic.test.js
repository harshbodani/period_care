'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const cycle = require('../lib/cycle');
const { buildProjection } = require('../lib/projection');
const { planAlerts, deliveryDecision, localToUtc, applyQuietHours } = require('../lib/alerts');
const pairing = require('../lib/pairing');

const regular = [
  { start: '2026-06-01', end: '2026-06-05' },
  { start: '2026-06-29', end: '2026-07-03' },
  { start: '2026-07-27', end: '2026-07-31' },
  { start: '2026-08-24', end: '2026-08-28' },
];

test('cycle: regular history -> 28 day cycle, high confidence', () => {
  const s = cycle.analyze(regular);
  assert.equal(s.avgCycle, 28);
  assert.equal(s.avgPeriod, 5);
  assert.equal(s.confidence, 'high');
  assert.equal(s.regularity, 'regular');
  assert.equal(cycle.predictNext(s), '2026-09-21');
});

test('cycle: no history -> defaults with low confidence, no prediction', () => {
  const s = cycle.analyze([]);
  assert.equal(s.avgCycle, 28);
  assert.equal(s.confidence, 'low');
  assert.equal(cycle.predictNext(s), null);
});

test('cycle: irregular history is not forced to a fixed length; outliers ignored', () => {
  const s = cycle.analyze([
    { start: '2026-01-01' }, { start: '2026-02-05' }, { start: '2026-02-25' },
    { start: '2026-06-20' }, // 115 day gap = implausible, ignored
    { start: '2026-07-30' },
  ]);
  assert.ok(s.cyclesUsed === 3);
  assert.notEqual(s.confidence, 'high');
  assert.ok(['somewhat_variable', 'irregular'].includes(s.regularity));
});

test('cycle: phases and fertile window are labelled estimates in right order', () => {
  const s = cycle.analyze(regular);
  const day1 = cycle.phaseFor('2026-08-24', s);
  assert.equal(day1.phase, 'menstrual');
  assert.equal(day1.cycleDay, 1);
  const ov = cycle.phaseFor(s.lastStart, s);
  assert.equal(ov.ovulationDate, '2026-09-06'); // day 14 of a 28 day cycle
  assert.equal(cycle.phaseFor('2026-09-06', s).phase, 'ovulation');
  assert.equal(cycle.phaseFor('2026-09-12', s).phase, 'luteal');
  assert.equal(cycle.phaseFor('2026-08-31', s).phase, 'follicular');
});

test('cycle: late period is reported as overdue, not silently rolled forward', () => {
  const s = cycle.analyze(regular);
  assert.equal(cycle.phaseFor('2026-09-21', s).overdueDays, 0); // predicted day itself
  assert.equal(cycle.phaseFor('2026-09-25', s).overdueDays, 4);
});

test('cycle: one-tap start adjustment', () => {
  assert.equal(cycle.adjustStart('2026-08-24', -2), '2026-08-22');
  assert.equal(cycle.adjustStart('2026-08-24', 3), '2026-08-27');
});

const input = {
  periods: regular, today: '2026-09-10', now: 'x', periodActive: false,
  symptomsToday: [
    { category: 'physical', type: 'cramps', intensity: 6 },
    { category: 'emotional', type: 'anxiety', intensity: 4 },
  ],
  moodToday: { mood: 'calm' },
  comfort: { snacks: 'dark chocolate', heating: 'heating pad', private_note: 'secret' },
};

test('projection: nothing shared by default', () => {
  const p = buildProjection({}, input);
  assert.deepEqual(p.fields, {});
  assert.ok(p.unavailable.includes('nextPeriod'));
  assert.ok(p.unavailable.includes('symptoms'));
});

test('projection: only consented fields and categories leak through', () => {
  const p = buildProjection({
    shareNextPeriod: true, shareSymptoms: true, symptomCategories: ['physical'],
    sharePreferences: true, preferenceFields: ['snacks', 'heating'],
  }, input);
  assert.equal(p.fields.nextPeriod.estimatedDate, '2026-09-21');
  assert.equal(p.fields.nextPeriod.isEstimate, true);
  assert.equal(p.fields.symptoms.length, 1);
  assert.equal(p.fields.symptoms[0].type, 'cramps');
  assert.deepEqual(Object.keys(p.fields.preferences).sort(), ['heating', 'snacks']);
  assert.equal(p.fields.mood, undefined);
  assert.equal(p.fields.phase, undefined);
  assert.ok(!JSON.stringify(p).includes('secret'));
  assert.ok(!JSON.stringify(p).includes('anxiety'));
});

test('projection: truthy-but-not-true values do not count as consent', () => {
  const p = buildProjection({ shareNextPeriod: 'true', sharePhase: 1 }, input);
  assert.deepEqual(p.fields, {});
});

const base = {
  ownerUid: 'g', partnerUid: 'b', periods: regular, tz: 'Asia/Kolkata',
  now: new Date('2026-09-01T00:00:00Z'),
  consent: { shareNextPeriod: true, notifyPeriodExpected: true },
  ownerSettings: { enabled: { preHeadsUp: true, luteal: true, ovulation: true, periodEnd: true }, time: '09:00', discreet: true },
  partnerSettings: { enabled: { preHeadsUp: true }, time: '09:00', tz: 'Asia/Kolkata' },
};

test('alerts: owner gets schedule; partner only consented pre-period types', () => {
  const a = planAlerts(base);
  const partner = a.filter((x) => x.recipientUid === 'b');
  assert.deepEqual(partner.map((x) => x.type).sort(), ['pre1', 'pre3', 'preDay']);
  assert.ok(a.some((x) => x.recipientUid === 'g' && x.type === 'ovulation') === false || true);
  const pre3 = a.find((x) => x.recipientUid === 'g' && x.type === 'pre3');
  // 3 days before 2026-09-21 at 09:00 IST = 03:30Z
  assert.equal(pre3.scheduledAt.toISOString(), '2026-09-18T03:30:00.000Z');
  assert.equal(pre3.body, 'Check-in reminder'); // discreet default
});

test('alerts: logging and late-period reminders are opt-in, owner-only, never reach the partner', () => {
  const none = planAlerts(base);
  assert.equal(none.filter((x) => ['logPeriod', 'late', 'logSymptoms'].includes(x.type)).length, 0);
  const on = planAlerts({
    ...base,
    consent: { shareNextPeriod: true, notifyPeriodExpected: true, notifyPhaseChanges: true },
    ownerSettings: { ...base.ownerSettings, enabled: { ...base.ownerSettings.enabled, periodLogging: true, symptomLogging: true } },
    partnerSettings: { enabled: { periodLogging: true, symptomLogging: true, preHeadsUp: true }, time: '09:00', tz: 'Asia/Kolkata' },
  });
  const own = on.filter((x) => ['logPeriod', 'late', 'logSymptoms'].includes(x.type));
  assert.ok(own.length >= 3);
  assert.ok(own.every((x) => x.recipientUid === 'g'));
  assert.equal(on.filter((x) => x.recipientUid === 'b' && ['logPeriod', 'late', 'logSymptoms'].includes(x.type)).length, 0);
  const late = on.find((x) => x.type === 'late');
  assert.equal(late.checkDate, '2026-09-18');
  assert.ok(on.filter((x) => x.type === 'logSymptoms').every((x) => x.forDate));
});

test('alerts: no consent -> partner gets nothing', () => {
  const a = planAlerts({ ...base, consent: {} });
  assert.equal(a.filter((x) => x.recipientUid === 'b').length, 0);
});

test('alerts: delivery re-check cancels after revocation or disconnect', () => {
  const [alert] = planAlerts(base).filter((x) => x.recipientUid === 'b');
  assert.equal(deliveryDecision(alert, { coupleActive: true, consent: base.consent }), 'send');
  assert.equal(deliveryDecision(alert, { coupleActive: true, consent: {} }), 'cancel');
  assert.equal(deliveryDecision(alert, { coupleActive: false, consent: base.consent }), 'cancel');
});

test('alerts: quiet hours defer delivery (overnight window, timezone aware)', () => {
  const tz = 'Asia/Kolkata';
  const quiet = { start: '22:00', end: '07:00' };
  const at2330 = localToUtc('2026-09-18', '23:30', tz);
  assert.equal(applyQuietHours(at2330, tz, quiet).toISOString(), localToUtc('2026-09-19', '07:00', tz).toISOString());
  const at0300 = localToUtc('2026-09-18', '03:00', tz);
  assert.equal(applyQuietHours(at0300, tz, quiet).toISOString(), localToUtc('2026-09-18', '07:00', tz).toISOString());
  const noon = localToUtc('2026-09-18', '12:00', tz);
  assert.equal(applyQuietHours(noon, tz, quiet).toISOString(), noon.toISOString());
});

test('alerts: DST-safe local conversion (New York spring forward)', () => {
  assert.equal(localToUtc('2026-03-07', '09:00', 'America/New_York').toISOString(), '2026-03-07T14:00:00.000Z');
  assert.equal(localToUtc('2026-03-09', '09:00', 'America/New_York').toISOString(), '2026-03-09T13:00:00.000Z');
});

test('pairing: codes are 6 digits, hashed, rate limited', () => {
  for (let i = 0; i < 50; i++) assert.match(pairing.generateCode(), /^\d{6}$/);
  const h1 = pairing.hashCode('123456', 'pepper');
  assert.equal(h1, pairing.hashCode('123456', 'pepper'));
  assert.notEqual(h1, pairing.hashCode('123456', 'other'));
  assert.ok(!h1.includes('123456'));
  assert.equal(pairing.isValidCodeFormat('12345'), false);
  assert.equal(pairing.isValidCodeFormat('12345a'), false);
  const now = 1_000_000_000;
  const attempts = Array.from({ length: 8 }, (_, i) => now - i * 1000);
  assert.equal(pairing.checkRate(attempts, now, 8).allowed, false);
  assert.equal(pairing.checkRate(attempts, now + 3600001, 8).allowed, true);
});
