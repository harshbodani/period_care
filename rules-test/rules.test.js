'use strict';
const { test, before, after, beforeEach } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertFails, assertSucceeds } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, getDocs, addDoc } = require('firebase/firestore');

let env;
const G = 'girl', B = 'boy', X = 'stranger', ADMIN = 'adm', CID = 'c1';

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-period-care',
    firestore: { rules: fs.readFileSync(path.join(__dirname, '..', 'firestore.rules'), 'utf8') },
  });
});
after(() => env.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const d = ctx.firestore();
    await setDoc(doc(d, `users/${G}`), { displayName: 'G', role: 'tracker', coupleId: CID });
    await setDoc(doc(d, `users/${B}`), { displayName: 'B', role: 'supporter', coupleId: CID });
    await setDoc(doc(d, `users/${G}/periods/p1`), { start: '2026-08-24' });
    await setDoc(doc(d, `users/${G}/dailyLogs/2026-09-01`), { symptoms: [{ type: 'cramps' }], journal: 'private' });
    await setDoc(doc(d, `couples/${CID}`), { members: [G, B], status: 'active', roles: { [G]: 'tracker', [B]: 'supporter' } });
    await setDoc(doc(d, `couples/${CID}/consent/${G}`), { shareNextPeriod: true });
    await setDoc(doc(d, `couples/${CID}/projections/${G}`), { fields: { nextPeriod: { estimatedDate: '2026-09-21' } } });
    await setDoc(doc(d, `alerts/a1`), { recipientUid: B, state: 'sent', body: 'Check-in reminder' });
    await setDoc(doc(d, `invitations/abc`), { inviterUid: G, status: 'pending' });
  });
});

const as = (uid, claims) => env.authenticatedContext(uid, claims).firestore();

test('owner can read and write own private health data', async () => {
  await assertSucceeds(getDoc(doc(as(G), `users/${G}/periods/p1`)));
  await assertSucceeds(setDoc(doc(as(G), `users/${G}/periods/p2`), { start: '2026-09-21' }));
  await assertSucceeds(getDoc(doc(as(G), `users/${G}/dailyLogs/2026-09-01`)));
});

test('partner can NOT read or write her private logs', async () => {
  const b = as(B);
  await assertFails(getDoc(doc(b, `users/${G}/periods/p1`)));
  await assertFails(getDocs(collection(b, `users/${G}/dailyLogs`)));
  await assertFails(setDoc(doc(b, `users/${G}/periods/forged`), { start: '2026-01-01' }));
  await assertFails(updateDoc(doc(b, `users/${G}/periods/p1`), { start: '2026-01-01' }));
  await assertFails(deleteDoc(doc(b, `users/${G}/periods/p1`)));
  await assertFails(getDoc(doc(b, `users/${G}`)));
});

test('strangers and signed-out users get nothing', async () => {
  await assertFails(getDoc(doc(as(X), `users/${G}/periods/p1`)));
  await assertFails(getDoc(doc(as(X), `couples/${CID}/projections/${G}`)));
  await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), `users/${G}`)));
});

test('admins (even with admin claim) cannot read private health logs or profiles', async () => {
  const a = as(ADMIN, { admin: true });
  await assertFails(getDoc(doc(a, `users/${G}/periods/p1`)));
  await assertFails(getDocs(collection(a, `users/${G}/dailyLogs`)));
  await assertFails(getDoc(doc(a, `users/${G}`)));
});

test('partner reads the projection but cannot forge or edit it', async () => {
  const b = as(B);
  await assertSucceeds(getDoc(doc(b, `couples/${CID}/projections/${G}`)));
  await assertFails(setDoc(doc(b, `couples/${CID}/projections/${G}`), { fields: { phase: { phase: 'luteal' } } }));
  await assertFails(updateDoc(doc(as(G), `couples/${CID}/projections/${G}`), { fields: {} })); // even owner: server only
});

test('only the data owner can change her consent; partner cannot grant themselves access', async () => {
  await assertSucceeds(setDoc(doc(as(G), `couples/${CID}/consent/${G}`), { shareNextPeriod: true, sharePhase: true }));
  await assertFails(setDoc(doc(as(B), `couples/${CID}/consent/${G}`), { shareSymptoms: true }));
  await assertFails(setDoc(doc(as(X), `couples/${CID}/consent/${G}`), { shareSymptoms: true }));
});

test('clients cannot self-connect: coupleId and couple records are server-controlled', async () => {
  await assertFails(updateDoc(doc(as(X), `users/${X}`), { coupleId: CID }));
  await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), `users/${X}`), { displayName: 'X', role: 'supporter' }));
  await assertFails(updateDoc(doc(as(X), `users/${X}`), { coupleId: CID }));
  await assertFails(updateDoc(doc(as(B), `users/${B}`), { coupleId: 'other' }));
  await assertFails(setDoc(doc(as(X), `couples/new`), { members: [X, G], status: 'active' }));
  await assertFails(updateDoc(doc(as(G), `couples/${CID}`), { members: [G, X] }));
  await assertFails(setDoc(doc(as(X), `users/${X}new`), { displayName: 'n', role: 'tracker', coupleId: CID }));
});

test('profile create is validated (roles, allowed keys)', async () => {
  await assertSucceeds(setDoc(doc(as('new1'), 'users/new1'), { displayName: 'N', role: 'tracker', mode: 'paired' }));
  await assertFails(setDoc(doc(as('new2'), 'users/new2'), { displayName: 'N', role: 'superuser' }));
  await assertFails(setDoc(doc(as('new3'), 'users/new3'), { displayName: 'N', role: 'tracker', isAdmin: true }));
});

test('invitations, rate limits, audit logs are not client accessible', async () => {
  for (const p of ['invitations/abc', 'rateLimits/x', 'auditLogs/y']) {
    await assertFails(getDoc(doc(as(G), p)));
    await assertFails(setDoc(doc(as(G), p), { a: 1 }));
  }
});

test('alerts: only the recipient reads, and can only mark read', async () => {
  await assertSucceeds(getDoc(doc(as(B), 'alerts/a1')));
  await assertFails(getDoc(doc(as(G), 'alerts/a1')));
  await assertSucceeds(updateDoc(doc(as(B), 'alerts/a1'), { readAt: new Date() }));
  await assertFails(updateDoc(doc(as(B), 'alerts/a1'), { body: 'tampered' }));
  await assertFails(addDoc(collection(as(B), 'alerts'), { recipientUid: B }));
});

test('shared tasks: members only, active couples only, createdBy must match', async () => {
  await assertSucceeds(setDoc(doc(as(B), `couples/${CID}/tasks/t1`), { title: 'Buy heating pad', createdBy: B }));
  await assertFails(setDoc(doc(as(B), `couples/${CID}/tasks/t2`), { title: 'x', createdBy: G }));
  await assertFails(setDoc(doc(as(X), `couples/${CID}/tasks/t3`), { title: 'x', createdBy: X }));
  await assertSucceeds(updateDoc(doc(as(G), `couples/${CID}/tasks/t1`), { done: true }));
});

test('after disconnect, partner loses shared-space access', async () => {
  await env.withSecurityRulesDisabled((c) => updateDoc(doc(c.firestore(), `couples/${CID}`), { status: 'ended' }));
  await assertFails(getDoc(doc(as(B), `couples/${CID}/projections/${G}`)));
  await assertFails(setDoc(doc(as(B), `couples/${CID}/tasks/t9`), { title: 'x', createdBy: B }));
  await assertFails(setDoc(doc(as(G), `couples/${CID}/consent/${G}`), { shareSymptoms: true }));
});

test('messages: sender must be self, bounded length, immutable', async () => {
  await assertSucceeds(addDoc(collection(as(B), `couples/${CID}/messages`), { from: B, text: 'Thinking of you' }));
  await assertFails(addDoc(collection(as(B), `couples/${CID}/messages`), { from: G, text: 'spoof' }));
  await assertFails(addDoc(collection(as(B), `couples/${CID}/messages`), { from: B, text: 'x'.repeat(501) }));
});

test('subscriptions and stats: clients cannot grant themselves premium or read stats', async () => {
  await assertFails(setDoc(doc(as(G), `subscriptions/${G}`), { active: true }));
  await assertFails(getDoc(doc(as(G), 'stats/2026-09-01')));
  await assertSucceeds(getDoc(doc(as(ADMIN, { admin: true }), 'stats/2026-09-01')));
});
