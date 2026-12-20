'use strict';
// Builds the partner-visible projection from private data + the owner's consent.
// ONLY fields whose consent flag is true are included. This object is the single thing
// the partner can read; private logs never leave users/{uid}/**.

const cycle = require('./cycle');

const CONSENT_KEYS = [
  'shareNextPeriod', 'sharePhase', 'sharePeriodStatus', 'shareFertileWindow',
  'shareSymptoms', 'shareMood', 'sharePreferences', 'shareReports',
  'notifyPeriodExpected', 'notifyPeriodStarted', 'notifyPhaseChanges',
];

function normalizeConsent(raw) {
  const out = {};
  for (const k of CONSENT_KEYS) out[k] = !!(raw && raw[k] === true);
  // Sharing sub-categories of symptoms: array of allowed category ids.
  out.symptomCategories = Array.isArray(raw && raw.symptomCategories)
    ? raw.symptomCategories.filter((s) => typeof s === 'string').slice(0, 20)
    : [];
  out.preferenceFields = Array.isArray(raw && raw.preferenceFields)
    ? raw.preferenceFields.filter((s) => typeof s === 'string').slice(0, 30)
    : [];
  return out;
}

/**
 * input: { periods, today, symptomsToday: [{category,type,intensity}], moodToday, comfort: {field:value}, periodActive:boolean }
 */
function buildProjection(rawConsent, input) {
  const c = normalizeConsent(rawConsent);
  const stats = cycle.analyze(input.periods || []);
  const p = { updatedAt: input.now || null, fields: {}, unavailable: [] };

  const next = cycle.predictNext(stats);
  const ph = stats.lastStart ? cycle.phaseFor(input.today, stats) : null;

  const gate = (flag, key, valueFn) => {
    if (c[flag]) p.fields[key] = valueFn();
    else p.unavailable.push(key);
  };

  gate('shareNextPeriod', 'nextPeriod', () => ({
    estimatedDate: next,
    daysUntil: next ? cycle.diffDays(next, input.today) : null,
    isEstimate: true,
    confidence: stats.confidence,
  }));
  gate('sharePhase', 'phase', () => (ph ? { cycleDay: ph.cycleDay, phase: ph.phase, isEstimate: true } : null));
  gate('sharePeriodStatus', 'periodStatus', () => ({ onPeriod: !!input.periodActive }));
  gate('shareFertileWindow', 'fertileWindow', () =>
    ph ? { start: ph.fertileStart, end: ph.fertileEnd, ovulation: ph.ovulationDate, isEstimate: true,
      note: 'Estimate only. Not contraception.' } : null);
  gate('shareSymptoms', 'symptoms', () =>
    (input.symptomsToday || [])
      .filter((s) => c.symptomCategories.includes(s.category))
      .map((s) => ({ category: s.category, type: s.type, intensity: s.intensity })));
  gate('shareMood', 'mood', () => input.moodToday || null);
  gate('sharePreferences', 'preferences', () => {
    const out = {};
    for (const f of c.preferenceFields) if (input.comfort && f in input.comfort) out[f] = input.comfort[f];
    return out;
  });
  return p;
}

module.exports = { buildProjection, normalizeConsent, CONSENT_KEYS };
