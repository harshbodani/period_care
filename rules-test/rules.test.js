'use strict';
// Run with the emulator:  npm test   (needs Java + firebase-tools; downloads the Firestore emulator)
const { test, before, after, beforeEach } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertFails, assertSucceeds } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, getDocs, addDoc, writeBatch, query, where, Timestamp } = require('firebase/firestore');

let env;
const G = 'girl', B = 'boy', X = 'stranger', CID = 'c1', CODE = 'hash123';
const inMinutes = (m) => Timestamp.fromMillis(Date.now() + m * 60000);

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-period-care',
    firestore: { rules: fs.readFileSync(path.join(__dirname, '..', 'firestore.rules'), 'utf8') },
  });
});
after(() => env.cleanup());

const as = (uid) => env.authenticatedContext(uid).firestore();
const seed = (fn) => env.withSecurityRulesDisabled((c) => fn(c.firestore()));

beforeEach(async () => {
  await env.clearFirestore();
  await seed(async (d) => {
    await setDoc(doc(d, `users/${G}`), { displayName: 'G', role: 'tracker' });
    await setDoc(doc(d, `users/${B}`), { displayName: 'B', role: 'supporter' });
    await setDoc(doc(d, `users/${G}/periods/p1`), { start: '2026-08-24' });
    await setDoc(doc(d, `users/${G}/dailyLogs/2026-09-01`), { symptoms: [{ type: 'cramps' }], journal: 'private' });
    await setDoc(doc(d, `couples/${CID}`), { members: [G, B], status: 'active' });
    await setDoc(doc(d, `couples/${CID}/consent/${G}`), { shareNextPeriod: true });
  });
});

const seedProjection = () => seed((d) => setDoc(doc(d, `couples/${CID}/projections/${G}`), { fields: { nextPeriod: {} }, ownerUid: G }));

// ------------------------------------------------------------ private data
test('owner reads/writes own private data', async () => {
  await assertSucceeds(getDoc(doc(as(G), `users/${G}/periods/p1`)));
  await assertSucceeds(setDoc(doc(as(G), `users/${G}/periods/p2`), { start: '2026-09-21' }));
});

test('partner, strangers and signed-out users cannot read or write her private data', async () => {
  for (const ctx of [as(B), as(X), env.unauthenticatedContext().firestore()]) {
    await assertFails(getDoc(doc(ctx, `users/${G}/periods/p1`)));
    await assertFails(getDocs(collection(ctx, `users/${G}/dailyLogs`)));
    await assertFails(setDoc(doc(ctx, `users/${G}/periods/forged`), { start: '2026-01-01' }));
    await assertFails(getDoc(doc(ctx, `users/${G}`)));
  }
  await assertFails(deleteDoc(doc(as(B), `users/${G}/periods/p1`)));
});

test('profile create is validated', async () => {
  await assertSucceeds(setDoc(doc(as('n1'), 'users/n1'), { displayName: 'N', role: 'tracker', mode: 'paired' }));
  await assertFails(setDoc(doc(as('n2'), 'users/n2'), { displayName: 'N', role: 'admin' }));
  await assertFails(setDoc(doc(as('n3'), 'users/n3'), { displayName: 'N', role: 'tracker', coupleId: CID }));
});

// ------------------------------------------------------------ pairing
const invite = (uid = G) => setDoc(doc(as(uid), `invitations/${CODE}`), { inviterUid: uid, status: 'pending', expiresAt: inMinutes(15) });

test('invitations: create valid, cannot be listed, cannot claim someone else as inviter, expiry capped', async () => {
  await assertSucceeds(invite(G));
  await assertSucceeds(getDoc(doc(as(X), `invitations/${CODE}`))); // single get is needed to accept
  await assertFails(getDocs(collection(as(X), 'invitations')));
  await assertFails(setDoc(doc(as(X), 'invitations/other'), { inviterUid: G, status: 'pending', expiresAt: inMinutes(15) }));
  await assertFails(setDoc(doc(as(G), 'invitations/long'), { inviterUid: G, status: 'pending', expiresAt: inMinutes(600) }));
});

async function acceptBatch(uid, { cid = 'newc', members, inviteCode = CODE } = {}) {
  const db = as(uid);
  const b = writeBatch(db);
  b.set(doc(db, `couples/${cid}`), { members: members || [G, uid], status: 'active', createdAt: Timestamp.now(), inviteCode });
  b.update(doc(db, `invitations/${inviteCode}`), { status: 'accepted', acceptedBy: uid, coupleId: cid });
  return b.commit();
}

test('pairing: valid accept creates the couple; the invitee can then find it', async () => {
  await seed((d) => setDoc(doc(d, `invitations/${CODE}`), { inviterUid: G, status: 'pending', expiresAt: inMinutes(15) }));
  await assertSucceeds(acceptBatch(B));
  await assertSucceeds(getDocs(query(collection(as(B), 'couples'), where('members', 'array-contains', B))));
});

test('pairing: cannot create a couple without accepting a real invitation', async () => {
  await assertFails(setDoc(doc(as(X), 'couples/fake'), { members: [G, X], status: 'active', createdAt: Timestamp.now(), inviteCode: 'nope' }));
  await seed((d) => setDoc(doc(d, `invitations/${CODE}`), { inviterUid: G, status: 'pending', expiresAt: inMinutes(15) }));
  await assertFails(setDoc(doc(as(X), 'couples/solo'), { members: [G, X], status: 'active', createdAt: Timestamp.now(), inviteCode: CODE })); // no batch accept
});

test('pairing: cannot accept your own, an expired, or an already-used invitation, or pair with someone else', async () => {
  await seed((d) => setDoc(doc(d, `invitations/${CODE}`), { inviterUid: G, status: 'pending', expiresAt: inMinutes(15) }));
  await assertFails(acceptBatch(G, { members: [G, G] }));
  await assertFails(acceptBatch(X, { members: [B, X] })); // inviter must be members[0]
  await seed((d) => setDoc(doc(d, 'invitations/old'), { inviterUid: G, status: 'pending', expiresAt: Timestamp.fromMillis(Date.now() - 60000) }));
  await assertFails(acceptBatch(B, { inviteCode: 'old' }));
  await assertSucceeds(acceptBatch(B));
  await assertFails(acceptBatch(X, { cid: 'again' })); // already accepted
});

test('couple: either member can end it; nothing else can change; non-members cannot', async () => {
  await assertSucceeds(updateDoc(doc(as(B), `couples/${CID}`), { status: 'ended', endedBy: B }));
  await seed((d) => setDoc(doc(d, `couples/c2`), { members: [G, B], status: 'active' }));
  await assertFails(updateDoc(doc(as(G), 'couples/c2'), { members: [G, X] }));
  await assertFails(updateDoc(doc(as(X), 'couples/c2'), { status: 'ended', endedBy: X }));
  await assertFails(deleteDoc(doc(as(G), 'couples/c2')));
});

// ------------------------------------------------------------ consent + projection
test('consent: only the owner writes her consent; partner cannot grant themselves access', async () => {
  await assertSucceeds(setDoc(doc(as(G), `couples/${CID}/consent/${G}`), { shareNextPeriod: true, sharePhase: true }));
  await assertFails(setDoc(doc(as(B), `couples/${CID}/consent/${G}`), { shareSymptoms: true }));
  await assertSucceeds(getDoc(doc(as(B), `couples/${CID}/consent/${G}`)));
  await assertFails(getDoc(doc(as(X), `couples/${CID}/consent/${G}`)));
});

test('projection: owner may write ONLY consented fields', async () => {
  const ref = (u) => doc(as(u), `couples/${CID}/projections/${G}`);
  const shape = (fields) => ({ fields, unavailable: [], ownerUid: G });
  await assertSucceeds(setDoc(ref(G), shape({ nextPeriod: { estimatedDate: '2026-09-21' } })));
  await assertFails(setDoc(ref(G), shape({ nextPeriod: {}, symptoms: [] }))); // symptoms not consented
  await assertFails(setDoc(ref(G), shape({ mood: { mood: 'sad' } })));
  await assertSucceeds(setDoc(ref(G), shape({}))); // revoked -> empty
});

test('projection: partner can read it but can never write or delete it', async () => {
  await seedProjection();
  const p = doc(as(B), `couples/${CID}/projections/${G}`);
  await assertSucceeds(getDoc(p));
  await assertFails(setDoc(p, { fields: { nextPeriod: {} }, ownerUid: G }));
  await assertFails(setDoc(p, { fields: { nextPeriod: {} }, ownerUid: B }));
  await assertFails(deleteDoc(p));
  await assertFails(getDoc(doc(as(X), `couples/${CID}/projections/${G}`)));
});

test('projection: after the couple ends the partner loses access', async () => {
  await seedProjection();
  await seed((d) => updateDoc(doc(d, `couples/${CID}`), { status: 'ended' }));
  await assertFails(getDoc(doc(as(B), `couples/${CID}/projections/${G}`)));
  await assertFails(setDoc(doc(as(G), `couples/${CID}/consent/${G}`), { shareSymptoms: true }));
  await assertFails(setDoc(doc(as(B), `couples/${CID}/tasks/t9`), { title: 'x', createdBy: B }));
});

// ------------------------------------------------------------ shared space
test('tasks and messages: members only, sender must be self, bounded text', async () => {
  await assertSucceeds(setDoc(doc(as(B), `couples/${CID}/tasks/t1`), { title: 'Buy heating pad', createdBy: B }));
  await assertFails(setDoc(doc(as(B), `couples/${CID}/tasks/t2`), { title: 'x', createdBy: G }));
  await assertFails(setDoc(doc(as(X), `couples/${CID}/tasks/t3`), { title: 'x', createdBy: X }));
  await assertSucceeds(addDoc(collection(as(B), `couples/${CID}/messages`), { from: B, text: 'Thinking of you' }));
  await assertFails(addDoc(collection(as(B), `couples/${CID}/messages`), { from: G, text: 'spoof' }));
  await assertFails(addDoc(collection(as(B), `couples/${CID}/messages`), { from: B, text: 'x'.repeat(501) }));
});

test('everything else is closed', async () => {
  await assertFails(getDoc(doc(as(G), 'subscriptions/x')));
  await assertFails(setDoc(doc(as(G), 'stats/x'), { a: 1 }));
});
