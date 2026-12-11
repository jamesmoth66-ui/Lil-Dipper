# Lil Dipper: architecture (v0.2, proposal for approval)

- **Status:** a proposal. Phase 2 of the master directive. Nothing below Phase 5 is built until the owner approves it.
- **Date:** 2026-12-11
- **Supersedes:** v0.1 (local-only, no account). The v0.1 decision log is kept in §12.
- **Evidence:** [PROJECT_STATUS.md](PROJECT_STATUS.md) (audit), [SYNC_DESIGN.md](SYNC_DESIGN.md), [SECURITY.md](SECURITY.md), [UI_DESIGN_SYSTEM.md](UI_DESIGN_SYSTEM.md)

## 1. Summary

Lil Dipper is a privacy-first, **local-first** cycle tracker and lifestyle companion for Android, iPhone and Windows. It is built with Flutter from one codebase.

- Each device holds the complete dataset in an **encrypted local database** and works fully offline.
- **Optional, end-to-end-encrypted sync:**
  - data is encrypted on the device before upload;
  - the server stores only ciphertext and sync metadata;
  - accounts are invite-only.
- Predictions, lunar maths and content selection all run **on the device**.
- No ads, analytics or attribution SDKs. Crash reporting is off by default; see SECURITY.md.

What changes from v0.1:
- sync is now a requirement;
- encryption at rest is mandatory;
- the schema moves to a sync-friendly shape;
- the product gains the willow, lunar and lifestyle modules.

## 2. Goals and non-goals

**Goals**
1. Fast, reliable logging from the home screen in one or two taps.
2. Explainable predictions with uncertainty. Recorded data is always visually distinct from predicted data.
3. Privacy as a feature:
   - encryption at rest and end to end;
   - minimal metadata;
   - full export and deletion.
4. The same data on every device, with offline edits merged safely.
5. A distinctive botanical and lunar experience (the living willow) that never gets in the way of tracking.
6. Proportionate infrastructure: free or cheap for a private group, with a credible path to public use.

**Non-goals for now:**
- payments, subscriptions or ads;
- social features;
- server-side processing of health data;
- AI features;
- Health Connect or HealthKit integration (a candidate for later);
- partner sharing;
- web app.

## 3. System overview

```
┌──────────────── Device (Android / iOS / Windows) ────────────────┐
│ Flutter UI (design system, willow, screens)                       │
│   │ Riverpod providers                                            │
│ Domain (pure Dart): predictions · cycle phase · moon/zodiac ·     │
│                     content rules · reminder planning             │
│   │                                                               │
│ Data: drift repositories ── SQLite3MultipleCiphers (encrypted)    │
│   │            └─ outbox (changes awaiting sync)                  │
│ Sync engine: HLC merge · encrypt/decrypt (libsodium)              │
│   │            └─ keys in OS keystore (flutter_secure_storage)    │
└───┼───────────────────────────────────────────────────────────────┘
    │ HTTPS (TLS) + E2EE payloads
┌───▼──────────── Supabase (London, eu-west-2) ─────────────────────┐
│ Auth (invite-only, email OTP) · Postgres with RLS:                │
│   devices · wrapped_keys · records(ciphertext) · cursors          │
│ No plaintext health data. No server-side business logic needed.   │
└───────────────────────────────────────────────────────────────────┘
```

## 4. Platform and technology

| Concern | Choice | Notes |
|---|---|---|
| Framework | **Flutter 3.50** (keep) | Android works today. iOS and Windows need scaffolding (`flutter create --platforms=ios,windows .`), tooling and platform guards. See the audit, §5. |
| State | Riverpod 3 (keep) | |
| Local database | **drift + sqlite3 with sqlite3mc** (encrypted) | A random 256-bit key in the OS keystore, set through `PRAGMA key` at open. Check `PRAGMA cipher` at startup so a silent fall-back to unencrypted SQLite is caught. |
| Key storage | flutter_secure_storage 11 | Android Keystore, iOS Keychain (`first_unlock_this_device`), and on Windows AES-GCM files keyed through Credential Manager. |
| Cryptography | **`sodium`** (libsodium via build hooks) | XChaCha20-Poly1305, Argon2id, sealed boxes, X25519, on all three platforms natively. |
| Backend | **Supabase** (London) behind a `SyncTransport` interface | Alternative: PocketBase on a small VPS. Comparison in §9. |
| Notifications | flutter_local_notifications | Add Darwin and Windows initialisation. Windows scheduling needs MSIX identity; verify that. |
| Biometrics | local_auth | Face ID, Touch ID, Android biometrics and Windows Hello. |
| Moon and zodiac | **Own Meeus implementation** (`domain/astro/moon.dart`) | Verified against JPL Horizons to within 0.02°. No AGPL ephemeris (`sweph`) is needed. |
| Willow | CustomPainter | See UI_DESIGN_SYSTEM.md §5. |
| CI | GitHub Actions | Android on ubuntu, Windows on windows-latest, iOS on macos (or Codemagic). See DISTRIBUTION.md. |

## 5. Data model (schema v2)

The principles stay: local calendar dates as epoch days, soft deletes, and categories defined in code. What changes is that every syncable record carries a version.

```
-- every syncable table has:
id          TEXT  UUIDv4 (random; never derived from content)
hlc         TEXT  hybrid logical clock "<millis>-<counter>-<deviceId>"  (orderable)
device_id   TEXT  who wrote this version
deleted     BOOL  tombstone (kept until all devices have synced past it)

period_day      (id, day, hlc, device_id, deleted)              -- replaces `periods` ranges
entry           (id, day, category, value, amount, extras, hlc, device_id, deleted)
                 unique(day, category, value) for set-like categories
note            (id, day, text, hlc, device_id, deleted)        -- journal text, LWW + conflict copy
setting         (key, value, hlc, device_id)                    -- per-key LWW
-- local-only (never synced):
outbox          (table, id, hlc)                                -- pending pushes
sync_state      (cursor, last_sync_at)
device_secret   -- lives in the OS keystore, not SQLite
```

- **Period days instead of ranges (fixes audit F7).** Each bled day is its own record. The ranges used for statistics are derived on read; the existing `PeriodRanges` logic is reused. Two devices marking different days merge cleanly.
- **Set-like entries** (symptoms, moods and so on) already store one row per value. With `unique(day, category, value)`, a deterministic id is used (`uuidv5(account_salt, day|category|value)`), so the same chip logged on two devices converges to one record. The salt is secret, so ids reveal nothing.
- **Migration from v1** happens in a drift migration in one transaction:
  - periods are expanded to days;
  - every row gets an `hlc` from its `updatedAt`;
  - the local device id is generated.
- **Backups:** `format: 2` adds the new tables, and import still accepts `format: 1`.

## 6. Synchronisation (summary)

Details are in [SYNC_DESIGN.md](SYNC_DESIGN.md).
- **Push:** outbox rows are serialised, encrypted per record with the account data key, and upserted. The server assigns a monotonic `seq`.
- **Pull:** fetch everything with `seq > cursor`, decrypt, and merge. A higher HLC wins. A tombstone wins only if its HLC is higher.
- **Conflicts:**
  - sets converge automatically;
  - settings use last-writer-wins per key;
  - a note edited on two devices keeps both versions, with the loser saved as a "conflict copy" note and a badge.
- **Triggers:**
  - when the app opens or comes to the foreground;
  - shortly after a local change;
  - a manual "Sync now" button;
  - on iOS and Android, opportunistic background fetch (best effort).
  - Realtime subscriptions are optional, not required.

## 7. Identity, devices and keys (summary)

- **Account:** an email one-time code via Supabase Auth, invite-only (public sign-ups off, admin invites). No passwords to leak. Passkeys come later.
- **Account data key (DEK):** a random 256-bit key. It is never sent in the clear. Copies of it are wrapped for:
  - each enrolled **device** (an X25519 sealed box to the device's public key);
  - a **recovery code**: 128-bit random, shown once as 24 words; Argon2id stretches it into a key that wraps the DEK.
- **New device:**
  - The new device signs in and generates a keypair.
  - An existing device approves it by scanning a QR code or comparing a 6-digit code, then uploads the DEK sealed to the new device's key.
  - With no other device available, the user enters the recovery code instead.
- **Revoke a device:**
  - its wrapped key and session are removed;
  - the DEK is rotated and every record is re-encrypted (the data is small);
  - the other devices pick up the new wrapped keys.
- **Losing every device and the recovery code means the synced data can't be recovered.** That is the honest consequence of end-to-end encryption; local data on surviving devices is unaffected.

## 8. Security posture (summary)

See [SECURITY.md](SECURITY.md). The mandatory controls:
- encryption at rest;
- end-to-end encryption;
- encrypted backups (an Argon2id passphrase);
- no health data in logs;
- no ad or analytics SDKs;
- app lock kept as a convenience layer, not the protection;
- FLAG_SECURE on Android, app-switcher blur on iOS, no-op on Windows;
- export and deletion of all data, locally and on the server.

## 9. Backend comparison and costs

| | Supabase | Firebase | PocketBase (VPS) | Cloudflare Workers + D1 | Appwrite |
|---|---|---|---|---|---|
| UK/EU data | **London** | London for Firestore; Auth location unclear | Germany/Finland (Hetzner) | EU only | Frankfurt |
| Flutter on Windows | Yes | **"Not for production"** | Yes | Plain HTTP | Yes |
| Per-user rules | Postgres RLS | Security Rules | API rules | Hand-written | Document permissions |
| Built-in auth | Yes (OTP, invites) | Yes | Yes | **No** | Yes |
| Lock-in | Low | High | None | Medium | Low/medium |
| Ops burden | None | None | **You run it** | Low | None |
| Cost, 5–20 users | $0* | $0 | ~€6 | $0 | $0* |
| Cost, ~1k users | ~$25 | ~$1–5 | ~€6 | $0–5 | $25 |
| Cost, ~50k users | ~$50–150 | ~$35–90 [A] | €10–25 + ops | ~$15–25 + auth build | $25 + overage [A] |

\* The free tier pauses after 7 idle days.

**Decision (proposed): Supabase**, with sync isolated behind `SyncTransport` so switching to PocketBase or self-hosting is a contained change. Because the server holds only ciphertext, a migration would just copy opaque rows.

## 10. Cross-platform specifics

| | Android | iOS | Windows |
|---|---|---|---|
| Build | Ubuntu CI (works) | macOS CI (Codemagic free tier or GitHub macOS runner) | windows-latest CI. Locally: install the VS 2022 "Desktop development with C++" workload. |
| Keystore | Android Keystore | Keychain | Credential Manager + AES-GCM |
| Biometrics | BiometricPrompt | Face ID / Touch ID | Windows Hello |
| Privacy screen | FLAG_SECURE (done) | Blur overlay on `applicationWillResignActive` | None needed (desktop). Optional "lock on minimise". |
| Notifications | Exact or inexact alarms (done) | UNUserNotificationCenter | Toasts (MSIX identity) |
| Files | SAF picker (done) | Files app | Native dialogs |
| Layout | Bottom nav | Bottom nav | **Navigation rail + two-pane layout** (calendar beside the day detail). Resizable, keyboard shortcuts. |
| Distribution | Signed APK / Play | TestFlight / App Store | MSIX via the Store or a signed installer |

## 11. Testing strategy (summary)

See [TESTING.md](TESTING.md):
- the domain stays pure and heavily unit-tested;
- repositories are tested against in-memory SQLite;
- the sync engine is tested with a fake transport and simulated multi-device timelines, including clock skew, offline edits and revocation;
- crypto is tested with known-answer vectors;
- widget tests stub the providers;
- accessibility guideline tests cover every new screen;
- real-device checklists for each platform.

## 12. Decision log

| # | Decision | Status |
|---|---|---|
| D1 | Local-first. ~~No account in v1~~ → **optional invite-only account for sync** | **Revised (proposed)** |
| D2 | Predictions on the device, deterministic and explainable | Accepted (implemented) |
| D3 | No third-party analytics, attribution or ad SDKs | Accepted |
| D4 | Flutter | Accepted (implemented) |
| D5 | Crash reporting: **none in private releases**; opt-in, EU-hosted, scrubbed reporting reconsidered before public release | Proposed |
| D6 | **Encrypt the database at rest (sqlite3mc)**: mandatory | **Implemented (M5)** |
| D7 | Backend: Supabase London behind `SyncTransport` | Proposed |
| D8 | E2EE: per-account DEK wrapped per device and by a recovery code. Primitives XChaCha20-Poly1305, Argon2id, X25519 via the pure-Dart `cryptography` package (libsodium builds failed on Windows; see SECURITY.md) | Accepted (revised M5) |
| D9 | Schema v2: period days, HLC versions, outbox | **Implemented (M5)**: the `device_id` column is folded into the HLC node; the old `periods` table is kept read-only as a safety net |
| D10 | Willow as code-drawn CustomPainter (no Rive/Lottie dependency) | Proposed |
| D11 | Own Meeus moon/zodiac implementation (no AGPL ephemeris) | Proposed (prototype verified) |
| D12 | Fonts bundled (Fraunces + Inter, OFL); never fetched at runtime | Proposed |

---

## Future Public Release Readiness

**Current capabilities (after M11):**
- invite-only accounts;
- end-to-end encrypted sync;
- encrypted local storage and backups;
- data export and deletion;
- private distribution channels (APK, TestFlight, MSIX).

**Changes required for a public product**

| Area | Change |
|---|---|
| Registration | Open sign-up with abuse controls (rate limits, email verification, CAPTCHA by the provider). Passkeys. |
| Recovery | A recovery-code flow tested with real users. Optional social or escrow recovery is explicitly **not** planned, because it weakens E2EE. Account deletion must also wipe server rows immediately. |
| Backend | Supabase Pro, point-in-time recovery, monitoring and alerts, rate limits on the records API, padding and batching to reduce metadata. A load test at 10× the expected use. |
| Support | A support email and help-centre FAQ (especially "lost recovery code"). An in-app diagnostics export that **excludes health data**. |
| Distribution | Play production (after the 12-tester, 14-day closed test), App Store review, Microsoft Store listing, privacy nutrition labels, data-safety forms. |
| Subscriptions (optional) | Store billing via RevenueCat or native APIs. Premium features gated locally. No health data goes to billing systems. |
| Content | Editorial review of nutrition and lifestyle content by a qualified professional. Source citations. Regional variants. |
| Localisation | Externalise strings. Dates and units by locale. |

**Expected costs:**
- At ~1k users, ~$25/month backend, plus the Apple $99/year and Google $25 one-off fees. [A] Both fees are from memory, not re-checked.
- At ~50k users, ~$50–150/month backend.
- Professional legal or regulatory advice, as a one-off: budget for it before launch.
- Optional opt-in crash reporting: Sentry, from $0 on the free tier, EU-hosted.

**Security considerations:**
- An independent security review of the crypto and sync protocol before launch.
- A dependency review and pinning policy.
- A vulnerability disclosure policy.
- A breach-response plan. E2EE limits what a server breach exposes, but emails and metadata would still be affected.

**Legal requirements (UK).** Not legal advice; confirm with a professional.
- **UK GDPR / DPA 2018:**
  - Menstrual and fertility data is **special category health data (Art. 9)**. Processing needs a lawful basis (Art. 6) **and** an Art. 9 condition, realistically **explicit consent**.
  - It also needs:
    - a **DPIA** (likely high risk);
    - a privacy notice in plain language;
    - records of processing;
    - a data processing agreement with Supabase;
    - an international transfer assessment for any non-UK sub-processors;
    - support for data subject rights (access, portability, erasure: already designed in);
    - ICO registration (data protection fee).
  - Ciphertext with keys held by the user is still personal data for the controller. E2EE helps greatly with security (Art. 32) and breach impact, but does not remove obligations.
  - The private friends-only release is likely still in scope, because a server operated by the owner processes other people's data. Keep a lightweight DPIA and consent screen from the start.
- **Medical device regulation (MHRA, UK MDR 2002):**
  - Software whose intended purpose includes contraception, fertility diagnosis or monitoring a physiological process for medical purposes **can be a medical device**. Calling it "wellness" does not exempt it; the intended purpose is judged from claims, marketing and functionality.
  - **Fertility awareness for contraception is a regulated medical purpose.**
  - Current mitigations, to keep:
    - the app explicitly says it is **not** contraception;
    - fertile windows are labelled estimates;
    - no diagnostic claims.
  - Before going public, get a regulatory opinion, especially for the "trying to conceive" and "avoid pregnancy" goals, BBT-confirmed ovulation, and any future "confidence" percentages.
- **Consumer law and store policies:**
  - Apple's and Google's health-data policies (no health data for advertising; a privacy policy URL is required);
  - accurate claims under the CAP Code if advertised;
  - age gating (13+ or 16+) and parental-consent considerations.
- **Astrology and spiritual content:** present it as interpretation, not fact. That is already the design rule.

**Scaling limitations of the current design:**
- Full re-encryption on key rotation is O(records). That is fine at personal scale, and chunking keeps it fine at public scale.
- Pull-by-sequence polling is efficient up to tens of thousands of users. Use Realtime only if latency matters.
- A single Postgres region; EU or UK only is intended.
- On-device predictions scale perfectly.
- Content updates ship with app releases. A signed content-pack download may come later, with no user data sent.
