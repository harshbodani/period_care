'use strict';
// Plans reminder alerts from cycle estimates + consent + notification settings.
// Pure: returns alert descriptors; index.js writes them. Consent is re-checked again at delivery.

const cycle = require('./cycle');
const { normalizeConsent } = require('./projection');

/** Convert local wall-clock (date 'YYYY-MM-DD', time 'HH:MM') in an IANA zone to a UTC Date. DST-safe. */
function localToUtc(date, time, tz) {
  const [y, m, d] = date.split('-').map(Number);
  const [hh, mm] = time.split(':').map(Number);
  let guess = Date.UTC(y, m - 1, d, hh, mm);
  for (let i = 0; i < 3; i++) {
    const parts = new Intl.DateTimeFormat('en-CA', {
      timeZone: tz, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit',
      hour: '2-digit', minute: '2-digit',
    }).formatToParts(new Date(guess)).reduce((a, p) => ((a[p.type] = p.value), a), {});
    const shown = Date.UTC(+parts.year, +parts.month - 1, +parts.day, +parts.hour, +parts.minute);
    const want = Date.UTC(y, m - 1, d, hh, mm);
    const err = want - shown;
    if (err === 0) break;
    guess += err;
  }
  return new Date(guess);
}

function localParts(date, tz) {
  const p = new Intl.DateTimeFormat('en-CA', {
    timeZone: tz, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', weekday: 'short',
  }).formatToParts(date).reduce((a, x) => ((a[x.type] = x.value), a), {});
  return { date: `${p.year}-${p.month}-${p.day}`, minutes: +p.hour * 60 + +p.minute, weekday: p.weekday };
}

function toMin(t) { const [h, m] = t.split(':').map(Number); return h * 60 + m; }

/** If `when` falls inside quiet hours (local), push it to the end of quiet hours. */
function applyQuietHours(when, tz, quiet) {
  if (!quiet || !quiet.start || !quiet.end) return when;
  const { date, minutes } = localParts(when, tz);
  const s = toMin(quiet.start), e = toMin(quiet.end);
  const inQuiet = s <= e ? minutes >= s && minutes < e : minutes >= s || minutes < e;
  if (!inQuiet) return when;
  // end is same day if now is before end (overnight window after midnight), else next day.
  const endDate = s <= e || minutes < e ? date : cycle.addDays(date, 1);
  return localToUtc(endDate, quiet.end, tz);
}

const COPY = {
  explicit: {
    pre3: 'Period expected in about 3 days (estimate).',
    pre1: 'Period expected tomorrow (estimate).',
    preDay: 'Period estimated to start today.',
    luteal: 'A new phase may be starting (estimate).',
    ovulation: 'Estimated fertile window begins. This is an estimate and not contraception.',
    periodEnd: 'Period is expected to end around now.',
    phaseChange: 'The next estimated phase begins.',
    logPeriod: 'Has your period started? You can log it when you are ready.',
    late: 'Your period may be later than estimated. Cycles vary, and you can talk to a clinician if you are worried.',
    logSymptoms: 'Time for a quick log.',
  },
  discreet: Object.fromEntries(['pre3', 'pre1', 'preDay', 'luteal', 'ovulation', 'periodEnd', 'phaseChange', 'logPeriod', 'late', 'logSymptoms']
    .map((k) => [k, 'Check-in reminder'])),
};

/**
 * ctx: {
 *  ownerUid, partnerUid|null, periods, tz (owner tz), now: Date,
 *  consent (raw), ownerSettings: {enabled:{type:bool}, time:'09:00', quiet:{start,end}, discreet:bool},
 *  partnerSettings: same | null
 * }
 * Owner gets alerts per her settings. Partner only gets types she consented to AND partner enabled.
 */
function planAlerts(ctx) {
  const stats = cycle.analyze(ctx.periods || []);
  if (!stats.lastStart) return [];
  const consent = normalizeConsent(ctx.consent);
  const next = cycle.predictNext(stats);
  const ph = cycle.phaseFor(next, stats);
  const alerts = [];

  const events = [
    { type: 'pre3', date: cycle.addDays(next, -3), setting: 'preHeadsUp', consentFlag: 'notifyPeriodExpected' },
    { type: 'pre1', date: cycle.addDays(next, -1), setting: 'preHeadsUp', consentFlag: 'notifyPeriodExpected' },
    { type: 'preDay', date: next, setting: 'preHeadsUp', consentFlag: 'notifyPeriodExpected' },
    { type: 'luteal', date: cycle.addDays(stats.lastStart, Math.max(stats.avgPeriod + 1, stats.avgCycle - 14) + 1), setting: 'luteal', consentFlag: 'notifyPhaseChanges' },
    { type: 'ovulation', date: cycle.phaseFor(stats.lastStart, stats).fertileStart, setting: 'ovulation', consentFlag: 'notifyPhaseChanges' },
    { type: 'periodEnd', date: cycle.addDays(stats.lastStart, stats.avgPeriod), setting: 'periodEnd', consentFlag: 'notifyPhaseChanges' },
    // Owner-only, opt-in. Never sent to a partner, including the late-period check-in.
    // checkDate: delivery is skipped if a period starting on/after it has been logged by then.
    { type: 'logPeriod', date: cycle.addDays(next, 2), setting: 'periodLogging', ownerOnly: true, optIn: true, checkDate: cycle.addDays(next, -3) },
    { type: 'late', date: cycle.addDays(next, 7), setting: 'periodLogging', ownerOnly: true, optIn: true, checkDate: cycle.addDays(next, -3) },
  ];
  // Daily symptom-logging reminders for the next 7 days (opt-in, owner only).
  const todayLocal = localParts(ctx.now, ctx.tz || 'UTC').date;
  for (let i = 1; i <= 7; i++) {
    events.push({ type: 'logSymptoms', date: cycle.addDays(todayLocal, i), setting: 'symptomLogging', ownerOnly: true, optIn: true, forDate: cycle.addDays(todayLocal, i) });
  }

  const recipients = [{ uid: ctx.ownerUid, s: ctx.ownerSettings || {}, isOwner: true }];
  if (ctx.partnerUid && ctx.partnerSettings) recipients.push({ uid: ctx.partnerUid, s: ctx.partnerSettings, isOwner: false });

  for (const ev of events) {
    for (const r of recipients) {
      if (ev.ownerOnly && !r.isOwner) continue;
      const enabled = (r.s.enabled || {})[ev.setting];
      if (ev.optIn ? enabled !== true : (enabled === false || (enabled === undefined && !r.isOwner))) continue;
      if (!r.isOwner && !consent[ev.consentFlag]) continue;
      if (!r.isOwner && !consent.shareNextPeriod && ev.type.startsWith('pre')) continue;
      const tz = r.s.tz || ctx.tz || 'UTC';
      let when = localToUtc(ev.date, r.s.time || '09:00', tz);
      when = applyQuietHours(when, tz, r.s.quiet);
      if (when <= ctx.now) continue; // skip past
      const discreet = r.s.discreet !== false; // discreet by default
      alerts.push({
        recipientUid: r.uid, ownerUid: ctx.ownerUid, type: ev.type,
        scheduledAt: when, discreet, state: 'pending',
        body: (discreet ? COPY.discreet : COPY.explicit)[ev.type],
        isOwnerRecipient: r.isOwner, consentFlag: r.isOwner ? null : ev.consentFlag,
        ...(ev.checkDate ? { checkDate: ev.checkDate } : {}),
        ...(ev.forDate ? { forDate: ev.forDate } : {}),
      });
    }
  }
  return alerts;
}

/** Delivery-time re-check. Returns 'send' | 'cancel'. */
function deliveryDecision(alert, { coupleActive, consent }) {
  if (alert.isOwnerRecipient) return 'send';
  if (!coupleActive) return 'cancel';
  const c = normalizeConsent(consent);
  if (!c[alert.consentFlag]) return 'cancel';
  return 'send';
}

module.exports = { planAlerts, deliveryDecision, localToUtc, applyQuietHours, localParts, COPY };
