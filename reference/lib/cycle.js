'use strict';
// Pure cycle logic. Dates are 'YYYY-MM-DD' strings treated as calendar dates (UTC math).
// All outputs are ESTIMATES. Never present as contraception or diagnosis.

const DAY = 86400000;
const DEFAULT_CYCLE = 28;
const DEFAULT_PERIOD = 5;

function toMs(d) {
  const [y, m, day] = d.split('-').map(Number);
  return Date.UTC(y, m - 1, day);
}
function fromMs(ms) {
  return new Date(ms).toISOString().slice(0, 10);
}
function addDays(d, n) {
  return fromMs(toMs(d) + n * DAY);
}
function diffDays(a, b) {
  return Math.round((toMs(a) - toMs(b)) / DAY);
}

function mean(xs) {
  return xs.reduce((s, x) => s + x, 0) / xs.length;
}
function stddev(xs) {
  if (xs.length < 2) return 0;
  const m = mean(xs);
  return Math.sqrt(mean(xs.map((x) => (x - m) ** 2)));
}

/**
 * periods: [{start:'YYYY-MM-DD', end?:'YYYY-MM-DD'}] in any order.
 * Uses up to the last 6 plausible cycle lengths (15..60 days); ignores outliers
 * instead of forcing a fixed length. Falls back to defaults with 'low' confidence.
 */
function analyze(periods) {
  const sorted = [...periods].filter((p) => p && p.start).sort((a, b) => a.start.localeCompare(b.start));
  const starts = sorted.map((p) => p.start);
  const gaps = [];
  for (let i = 1; i < starts.length; i++) gaps.push(diffDays(starts[i], starts[i - 1]));
  const plausible = gaps.filter((g) => g >= 15 && g <= 60).slice(-6);

  const durations = sorted
    .filter((p) => p.end)
    .map((p) => diffDays(p.end, p.start) + 1)
    .filter((n) => n >= 1 && n <= 14)
    .slice(-6);

  const avgCycle = plausible.length ? Math.round(mean(plausible)) : DEFAULT_CYCLE;
  const avgPeriod = durations.length ? Math.round(mean(durations)) : DEFAULT_PERIOD;
  const spread = stddev(plausible);

  let confidence = 'low';
  if (plausible.length >= 3 && spread <= 3) confidence = 'high';
  else if (plausible.length >= 2 && spread <= 6) confidence = 'medium';

  return {
    lastStart: starts.length ? starts[starts.length - 1] : null,
    avgCycle,
    avgPeriod,
    spread: Math.round(spread * 10) / 10,
    cyclesUsed: plausible.length,
    confidence,
    regularity: plausible.length < 2 ? 'unknown' : spread <= 3 ? 'regular' : spread <= 7 ? 'somewhat_variable' : 'irregular',
  };
}

/** Estimated next start strictly after `today` (rolls forward if overdue by whole cycles is NOT done: late stays late). */
function predictNext(stats) {
  if (!stats.lastStart) return null;
  return addDays(stats.lastStart, stats.avgCycle);
}

/** Phase estimate for `date`, given last start + lengths. */
function phaseFor(date, { lastStart, avgCycle, avgPeriod }) {
  if (!lastStart) return null;
  const cycleDay = diffDays(date, lastStart) + 1;
  if (cycleDay < 1) return null;
  const ovulationDay = Math.max(avgPeriod + 1, avgCycle - 14);
  let phase;
  if (cycleDay <= avgPeriod) phase = 'menstrual';
  else if (cycleDay < ovulationDay - 1) phase = 'follicular';
  else if (cycleDay <= ovulationDay + 1) phase = 'ovulation';
  else phase = 'luteal';
  return {
    cycleDay,
    phase,
    // Day avgCycle+1 is the predicted start of the next period, so that day is 0 days late.
    overdueDays: Math.max(0, cycleDay - avgCycle - 1),
    ovulationDate: addDays(lastStart, ovulationDay - 1),
    fertileStart: addDays(lastStart, ovulationDay - 1 - 5),
    fertileEnd: addDays(lastStart, ovulationDay - 1 + 1),
    lutealStart: addDays(lastStart, ovulationDay + 1),
  };
}

/** User says period started earlier/later than logged -> corrected start date. */
function adjustStart(currentStart, deltaDays) {
  return addDays(currentStart, deltaDays);
}

module.exports = {
  analyze, predictNext, phaseFor, adjustStart, addDays, diffDays,
  DEFAULT_CYCLE, DEFAULT_PERIOD,
};
