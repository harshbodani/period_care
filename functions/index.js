'use strict';
const { onCall, onRequest, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret } = require('firebase-functions/params');
const admin = require('firebase-admin');

const cycle = require('./lib/cycle');
const { buildProjection } = require('./lib/projection');
const { planAlerts, deliveryDecision, localParts } = require('./lib/alerts');
const pairing = require('./lib/pairing');
const assistant = require('./lib/assistant');

admin.initializeApp();
const db = admin.firestore();
const FieldValue = admin.firestore.FieldValue;
const Timestamp = admin.firestore.Timestamp;

const PAIRING_PEPPER = defineSecret('PAIRING_PEPPER');
const ANTHROPIC_API_KEY = defineSecret('ANTHROPIC_API_KEY');
const BILLING_WEBHOOK_SECRET = defineSecret('BILLING_WEBHOOK_SECRET');

const REGION = { region: 'asia-south1', maxInstances: 20 };

function requireAuth(req) {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
  return req.auth.uid;
}
async function audit(uid, action, meta = {}) {
  await db.collection('auditLogs').add({ uid, action, meta, at: FieldValue.serverTimestamp() });
}

// ---------------------------------------------------------------- pairing

exports.createInvite = onCall({ ...REGION, secrets: [PAIRING_PEPPER] }, async (req) => {
  const uid = requireAuth(req);
  const now = Date.now();
  const userRef = db.doc(`users/${uid}`);
  const rlRef = db.doc(`rateLimits/invite_${uid}`);

  return db.runTransaction(async (tx) => {
    const [u, rl] = await Promise.all([tx.get(userRef), tx.get(rlRef)]);
    if (!u.exists) throw new HttpsError('failed-precondition', 'Create your profile first.');
    if (u.data().coupleId) throw new HttpsError('failed-precondition', 'You are already connected. Disconnect first.');
    const rate = pairing.checkRate(rl.exists ? rl.data().attempts : [], now, pairing.MAX_INVITES_PER_HOUR);
    if (!rate.allowed) throw new HttpsError('resource-exhausted', 'Too many invitations. Try again later.');

    // Replace any previous pending invite from this user.
    const old = await tx.get(db.collection('invitations').where('inviterUid', '==', uid).where('status', '==', 'pending'));
    old.forEach((d) => tx.update(d.ref, { status: 'revoked' }));

    let code, hash, ref;
    for (let i = 0; i < 5; i++) {
      code = pairing.generateCode();
      hash = pairing.hashCode(code, PAIRING_PEPPER.value());
      ref = db.doc(`invitations/${hash}`);
      const existing = await tx.get(ref);
      if (!existing.exists || existing.data().status !== 'pending') break;
      code = null;
    }
    if (!code) throw new HttpsError('internal', 'Could not allocate a code. Try again.');

    const expiresAt = Timestamp.fromMillis(now + pairing.CODE_TTL_MS);
    tx.set(ref, {
      inviterUid: uid, inviterRole: u.data().role || null, status: 'pending',
      expiresAt, createdAt: FieldValue.serverTimestamp(),
    });
    tx.set(rlRef, { attempts: [...rate.attempts, now] });
    return { code, expiresAtMs: expiresAt.toMillis(), link: `periodcare://pair?code=${code}` };
  });
});

exports.acceptInvite = onCall({ ...REGION, secrets: [PAIRING_PEPPER] }, async (req) => {
  const uid = requireAuth(req);
  const code = String((req.data && req.data.code) || '').trim();
  const now = Date.now();
  const rlRef = db.doc(`rateLimits/accept_${uid}`);

  // Rate limit failed attempts (checked up front; recorded on any failure below).
  const rlSnap = await rlRef.get();
  const rate = pairing.checkRate(rlSnap.exists ? rlSnap.data().attempts : [], now, pairing.MAX_FAILED_ACCEPTS_PER_HOUR);
  if (!rate.allowed) throw new HttpsError('resource-exhausted', 'Too many attempts. Try again later.');
  const fail = async (msg) => {
    await rlRef.set({ attempts: [...rate.attempts, now] });
    throw new HttpsError('not-found', msg);
  };
  if (!pairing.isValidCodeFormat(code)) return fail('Invalid or expired code.');

  const hash = pairing.hashCode(code, PAIRING_PEPPER.value());
  const invRef = db.doc(`invitations/${hash}`);

  const result = await db.runTransaction(async (tx) => {
    const [inv, me] = await Promise.all([tx.get(invRef), tx.get(db.doc(`users/${uid}`))]);
    if (!me.exists) return { error: 'Create your profile first.' };
    if (me.data().coupleId) return { error: 'You are already connected.' };
    if (!inv.exists || inv.data().status !== 'pending' || inv.data().expiresAt.toMillis() < now) return { error: 'Invalid or expired code.' };
    const inviterUid = inv.data().inviterUid;
    if (inviterUid === uid) return { error: 'You cannot accept your own invitation.' };
    const inviter = await tx.get(db.doc(`users/${inviterUid}`));
    if (!inviter.exists || inviter.data().coupleId) return { error: 'Invalid or expired code.' };

    const coupleRef = db.collection('couples').doc();
    tx.set(coupleRef, {
      members: [inviterUid, uid],
      roles: { [inviterUid]: inviter.data().role || null, [uid]: me.data().role || null },
      status: 'active', createdAt: FieldValue.serverTimestamp(),
    });
    // Consent starts fully OFF for every member. Nothing is shared until its owner chooses.
    for (const m of [inviterUid, uid]) tx.set(coupleRef.collection('consent').doc(m), { updatedAt: FieldValue.serverTimestamp() });
    tx.update(db.doc(`users/${uid}`), { coupleId: coupleRef.id });
    tx.update(db.doc(`users/${inviterUid}`), { coupleId: coupleRef.id });
    tx.update(invRef, { status: 'accepted', acceptedBy: uid });
    return { coupleId: coupleRef.id, inviterUid };
  });

  if (result.error) return fail(result.error);
  await audit(uid, 'couple.connected', { coupleId: result.coupleId });
  return { coupleId: result.coupleId };
});

async function endCouple(uid, coupleId) {
  const ref = db.doc(`couples/${coupleId}`);
  const snap = await ref.get();
  if (!snap.exists) return;
  const members = snap.data().members;
  const batch = db.batch();
  batch.update(ref, { status: 'ended', endedBy: uid, endedAt: FieldValue.serverTimestamp() });
  for (const m of members) batch.update(db.doc(`users/${m}`), { coupleId: FieldValue.delete() });
  await batch.commit();
  // Revoke immediately: remove projections, consent, shared tasks content stays only for audit-free deletion.
  await db.recursiveDelete(ref.collection('projections'));
  await db.recursiveDelete(ref.collection('consent'));
  await db.recursiveDelete(ref.collection('messages'));
  await db.recursiveDelete(ref.collection('tasks'));
  await db.recursiveDelete(ref.collection('shopping'));
  // Cancel every pending alert that involves this couple.
  const pending = await db.collection('alerts').where('coupleId', '==', coupleId).where('state', '==', 'pending').get();
  const b2 = db.batch();
  pending.forEach((d) => b2.update(d.ref, { state: 'cancelled' }));
  await b2.commit();
}

exports.disconnect = onCall(REGION, async (req) => {
  const uid = requireAuth(req);
  const u = await db.doc(`users/${uid}`).get();
  const coupleId = u.exists && u.data().coupleId;
  if (!coupleId) return { ok: true };
  await endCouple(uid, coupleId);
  await audit(uid, 'couple.disconnected', { coupleId });
  return { ok: true };
});

// ----------------------------------------------------- projection + alerts

async function loadOwnerContext(uid) {
  const userSnap = await db.doc(`users/${uid}`).get();
  if (!userSnap.exists) return null;
  const user = userSnap.data();
  const tz = user.tz || 'UTC';
  const today = localParts(new Date(), tz).date;

  const [periodsSnap, logSnap, comfortSnap, settingsSnap] = await Promise.all([
    db.collection(`users/${uid}/periods`).orderBy('start', 'desc').limit(24).get(),
    db.doc(`users/${uid}/dailyLogs/${today}`).get(),
    db.doc(`users/${uid}/comfort/profile`).get(),
    db.doc(`users/${uid}/settings/notifications`).get(),
  ]);
  const periods = periodsSnap.docs.map((d) => ({ start: d.data().start, end: d.data().end || null }));
  const active = periods.find((p) => p.start <= today && (!p.end || p.end >= today)) || null;
  const log = logSnap.exists ? logSnap.data() : {};
  return {
    user, tz, today, periods,
    periodActive: !!active && !active.end,
    symptomsToday: log.symptoms || [],
    moodToday: log.mood || null,
    comfort: comfortSnap.exists ? comfortSnap.data().fields || {} : {},
    settings: settingsSnap.exists ? settingsSnap.data() : {},
  };
}

/** Solo mode: a partner-entered start date + cycle length becomes a synthetic two-point history. */
async function soloPeriods(uid) {
  const s = await db.doc(`users/${uid}/soloCycle/current`).get();
  if (!s.exists) return [];
  const { lastStart, avgCycle } = s.data();
  const len = Math.min(60, Math.max(15, Number(avgCycle) || 28));
  return [{ start: cycle.addDays(lastStart, -len), end: null }, { start: lastStart, end: null }];
}

async function refresh(uid, { cascade = true } = {}) {
  const ctx = await loadOwnerContext(uid);
  if (!ctx) return;
  const coupleId = ctx.user.coupleId;
  if (!coupleId) {
    await cancelOwnerAlerts(uid);
    // Solo supporters get reminders from their manually entered estimate; trackers from their logs.
    const periods = ctx.user.role === 'supporter' ? await soloPeriods(uid) : ctx.periods;
    const alerts = planAlerts({
      ownerUid: uid, partnerUid: null, periods, tz: ctx.tz, now: new Date(),
      consent: {}, ownerSettings: { ...ctx.settings, tz: ctx.tz }, partnerSettings: null,
    });
    await writeAlerts(alerts, null);
    return;
  }
  const coupleSnap = await db.doc(`couples/${coupleId}`).get();
  if (!coupleSnap.exists || coupleSnap.data().status !== 'active') return;
  const partnerUid = coupleSnap.data().members.find((m) => m !== uid);
  // Supporters own no cycle data. A change to their notification settings only re-plans the tracker's alerts.
  if (ctx.user.role === 'supporter') {
    if (cascade && partnerUid) await refresh(partnerUid, { cascade: false });
    return;
  }
  const consentSnap = await db.doc(`couples/${coupleId}/consent/${uid}`).get();
  const consent = consentSnap.exists ? consentSnap.data() : {};

  const projection = buildProjection(consent, {
    periods: ctx.periods, today: ctx.today, periodActive: ctx.periodActive,
    symptomsToday: ctx.symptomsToday, moodToday: ctx.moodToday, comfort: ctx.comfort,
  });
  const projRef = db.doc(`couples/${coupleId}/projections/${uid}`);
  const prev = await projRef.get();
  const prevFields = prev.exists ? JSON.stringify(prev.data().fields) : null;
  const nextFields = JSON.stringify(projection.fields);
  await projRef.set({
    fields: projection.fields, unavailable: projection.unavailable,
    ownerUid: uid, updatedAt: FieldValue.serverTimestamp(),
  });

  // Alerts: re-plan from scratch so edits/revocations cancel obsolete ones.
  await cancelOwnerAlerts(uid);
  let partnerSettings = null;
  if (partnerUid) {
    const ps = await db.doc(`users/${partnerUid}/settings/notifications`).get();
    const pu = await db.doc(`users/${partnerUid}`).get();
    partnerSettings = { ...(ps.exists ? ps.data() : {}), tz: pu.exists ? pu.data().tz || 'UTC' : 'UTC' };
  }
  const alerts = planAlerts({
    ownerUid: uid, partnerUid, periods: ctx.periods, tz: ctx.tz, now: new Date(),
    consent, ownerSettings: { ...ctx.settings, tz: ctx.tz }, partnerSettings,
  });
  await writeAlerts(alerts, coupleId);

  // "New shared update" for the partner, only when an approved field actually changed.
  if (partnerUid && prevFields !== null && prevFields !== nextFields && projection.fields && Object.keys(projection.fields).length) {
    await db.collection('alerts').add({
      recipientUid: partnerUid, ownerUid: uid, coupleId, type: 'sharedUpdate',
      scheduledAt: Timestamp.now(), state: 'pending', discreet: true, body: 'New update shared with you',
      isOwnerRecipient: false, consentFlag: null, sharedUpdate: true, attempts: 0,
    });
  }
}

async function cancelOwnerAlerts(uid) {
  const q = await db.collection('alerts').where('ownerUid', '==', uid).where('state', '==', 'pending').get();
  const b = db.batch();
  q.forEach((d) => { if (!d.data().sharedUpdate) b.update(d.ref, { state: 'cancelled' }); });
  await b.commit();
}
async function writeAlerts(alerts, coupleId) {
  if (!alerts.length) return;
  const b = db.batch();
  for (const a of alerts) {
    b.set(db.collection('alerts').doc(), {
      ...a, coupleId, scheduledAt: Timestamp.fromDate(a.scheduledAt), attempts: 0, createdAt: FieldValue.serverTimestamp(),
    });
  }
  await b.commit();
}

const trig = (path) => ({ document: path, region: REGION.region });
exports.onPeriodWrite = onDocumentWritten(trig('users/{uid}/periods/{id}'), async (e) => {
  await refresh(e.params.uid);
  // "Period started" goes to the partner only when she explicitly enabled that event.
  const created = !e.data.before.exists && e.data.after.exists;
  if (!created) return;
  const uid = e.params.uid;
  const u = await db.doc(`users/${uid}`).get();
  const cid = u.exists && u.data().coupleId;
  if (!cid) return;
  const today = localParts(new Date(), u.data().tz || 'UTC').date;
  if (cycle.diffDays(today, e.data.after.data().start) > 2) return; // back-filled history is not news
  const [couple, consent] = await Promise.all([db.doc(`couples/${cid}`).get(), db.doc(`couples/${cid}/consent/${uid}`).get()]);
  if (!couple.exists || couple.data().status !== 'active' || !consent.exists || consent.data().notifyPeriodStarted !== true) return;
  const partnerUid = couple.data().members.find((m) => m !== uid);
  await db.collection('alerts').add({
    recipientUid: partnerUid, ownerUid: uid, coupleId: cid, type: 'periodStarted',
    scheduledAt: Timestamp.now(), state: 'pending', discreet: true, body: 'Check-in reminder',
    isOwnerRecipient: false, consentFlag: 'notifyPeriodStarted', attempts: 0,
  });
});
exports.onSoloWrite = onDocumentWritten(trig('users/{uid}/soloCycle/{id}'), (e) => refresh(e.params.uid));
exports.onDailyLogWrite = onDocumentWritten(trig('users/{uid}/dailyLogs/{id}'), (e) => refresh(e.params.uid));
exports.onComfortWrite = onDocumentWritten(trig('users/{uid}/comfort/{id}'), (e) => refresh(e.params.uid));
exports.onSettingsWrite = onDocumentWritten(trig('users/{uid}/settings/{id}'), (e) => refresh(e.params.uid));
exports.onConsentWrite = onDocumentWritten(trig('couples/{cid}/consent/{uid}'), (e) => refresh(e.params.uid));

// ------------------------------------------------------------- delivery

exports.dispatchAlerts = onSchedule({ ...REGION, schedule: 'every 5 minutes' }, async () => {
  const due = await db.collection('alerts')
    .where('state', '==', 'pending').where('scheduledAt', '<=', Timestamp.now()).limit(300).get();

  for (const doc of due.docs) {
    const a = doc.data();
    try {
      let coupleActive = true, consent = {};
      if (!a.isOwnerRecipient) {
        const cs = a.coupleId ? await db.doc(`couples/${a.coupleId}`).get() : null;
        coupleActive = !!cs && cs.exists && cs.data().status === 'active';
        if (coupleActive) {
          const c = await db.doc(`couples/${a.coupleId}/consent/${a.ownerUid}`).get();
          consent = c.exists ? c.data() : {};
        }
      }
      let decision = a.sharedUpdate
        ? (coupleActive ? 'send' : 'cancel')
        : deliveryDecision(a, { coupleActive, consent });
      // Logging / late reminders are pointless if she has already logged.
      if (decision === 'send' && a.checkDate && ['logPeriod', 'late'].includes(a.type)) {
        const latest = await db.collection(`users/${a.recipientUid}/periods`).orderBy('start', 'desc').limit(1).get();
        if (!latest.empty && latest.docs[0].data().start >= a.checkDate) decision = 'cancel';
      }
      if (decision === 'send' && a.type === 'logSymptoms' && a.forDate) {
        const l = await db.doc(`users/${a.recipientUid}/dailyLogs/${a.forDate}`).get();
        if (l.exists) decision = 'cancel';
      }
      if (decision === 'cancel') { await doc.ref.update({ state: 'cancelled' }); continue; }

      const toks = await db.collection(`users/${a.recipientUid}/devices`).get();
      const tokens = toks.docs.map((d) => d.id);
      if (!tokens.length) { await doc.ref.update({ state: 'sent', sentAt: FieldValue.serverTimestamp(), noDevice: true, readAt: null }); continue; }

      const res = await admin.messaging().sendEachForMulticast({
        tokens,
        notification: { title: 'Period Care', body: a.body }, // discreet wording by default
        data: { type: a.type, alertId: doc.id },
        android: { notification: { channelId: 'care' } },
        apns: { payload: { aps: { 'mutable-content': 1 } } },
      });
      // Remove dead tokens.
      const dead = [];
      res.responses.forEach((r, i) => {
        if (!r.success && ['messaging/registration-token-not-registered', 'messaging/invalid-registration-token'].includes(r.error && r.error.code)) dead.push(tokens[i]);
      });
      await Promise.all(dead.map((t) => db.doc(`users/${a.recipientUid}/devices/${t}`).delete()));

      if (res.successCount > 0) {
        await doc.ref.update({ state: 'sent', sentAt: FieldValue.serverTimestamp(), readAt: null });
      } else {
        const attempts = (a.attempts || 0) + 1;
        await doc.ref.update(attempts >= 3
          ? { state: 'failed', attempts }
          : { attempts, scheduledAt: Timestamp.fromMillis(Date.now() + 10 * 60 * 1000) });
      }
    } catch (err) {
      console.error('alert failed', doc.id, err);
      const attempts = (a.attempts || 0) + 1;
      await doc.ref.update(attempts >= 3 ? { state: 'failed', attempts } : { attempts, scheduledAt: Timestamp.fromMillis(Date.now() + 10 * 60 * 1000) });
    }
  }
});

// ----------------------------------------------- account export / delete

const OWNED = ['periods', 'dailyLogs', 'comfort', 'settings', 'devices', 'soloCycle', 'assistantUsage'];

exports.exportMyData = onCall(REGION, async (req) => {
  const uid = requireAuth(req);
  const out = { exportedAt: new Date().toISOString(), profile: (await db.doc(`users/${uid}`).get()).data() || null };
  for (const col of OWNED.filter((c) => c !== 'devices')) {
    const s = await db.collection(`users/${uid}/${col}`).get();
    out[col] = s.docs.map((d) => ({ id: d.id, ...d.data() }));
  }
  return out;
});

exports.deleteMyAccount = onCall(REGION, async (req) => {
  const uid = requireAuth(req);
  const u = await db.doc(`users/${uid}`).get();
  if (u.exists && u.data().coupleId) await endCouple(uid, u.data().coupleId);
  const pend = await db.collection('alerts').where('recipientUid', '==', uid).get();
  const b = db.batch();
  pend.forEach((d) => b.delete(d.ref));
  await b.commit();
  await db.recursiveDelete(db.doc(`users/${uid}`));
  await db.doc(`subscriptions/${uid}`).delete().catch(() => {});
  await admin.auth().deleteUser(uid);
  await audit(uid, 'account.deleted');
  return { ok: true };
});

// ------------------------------------------------------------ assistant

exports.askAssistant = onCall({ ...REGION, secrets: [ANTHROPIC_API_KEY], timeoutSeconds: 60 }, async (req) => {
  const uid = requireAuth(req);
  const question = String((req.data && req.data.question) || '').slice(0, 1000).trim();
  if (!question) throw new HttpsError('invalid-argument', 'Ask a question.');

  if (assistant.needsEscalation(question)) return { answer: assistant.ESCALATION, escalated: true };

  const sub = await db.doc(`subscriptions/${uid}`).get();
  const plan = sub.exists && sub.data().active ? 'premium' : 'free';
  const day = new Date().toISOString().slice(0, 10);
  const usageRef = db.doc(`users/${uid}/assistantUsage/${day}`);
  const used = (await usageRef.get()).data()?.count || 0;
  if (used >= assistant.DAILY_LIMIT[plan]) {
    throw new HttpsError('resource-exhausted', plan === 'free' ? 'Daily free limit reached. Premium offers more.' : 'Daily limit reached.');
  }

  const r = await fetch('https://api.anthropic.com/v1/messages', {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'x-api-key': ANTHROPIC_API_KEY.value(), 'anthropic-version': '2023-06-01' },
    body: JSON.stringify({
      model: 'claude-sonnet-5-5', max_tokens: 500, system: assistant.SYSTEM_PROMPT,
      messages: [{ role: 'user', content: question }],
    }),
  });
  if (!r.ok) throw new HttpsError('unavailable', 'The assistant is unavailable right now.');
  const j = await r.json();
  const text = (j.content || []).filter((c) => c.type === 'text').map((c) => c.text).join('\n').trim();
  await usageRef.set({ count: used + 1 });
  return { answer: text, escalated: false, disclaimer: 'General education only. Not medical advice.' };
});

// -------------------------------------------- billing webhook + admin stats

// Point RevenueCat (or your store-receipt service) at this URL with the shared secret.
exports.billingWebhook = onRequest({ ...REGION, secrets: [BILLING_WEBHOOK_SECRET] }, async (req, res) => {
  if (req.method !== 'POST' || req.get('authorization') !== `Bearer ${BILLING_WEBHOOK_SECRET.value()}`) {
    res.status(401).send('unauthorized'); return;
  }
  const ev = (req.body && req.body.event) || {};
  const uid = ev.app_user_id;
  if (!uid) { res.status(400).send('missing user'); return; }
  const activeTypes = ['INITIAL_PURCHASE', 'RENEWAL', 'PRODUCT_CHANGE', 'UNCANCELLATION', 'NON_RENEWING_PURCHASE'];
  const inactiveTypes = ['EXPIRATION', 'CANCELLATION', 'BILLING_ISSUE'];
  if (!activeTypes.includes(ev.type) && !inactiveTypes.includes(ev.type)) { res.status(200).send('ignored'); return; }
  await db.doc(`subscriptions/${uid}`).set({
    active: activeTypes.includes(ev.type), productId: ev.product_id || null,
    expiresAtMs: ev.expiration_at_ms || null, updatedAt: FieldValue.serverTimestamp(),
  }, { merge: true });
  res.status(200).send('ok');
});

// Aggregates only. Never reads logs, symptoms, moods or any health content.
exports.aggregateStats = onSchedule({ ...REGION, schedule: 'every day 02:00', timeZone: 'Asia/Kolkata' }, async () => {
  const users = await db.collection('users').count().get();
  const couples = await db.collection('couples').where('status', '==', 'active').count().get();
  const premium = await db.collection('subscriptions').where('active', '==', true).count().get();
  const failed = await db.collection('alerts').where('state', '==', 'failed').count().get();
  const sent = await db.collection('alerts').where('state', '==', 'sent').count().get();
  const day = new Date().toISOString().slice(0, 10);
  await db.doc(`stats/${day}`).set({
    users: users.data().count, activeCouples: couples.data().count, premiumUsers: premium.data().count,
    alertsSent: sent.data().count, alertsFailed: failed.data().count, at: FieldValue.serverTimestamp(),
  });
});
