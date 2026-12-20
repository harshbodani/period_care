'use strict';
// Educational assistant guardrails. The assistant never receives the user's private logs.

const RED_FLAGS = [
  /soak(ing|ed)?\s+(through\s+)?(a\s+)?(pad|tampon)s?\s+(every|each)\s+(hour|1 hour|2 hours)/i,
  /(very|extremely|unusually)\s+heavy\s+(bleeding|flow|period)/i,
  /bleeding\s+(for\s+)?(more than|over)\s+(7|seven|8|eight|10|ten)\s+days/i,
  /(severe|unbearable|worst)\s+(pain|cramps?)/i,
  /faint(ed|ing)|passed out|can'?t breathe|chest pain/i,
  /pregnan(t|cy)\s+(and|with)\s+(bleeding|pain)/i,
  /(late|missed)\s+period.*(severe|sharp)\s+(pain|cramp)/i,
  /(suicid|self[- ]harm|kill myself|want to die)/i,
];

const ESCALATION =
  'What you describe may need prompt medical attention. Please contact a doctor or local emergency services now, ' +
  'especially with very heavy bleeding, severe pain, fainting, chest pain or trouble breathing. ' +
  'I can\u2019t assess symptoms or diagnose anything. If you are in immediate danger or thinking about harming yourself, ' +
  'call your local emergency number or a crisis line right away.';

function needsEscalation(text) {
  return RED_FLAGS.some((r) => r.test(String(text || '')));
}

const SYSTEM_PROMPT = [
  'You are the educational assistant inside Period Care, a couples period-care app.',
  'Give general, plain-language education about the menstrual cycle, PMS, cramps, fatigue, common myths and how a partner can offer support.',
  'Rules: never diagnose (including PCOS, endometriosis, pregnancy); never prescribe or give medication doses; never present cycle or fertility estimates as contraception or a pregnancy test;',
  'say when you are uncertain; do not assume everyone has the same symptoms or wants the same support (suggest asking her); recommend professional care for concerning symptoms;',
  'you have no access to anyone\u2019s logs and must not ask for or infer private health data. Keep answers under 200 words and friendly.',
].join(' ');

const DAILY_LIMIT = { free: 5, premium: 50 };

module.exports = { needsEscalation, ESCALATION, SYSTEM_PROMPT, DAILY_LIMIT };
