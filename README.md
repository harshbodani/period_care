# Period Care (private build for two people)

A privacy-first couples' cycle app. She tracks; her partner sees only what she switches on.
Runs entirely on the **free Firebase Spark plan** (Auth + Firestore). No Cloud Functions, no card, no other secrets.

## How privacy works
- Her health data lives only under `users/{her uid}/...` — Firestore rules let only her read/write it.
- Her app writes a filtered copy to `couples/{id}/projections/{her uid}`. The **rules** reject any field she hasn't switched on (all sharing starts OFF), so the partner can't see more than she allows.
- Pairing: she creates a 6-digit code (valid 15 min); he enters it. Either of you can disconnect, which deletes shared data.
- Estimates are labelled as estimates; not a contraception or medical tool.

## Setup (browser only, nothing to install)
1. **Firebase console** → Add project (stay on the free **Spark** plan).
2. **Build → Authentication → Get started → Email/Password → enable.**
3. **Build → Firestore Database → Create database** (production mode, nearest region).
4. Firestore → **Rules** tab → replace everything with the contents of `firestore.rules` → **Publish**.
5. **Project settings → Your apps → Android** → package name exactly `com.periodcare.period_care` → Register → download `google-services.json`.
6. GitHub repo → **Settings → Secrets and variables → Actions → New secret**: name `GOOGLE_SERVICES_JSON`, value = entire contents of that file.
7. Repo → **Actions → Build Android APK → Run workflow**. When green, download **period-care-apk** from the run, unzip, install `app-release.apk` on the phone (allow installs from unknown sources).
8. Both of you create accounts. One picks *Track my own cycle* and creates a code; the other picks *Support my partner* and enters it.

If a run fails, open the red step and send the error text.

## Limits of the free, no-server design
- No push when the app is closed: reminders are scheduled **on each phone** whenever the app runs. Open it now and then.
- Her partner's view updates when her app runs; revoking sharing is applied by her app immediately.
- Rate-limiting of pairing attempts is per device only (rules can't count attempts).
- Per-symptom-category filtering is enforced by her app; the rules enforce the field-level consent.
- Email/password sign-in only. Android only via this route. No AI assistant, billing or admin console.
- Not medically reviewed; bundled articles are starter text.

## Status
- `reference/` — JS reference of the cycle/projection/reminder logic: `npm test` (15 pass).
- `app/test/` — Dart tests mirroring it (run in CI).
- `rules-test/` — Firestore rules tests (need the emulator: `npm test` there). **Not yet executed.**
- The Flutter app has not been compiled yet; expect a few fixes on first CI run.
