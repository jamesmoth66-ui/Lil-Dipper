# Project status: Phase 1 audit

- **Date:** 2026-12-11
- **Branch audited:** `main` at `c70ce14`. This audit's work is on `m5/audit-architecture-design`.
- **Scope:** repository, code, database, prediction engine, UI, dependencies, CI, tests, release configuration, docs and security.

Every claim is labelled:
- **[V] Verified:** I ran it or read the code this session.
- **[A] Assumption:** not verified here.
- **[R] Recommendation.**

Related documents:
- [ARCHITECTURE.md](ARCHITECTURE.md): revised architecture
- [SYNC_DESIGN.md](SYNC_DESIGN.md): encrypted sync
- [SECURITY.md](SECURITY.md)
- [UI_DESIGN_SYSTEM.md](UI_DESIGN_SYSTEM.md): design proposal
- [ROADMAP.md](ROADMAP.md)
- [DISTRIBUTION.md](DISTRIBUTION.md)
- [TESTING.md](TESTING.md)

---

## 1. What has actually been completed

| Area | State | Evidence |
|---|---|---|
| Clean-room recon of the reference app | Done | [V] Three recon docs plus an index in `docs/recon/`. Binaries and decompiled output are git-ignored (`.local/`, `*.apk`, `*.dex`). No proprietary files are tracked; `git ls-files` checked. |
| Flutter app, Android only | M0–M4 done | [V] `app/` contains only the `android/` platform folder. **No `ios/` or `windows/` folders exist.** |
| Local database | Done | [V] drift 2.36 on SQLite. Tables: `periods` (date ranges), `entries` (one row per logged value), `settings` (key/value). Soft deletes and `updatedAt` on periods and entries. |
| Prediction engine | Done (calendar + LH) | [V] `domain/predictions.dart`: weighted mean of the last 6 valid cycles, SD-based spread, irregular flag, LH-confirmed ovulation, late handling. **Basal body temperature (BBT) is not implemented.** |
| Reminders, PIN/biometric lock, JSON backup, settings | Done (Android) | [V] Code read. Earlier device checks covered reminder alarms, the lock flow and FLAG_SECURE. Export/import through the system file picker and fingerprint were **not** tested on a device. |
| Icon, splash, dark theme, accessibility tests, release signing | Done | [V] A signed release APK verified with `apksigner` (v2 scheme). The keystore is outside the repo and `key.properties` is git-ignored. |
| CI | Working, one red run | [V] GitHub Actions runs analyse, test and a release APK build. The last run (`c70ce14`, which only added a skill folder) **failed in the release build step**, while the identical app code passed at `87f4ba0`. Logs need an authenticated `gh`, which isn't installed. **[A]** It is transient (dependency download or runner memory). It will re-run on the next push. |

## 2. What genuinely works ([V] this session)

- `flutter analyze`: no issues.
- `flutter test`: **35/35 passed** before this branch. With this branch: **59 passed** (35 existing plus 24 new: moon maths, cycle phase, lunar alignment, home preview).
- A release APK builds and the signature verifies (end of M4).
- The design-preview build runs on BlueStacks Android 13, with screenshots in `docs/design/img/`.
- On-device moon maths is checked against Meeus's worked examples and JPL Horizons (within 0.02°) and against USNO phase times (within 5 minutes). See [TESTING.md](TESTING.md).

## 3. What remains incomplete

| Item | Notes |
|---|---|
| BBT tracking and temperature-confirmed ovulation | The data model can hold it (`entries.amount`). There is no UI or engine rule yet. |
| CSV export | Not started. |
| Database encryption at rest | **Not implemented.** The SQLite file is plaintext inside the app sandbox. |
| Encrypted cross-device sync, accounts, device pairing | Not started; designed in [SYNC_DESIGN.md](SYNC_DESIGN.md). |
| iOS and Windows | No platform folders. Windows can't be built on this machine yet: `flutter doctor` reports no Visual Studio C++ workload. iOS can't be built on Windows at all; it needs macOS (a cloud Mac or CI). |
| Real-device testing | None on a physical Android phone or iPhone. |
| Crash-reporting decision | Open. The recommendation is in [SECURITY.md](SECURITY.md). |
| Signing-key backup | The keystore exists only on this PC. **It must be backed up by the owner.** |
| Journalling, lunar/astrology module, content cards, the willow | New scope. Only design previews exist on this branch. |

## 4. What needs fixing (bugs and weaknesses found)

> **Update, M5 (0.2.0):**
> - **Fixed:** F1 (sqlite3mc encryption at rest, key in the OS keystore, existing installs migrated in place), F2 (backups are now encrypted `.ldbackup` files), F3 (the PIN hash now sits inside the encrypted database), F4 (persistent, escalating lockout), F5 (notifications initialised for iOS, macOS and Windows), F6 (a "today" provider that refreshes at midnight and on resume), F7 (period days replace ranges), F8 (rows are keyed by day, category and value, so toggling reuses a row), F9 (an HLC per setting) and F10 (import merges by HLC).
> - **Partly fixed:** F11, with an in-app cover while the app isn't in front on every platform. A native iOS snapshot blur is still to come.
> - **Open:** F12–F14.
>
> **Update, M6 (0.3.0):** encrypted multi-device sync is code-complete and tested against a reference in-memory server. Running it live needs the owner's Supabase project ([supabase/README.md](supabase/README.md)).

| # | Finding | Severity | Evidence |
|---|---|---|---|
| F1 | **Health data stored unencrypted at rest.** The PIN or biometric lock only gates the UI. Anyone with file access (a rooted or backed-up device, or adb on debug builds) can read every entry. | High | [V] `drift_flutter` with default SQLite and no key |
| F2 | **JSON backup is plaintext.** The exported file contains all health data. | High | [V] `data/backup.dart` |
| F3 | The PIN hash and salt live in the same plaintext database. A 4–6 digit PIN can be brute-forced offline in seconds despite PBKDF2 at 60k iterations. | Medium (follows from F1) | [V] `core/pin_hash.dart`, `lock_*` settings |
| F4 | The failed-attempt lockout counter lives in memory, so restarting the app resets it. | Low | [V] `ui/lock.dart` `_blockedUntil` |
| F5 | Notifications are only initialised with Android settings. On iOS and Windows, `initialize` fails, the error is swallowed, and reminders silently never fire. | Medium for cross-platform | [V] `services/reminder_service.dart` |
| F6 | `predictionProvider` reads `LocalDate.today()` once. If the app stays open past midnight, "today", the cycle day and lateness go stale until something else changes. | Low | [V] `data/providers.dart:65` |
| F7 | **Periods are stored as ranges that are merged and split in place.** Two devices editing the same period offline would produce overlapping or duplicate ranges when synced. This blocks safe sync. | High for sync | [V] `PeriodRepository._apply` |
| F8 | Every toggle soft-deletes and re-inserts rows with new UUIDs, so tombstones pile up. That is harmless now but noisy for sync. | Low | [V] `repositories.dart` |
| F9 | Settings have no per-key timestamps, so concurrent setting changes can't be merged. | Medium for sync | [V] `Settings` table |
| F10 | Backup import replaces everything; it doesn't merge. That is acceptable for a restore, but it is not a sync mechanism. | Info | [V] |
| F11 | The FLAG_SECURE channel is Android-only. There is no app-switcher privacy on iOS (that needs a native blur) or Windows. | Medium for cross-platform | [V] `MainActivity.kt`, `lock.dart` |
| F12 | The Impeller renderer is turned off in debug builds only. On BlueStacks, release builds draw black backgrounds and the willow preview crashed once inside BlueStacks' GPU bridge (`/dev/bstpgaipc`, memmove). Software rendering works. **[A]** This is emulator-specific. It must be checked on real phones, especially low-end ones. | Medium (verification gap) | [V] logcat tombstone |
| F13 | The CI release step failed once (see above). | Low | [V] |
| F14 | Text styling uses Material defaults, and there is no design-token layer. Colours are hard-coded (`theme.dart`). | UX | [V] |

## 5. Does Flutter support all three target platforms?

| Dependency | Android | iOS | Windows | Notes |
|---|---|---|---|---|
| drift / drift_flutter / sqlite3 | ✓ | ✓ | ✓ | [V] By package metadata. Encryption via the sqlite3mc build hook works on all three ([research](#sources)). |
| flutter_riverpod, intl, uuid, crypto, timezone | ✓ | ✓ | ✓ | Pure Dart. |
| flutter_local_notifications 23 | ✓ | ✓ | ✓* | *Windows support exists. **[A]** Scheduled notifications on Windows need a packaged (MSIX) app identity; verify. The app also needs Darwin and Windows init settings (F5). |
| flutter_timezone 5 | ✓ | ✓ | ✓ | [A] By metadata. |
| local_auth 3 | ✓ | ✓ (Face ID/Touch ID) | ✓ (Windows Hello) | `biometricOnly` isn't supported on Windows. |
| file_picker 13 | ✓ | ✓ | ✓ | |
| path_provider | ✓ | ✓ | ✓ | |
| Custom `lildipper/window` channel | ✓ | ✗ | ✗ | Needs per-platform implementations or no-ops (F11). |

**Conclusion [V/A]:** nothing in the dependency set blocks iOS or Windows. The blockers are tooling (the Visual Studio C++ workload for Windows; macOS for iOS) and a handful of platform-specific code paths (F5, F11).

## 6. Is the database appropriate?

**[R] Yes. Keep drift and SQLite,** with three changes:
1. **Encrypt at rest** with SQLite3MultipleCiphers. sqlite3 3.x adds it through a build hook (`hooks: user_defines: sqlite3: source: sqlite3mc`), so no separate SQLCipher package is needed. The key is a random 256-bit key held in the platform keystore. Existing databases are migrated in place with `VACUUM INTO` + `PRAGMA rekey`.
2. **Schema v2 for sync:**
   - store per-day period marks instead of ranges (ranges become derived);
   - add hybrid-logical-clock versions and a device id on every record;
   - add per-key timestamps on settings;
   - add an outbox table.
3. Keep calendar dates as epoch days. This avoids time-zone bugs, and the existing tests cover it.

The sync design uses the database as the source of truth on every device, so offline use stays complete.

## 7. What is needed for encrypted synchronisation?

The summary is below; the full design is in [SYNC_DESIGN.md](SYNC_DESIGN.md).
- An identity: invite-only accounts (email one-time code) plus per-device keys.
- A per-account data key: XChaCha20-Poly1305 via libsodium (`sodium` package, native on all three platforms). It is wrapped for each enrolled device with sealed boxes and for a recovery code with Argon2id.
- A record-level, last-writer-wins-per-field replication protocol with hybrid logical clocks. Sets (logged chips) merge naturally; free text keeps a conflict copy.
- A dumb server that stores only opaque ciphertext, the record id, the version and a sequence number.
- Device pairing by QR or short code, revocation with key rotation, and an encrypted full backup.

## 8. Recommended backend

**[R] Supabase, London region (eu-west-2), with a thin `SyncTransport` interface so PocketBase or self-hosting stays a drop-in alternative.**
- **Why:**
  - It offers a UK data region.
  - Postgres row-level security restricts each user to their own rows.
  - Invite-only sign-up (turn off public sign-ups, send admin invites).
  - A mature Flutter SDK that lists Windows.
  - Low lock-in (standard Postgres, and it can be self-hosted).
- **Ruled out:** Firebase. Its Flutter Windows support is officially "not intended for production" ([research](#sources)). Cloudflare has no auth and no UK jurisdiction. Appwrite has no London region yet.
- **Caveats:**
  - The free tier pauses projects after a week of inactivity. That is fine while friends use the app daily; move to Pro at $25/month if it bites.
  - The server never sees plaintext, so residency matters only for metadata such as emails and timestamps.

## 9. Estimated infrastructure costs (per month, Dec 2026)

| Scale | Supabase (recommended) | PocketBase on a Hetzner VPS (alternative) |
|---|---|---|
| Private, 5–20 people | **$0** (free tier; pauses after 7 idle days) | ~€6 |
| Public beta, ~1,000 | ~$25 (Pro) | ~€6 |
| ~50,000 users | ~$50–150 (Pro plus compute) | ~€10–25, plus your own operations and backups |

Distribution fees on top:
- Apple Developer: $99/year, needed for TestFlight. [A] From memory, not re-checked.
- Google Play: $25 one-off, optional. [A] From memory.
- Microsoft Store: free for individuals.

Details are in [DISTRIBUTION.md](DISTRIBUTION.md).

## 10. Security risks (top items)

The full threat model is in [SECURITY.md](SECURITY.md).
1. F1/F2: plaintext data at rest and in backups.
2. Losing the account recovery code means losing synced data. This is by design under end-to-end encryption, so the user experience must make it clear.
3. The signing keystore has no backup.
4. Metadata leakage to the server: record counts and timing. Mitigate with batching, padding and opaque ids.
5. Supply chain: native crypto and SQLite builds come from pub packages. Pin versions and review them on upgrade.

## 11. Distribution requirements (summary)

- **Android:** a signed APK for private sideloading (works now). Optional Play Console internal or closed testing. New personal accounts need **12 testers opted in for 14 days** before they can publish to production.
- **iPhone:** a paid Apple Developer membership, a macOS build (cloud CI such as Codemagic or a GitHub macOS runner), and TestFlight. The first external build needs Beta App Review.
  - **Decision (2026-12-15): web home-screen app instead, for now** (TestFlight's cost ruled it out).
    - Built with `app/tool/build_web.sh` and hosted on Cloudflare Pages (free); setup is in `supabase/README.md` §6.
    - Weaker key storage, no Face ID, reminders via Web Push. See SECURITY.md §5a.
- **Windows:**
  - Option 1: an MSIX through the Microsoft Store, which is free for individuals and handles signing and updates.
  - Option 2: a direct installer. An unsigned Inno Setup installer triggers SmartScreen warnings. Azure Artifact Signing is not open to UK individuals.

## 12. UI/UX weaknesses of the current app

- Generic Material 3, seeded purple. No identity: the Today screen is a coloured circle and the period colour is clinical red.
- Logging needs a bottom sheet with many chips. There is no quick symptom or mood logging from home.
- No empty, loading or error states beyond defaults. No charts and no journalling.
- History is a plain list. There is no desktop layout or navigation.
- System fonts only, with no type scale or design tokens.
- Strengths worth keeping: clear prediction wording with ± ranges, the "Estimated" framing, accessibility tests (tap targets, labels, contrast, 2× text), and FLAG_SECURE.

## 13. Proposed willow implementation

**[R] Code-drawn `CustomPainter` with one fixed, seeded geometry and continuously interpolated seasonal parameters.** A working prototype is on this branch; see [UI_DESIGN_SYSTEM.md §5](UI_DESIGN_SYSTEM.md#5-the-living-willow).
- **Why not Rive or Lottie:**
  - Code drawing gives exact control over moon phase geometry, leaf density and atmosphere.
  - It adds no runtime dependency and no asset pipeline.
  - It produces tiny binaries and can be tested.
- **Leaves:** drawn as batched line segments, three draws per depth layer.
- **Frame rate:** throttled to about 30 fps, with a full stop under reduced motion.
- **Later:** Rive remains an option if hand-animated hero moments are wanted.

## 14. Proposed design system

A botanical editorial direction:
- Colours: sage, moss, bark, cream, river slate, deep botanical green, amber, muted lavender.
- Period marks in terracotta rather than clinical red.
- Typography: Fraunces (serif display) with Inter (UI). Both are SIL OFL and would be bundled, not fetched at runtime.
- Tokens in code (`lib/ui/design/tokens.dart`).

Full details are in [UI_DESIGN_SYSTEM.md](UI_DESIGN_SYSTEM.md).

## 15. Roadmap from M5

See [ROADMAP.md](ROADMAP.md):
- M5: foundation (encryption at rest, schema v2, platform scaffolding)
- M6: sync and accounts
- M7: design system and home
- M8: tracking, calendar and journal
- M9: predictions and BBT
- M10: Windows and iOS
- M11: private release
- M12: public readiness

## 16. Public release readiness

Documented in [ARCHITECTURE.md § Future Public Release Readiness](ARCHITECTURE.md#future-public-release-readiness). In short:
- **UK GDPR Article 9.** Health data is special-category data, which needs explicit consent, a DPIA, a privacy notice and processor terms with Supabase.
- **Medical device risk.** Under the MHRA, any contraception or fertility claim makes the software a medical device. Avoid that intended purpose and get legal advice before a public launch.
- Otherwise: scaling the backend, support channels, and recovery UX.

---

## Sources

Research was done on 2026-12-11. The pages read were:
- supabase.com/pricing
- Supabase regions docs
- firebase.google.com/docs/flutter/setup
- Cloudflare D1 and Workers pricing
- appwrite.io/pricing
- Hetzner price-adjustment notice
- drift encryption docs
- sqlite3 hook docs
- pub.dev pages for `sodium`, `cryptography`, `flutter_secure_storage`, `supabase_flutter`, `pocketbase`, `sentry_flutter`, `astronomia` and `sweph`
- USNO moon phases
- JPL Horizons API
- Apple TestFlight external testers
- Google Play testing requirements (answer 14151465)
- Microsoft Store free individual registration (Sept 2025)
- Azure Artifact Signing quickstart
- Sentry pricing and data-storage docs

Prices marked [A] were not re-checked.
