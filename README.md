# Period Care

Privacy-first couples' period-care app. Flutter (Android + iOS) on Firebase (Auth, Firestore, Cloud Functions, FCM).
Built from the *Period Care Complete Feature Blueprint* and its addendum.

```
app/          Flutter app (tracker + supporter experiences)
functions/    Cloud Functions (pairing, consent projections, alerts, export/delete, assistant, billing, stats) + tests
firestore.rules, firestore.indexes.json, firebase.json
rules-test/   Firestore security-rules tests (need the emulator; see Status)
admin/        Static admin console (aggregate stats + reviewed content only)
```

## How privacy works (the important part)

- Her private data lives **only** at `users/{uid}/**`; rules allow **only that uid**. Partner and admins get nothing there.
- The partner reads `couples/{cid}/projections/{ownerUid}`, a document **built by Cloud Functions** from her data and **her consent flags**. Clients cannot write it, so a partner cannot forge or widen it.
- Consent defaults to **all off** on connect. Only the data owner can change it. Revoking rebuilds the projection immediately, cancels pending alerts, and alerts re-check consent again at delivery time.
- `coupleId` is server-controlled; couples are created only by `acceptInvite`. Pairing codes are 6 digits, HMAC-hashed, expire in 15 minutes, rate-limited (5 invites/h, 8 failed accepts/h) and need acceptance.
- Journal text is never projected or exported. Notifications default to discreet wording ("Check-in reminder").
- Admin custom claim grants stats + content only. Rules give admins no access to `users/**`.

## Setup

1. Create a Firebase project. Enable **Authentication** (Email, Google, Apple; turn on MFA for admins), **Firestore**, **Cloud Messaging**, **Cloud Functions** (Blaze plan).
2. In `app/`: `flutter create . --org com.yourco --project-name period_care` (generates android/ios), then `flutterfire configure`.
   Add to the iOS/Android manifests: push capability, `periodcare://` URL scheme (pairing deep link), camera permission (QR scan).
3. Backend:
   ```
   cd functions && npm install
   firebase functions:secrets:set PAIRING_PEPPER        # long random string
   firebase functions:secrets:set ANTHROPIC_API_KEY     # for the education assistant
   firebase functions:secrets:set BILLING_WEBHOOK_SECRET
   firebase deploy --only firestore,functions
   ```
4. Billing: create products in RevenueCat, set `--dart-define=RC_ANDROID_KEY=... --dart-define=RC_IOS_KEY=...`, and point the RevenueCat webhook at the `billingWebhook` URL with `Authorization: Bearer <BILLING_WEBHOOK_SECRET>`. The app user id is the Firebase uid.
5. Admin: `node functions/scripts/set-admin.js you@example.com`, paste your web config into `admin/index.html`, `firebase deploy --only hosting`.
6. Home-screen widget: Dart side is done (`widget_service.dart`); you still need the native widget UI (Android `AppWidgetProvider` named `PeriodCareWidget`, iOS WidgetKit extension) reading the `pc_text` value. See the `home_widget` package docs.

## Tests

```
cd functions && npm test                 # 19 tests: cycle engine, consent projection, alerts, quiet hours/DST, pairing, assistant safety
cd app && flutter test                   # engine parity tests (same scenarios as the server)
cd rules-test && npm install && npm test # Firestore rules attack tests (runs the emulator)
```

## Status (read before launching)

Verified by running: backend logic (cycle estimates, consent filtering, alert planning, quiet hours, DST, pairing/rate limiting, assistant escalation) and that all 15 Cloud Functions load.

**Written but NOT yet executed:**
- Flutter app: no Flutter SDK was available where this was built, so it has never been compiled or run. Expect a round of compile fixes and UI polish on first `flutter run`.
- Firestore rules tests: the emulator could not be downloaded in the build environment. Run `rules-test` before trusting the rules.
- Cloud Functions against real Firestore/FCM/Anthropic: untested end to end.

**Not done / needs you:**
- Native home-screen widgets (see Setup 6), app icons, splash, store listings, product website.
- Legal: privacy policy, terms, health-app declarations, age-gate review per country, and qualified legal and security review (the blueprint requires this before launch).
- Medical content: bundled articles are starter text, not clinically reviewed. Have them reviewed and publish via the admin console.
- Solo mode has no shared checklist (checklists need a connected couple).
- Verify current Google Play / Apple Developer fees and health-app policies at submission time.

## Phase map

1 Core: auth, pairing, tracking, calendar, permissions, notifications. 2 Partner care: dashboard, tasks, shopping, preferences, check-ins.
3 Intelligence: analytics, estimates, assistant. 4 Commercial: premium gating, billing webhook, admin, stats. 5 Launch: see "Not done".
Free tier never gates essentials: tracking, consent controls, disconnecting, export and deletion.
