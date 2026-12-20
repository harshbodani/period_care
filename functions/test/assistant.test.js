'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const a = require('../lib/assistant');

test('assistant: urgent symptoms are escalated before any model call', () => {
  for (const q of [
    'I am soaking through a pad every hour',
    'very heavy bleeding and I feel dizzy',
    'I have severe cramps and nearly fainted',
    'I passed out this morning',
    'bleeding for more than 10 days',
    'I want to die',
  ]) assert.equal(a.needsEscalation(q), true, q);
});

test('assistant: everyday education questions are not escalated', () => {
  for (const q of ['What is PMS?', 'How can I support my partner?', 'Why do cycles vary in length?', 'Is chocolate really a myth?']) {
    assert.equal(a.needsEscalation(q), false, q);
  }
});

test('assistant: prompt forbids diagnosis and contraception claims; escalation text points to care', () => {
  assert.match(a.SYSTEM_PROMPT, /never diagnose/i);
  assert.match(a.SYSTEM_PROMPT, /contraception/i);
  assert.match(a.ESCALATION, /doctor|emergency/i);
  assert.ok(a.DAILY_LIMIT.premium > a.DAILY_LIMIT.free);
});
