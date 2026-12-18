# Changelog

## Unreleased: Web version for iPhone (home-screen app)

- **Flutter web build.** Installed to the iPhone home screen from Safari, so no Apple Developer account is needed.
  - Data is stored encrypted: SQLite3MultipleCiphers compiled to WebAssembly (`sqlite3mc.wasm`, checked against the sqlite3 package's pinned SHA-256), kept in IndexedDB.
  - The key is held in browser storage. That is weaker than the Android Keystore or iOS Keychain (see SECURITY.md).
  - Sync works unchanged against the same Supabase project.
  - Face ID / fingerprint unlock is hidden on the web; the PIN lock still works.
  - Backups use the browser's gzip. The recovery-code and backup key derivation runs on the main thread, so expect a few seconds' pause on a phone.
- **Reminders on the web via Web Push.**
  - The app keeps the reminder plan on the device for its service worker (`web/sw.js`).
  - The server stores only the endpoint, the times of day and the time zone (`push_subscriptions`).
  - A Supabase Edge Function (`send-reminders`), run every 5 minutes by pg_cron, sends empty pushes. The phone decides what each notification says.
- **Web polish:**
  - a loading splash;
  - backups saved through the iPhone share sheet (Save to Files);
  - web-accurate Settings wording;
  - "iOS web" device labels in sync.
- **If this browser loses the database key** (for example Safari cleared site storage), the app explains it and offers "Start fresh", so sync can restore the data.
- **Fix (all platforms):** a database that can't be opened now shows its explanation. Before, Riverpod's automatic retry kept the app on an endless spinner.
- **Willow animation now requests only ~30 frames a second** (was 60, of which half were identical). Measured on the GPU emulator: rendering halves (30 raster frames/s, ~5 ms each), with frames still evenly spaced.
- **Opens offline.** The service worker fetches the app's own files from the network first, so updates show at once, and keeps the last copy for use without a connection.
- `tool/build_web.sh` builds without Google's CDN and writes a strict Content-Security-Policy for Cloudflare Pages.
- The native database opener is split out (`db_common.dart`, `app_db.dart`), with no behaviour change. The release APK still signs with the same key.

## 0.4.0+4: M7 Design system and home (same branch)

- The botanical token theme now applies app-wide: cream and deep green surfaces, serif display type, rounded cards and sheets. Period and fertile marks use terracotta and sage-teal.
- **Today is the willow home:**
  - The scene follows the real cycle phase (season), tonight's moon and how the day feels.
  - A glass card shows the cycle or period day, the phase and the moon.
  - Two large quick actions: Period today / Not a period day, and Log today.
  - The prediction card.
  - Phase cards.
  - Logging drops a leaf, with a confirmation.
- **"How does today feel?"** (Calm, Low energy, Restless, Bright, Overwhelmed) is saved as a new `feeling` entry. It syncs and backs up like any other entry, and sets the willow's weather.
- **Moon sheet:**
  - Shows the phase, illumination, sign, cycle day and phase.
  - Shows the alignment of the current period start with the lunar month, with the "traditional, not scientific" disclaimer.
  - Ends with a reflection prompt.
- **Tests:** 106 in total (+4). Full-app tests run with reduced motion, so the willow shows a still frame.

## 0.3.0+3: M6 Encrypted sync (same branch)

- **Sync engine** (`lib/sync/`):
  - Pulls by server sequence, merges by HLC (newest wins) and pushes the outbox in batches.
  - Resumable after interruption.
  - Notes edited on two devices keep both texts.
- **End-to-end encryption:**
  - Records are padded to 256-byte buckets and sealed with XChaCha20-Poly1305 under the account data key.
  - The AAD binds the user, record id, key id and HLC.
  - Record ids are HMACs, so the server sees no categories, dates, values, notes or settings.
- **Accounts:**
  - Invite-only email-code sign-in.
  - The first device creates keys and a recovery code that the user must confirm.
  - New devices pair after comparing a 6-digit code.
  - Recovery works with the code alone.
  - Revoking a device rotates the data key, re-encrypts every record and kills that device's session.
  - Leaving keeps local data; "Delete synced data" removes everything on the server.
- **Server:**
  - `supabase/migrations/20261211000000_sync.sql`: RLS on every table and conditional upserts in `push_records`.
  - Pushes for each user are serialised, so paging by `seq` never skips a row.
  - Revoked sessions are refused.
  - Owner setup steps are in `supabase/README.md`.
- **App:**
  - Settings → Sync across devices.
  - Background sync on start, on resume, 4 s after changes and every 5 minutes.
  - Builds without `SUPABASE_URL` show that sync isn't set up.
- **Tests:** 102 in total (+24), including a three-device convergence fuzz test.

## 0.2.0+2: M5 Foundation (branch `m5/audit-architecture-design`)

- **Encryption at rest:**
  - The database uses SQLite3MultipleCiphers with a random key in the OS keystore.
  - Existing plaintext databases are encrypted in place on first launch, verified on Android 13 with v1 data preserved.
  - The app refuses to run on an SQLite without encryption support.
- **Schema v2:**
  - Period days replace ranges.
  - HLC version on entries and settings.
  - An outbox and device-local metadata.
  - Entries are unique per (day, category, value), so toggling reuses a row.
  - The v1 → v2 migration has tests against a raw v1 database.
- **Encrypted backups** (`.ldbackup`): XChaCha20-Poly1305 with an Argon2id passphrase key, derived off the UI thread with a progress dialog.
  - Import now **merges** by HLC instead of replacing.
  - Format 1 JSON files still import.
- **Fixes:**
  - The PIN lockout persists and escalates (F4).
  - Notifications initialise on iOS, macOS and Windows (F5).
  - "Today" refreshes at midnight and on resume (F6).
  - An in-app privacy cover shows while the app is in the background (F11).
  - A clear message appears if the database key is missing.
- **Platforms:** `ios/` and `windows/` projects (Face ID usage text, window title).
  - CI now builds Android, Windows and iOS (unsigned).
  - CI runs on milestone branches.
- **Dependencies:** added `cryptography`, `flutter_secure_storage`, `sqlite3` (sqlite3mc build hook) and `path`; removed `drift_flutter`.
- **Tests:** 78 in total (+19).

## Phase 1–3: audit, architecture and design (same branch)

Phases 1–3 of the master directive. No changes to the shipping app's behaviour.

- **Docs:**
  - PROJECT_STATUS.md (audit)
  - ARCHITECTURE.md v0.2 (moved from `docs/architecture/README.md`, revised for E2EE sync)
  - SYNC_DESIGN.md
  - SECURITY.md
  - DISTRIBUTION.md
  - TESTING.md
  - ROADMAP.md
  - UI_DESIGN_SYSTEM.md, with screenshots in `docs/design/img/`
- **Moon and zodiac maths** (`domain/astro/moon.dart`): Meeus Sun and Moon positions, phase naming, next phase instants, tropical sign. Verified against JPL Horizons and USNO.
- **Lunar alignment** (`domain/astro/lunar_alignment.dart`): White, Red, Pink and Purple Moon labels with disclaimers.
- **Cycle phase mapping** (`domain/cycle_phase.dart`): four phases and seasonal blending.
- **Willow scene prototype** (`ui/willow/`): CustomPainter, four seasonal palettes, real moon phase and reflection, five atmospheres, leaf-drop feedback, 30 fps throttle, reduced-motion still frame.
- **Design tokens and a home-screen design preview** (`ui/design/`, entry point `lib/preview_main.dart`).
- **Tests:** 24 new (moon, cycle phase, alignment, preview). Total 59, all passing.
- **Tooling:** `tool/render_willow_test.dart` renders the design images (not run in CI).

## 0.1.0+1: M4 (`87f4ba0`)

- App icon, splash screen, dark theme, onboarding disclaimer
- Accessibility tests: tap targets, labels, contrast, 2× text
- Release signing from `key.properties`; CI release APK

## M3 (`71f0e2b`)

- Reminders, PIN and biometric app lock with FLAG_SECURE, JSON backup and restore, Settings tab

## M2 (`c204be3`)

- On-device predictions on Today and Calendar: next period with spread, fertile window, ovulation, LH tests, late and irregular cycles

## M1 (`dd7eba6`)

- drift database, onboarding, day logging, calendar, history

## M0 (`fb613b2`)

- Flutter skeleton, CI, architecture draft
