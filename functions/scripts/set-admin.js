'use strict';
// Usage: GOOGLE_APPLICATION_CREDENTIALS=key.json node scripts/set-admin.js admin@example.com
// Grants the `admin` custom claim (stats + content console only; rules give admins NO access to users/**).
const admin = require('firebase-admin');
admin.initializeApp();
(async () => {
  const email = process.argv[2];
  if (!email) throw new Error('email required');
  const u = await admin.auth().getUserByEmail(email);
  await admin.auth().setCustomUserClaims(u.uid, { admin: true });
  console.log('admin claim set for', email, '- they must sign in again. Enable MFA for this account.');
})().catch((e) => { console.error(e.message); process.exit(1); });
