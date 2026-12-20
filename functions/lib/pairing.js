'use strict';
const crypto = require('crypto');

const CODE_TTL_MS = 15 * 60 * 1000;
const MAX_INVITES_PER_HOUR = 5;
const MAX_FAILED_ACCEPTS_PER_HOUR = 8;

function generateCode() {
  return String(crypto.randomInt(0, 1000000)).padStart(6, '0');
}

/** HMAC so a leaked invitations collection cannot be reversed to usable codes without the secret. */
function hashCode(code, pepper) {
  return crypto.createHmac('sha256', pepper).update(String(code)).digest('hex');
}

/** Sliding-window limiter over an array of epoch-ms timestamps. Returns {allowed, attempts}. */
function checkRate(attempts, nowMs, limit, windowMs = 3600000) {
  const recent = (attempts || []).filter((t) => nowMs - t < windowMs);
  return { allowed: recent.length < limit, attempts: recent };
}

function isValidCodeFormat(code) {
  return typeof code === 'string' && /^\d{6}$/.test(code);
}

module.exports = {
  generateCode, hashCode, checkRate, isValidCodeFormat,
  CODE_TTL_MS, MAX_INVITES_PER_HOUR, MAX_FAILED_ACCEPTS_PER_HOUR,
};
