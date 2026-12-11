# Security and privacy

- **Status:** current state, audited 2026-12-11, plus the proposed controls (to approve).
- **Reporting a vulnerability:** contact the repository owner privately. Do not open a public issue.

## 1. Data we handle

Data stored:
- period days and flow;
- symptoms, mood, discharge, sexual activity, ovulation tests and, planned, BBT;
- free-text notes and journal entries;
- goals and settings;
- with sync: an account email and device public keys.

All of this is **special-category health data**.

## 2. Threat model

| Adversary | Goal | Controls |
|---|---|---|
| Someone holding an unlocked or borrowed phone | Read the history | App lock (PIN or biometric), relock after 30 s in the background, privacy screen in the app switcher |
| Device thief, forensic copy, device backup, malware with file access | Read the database files | **Encryption at rest** (sqlite3mc, key in the OS keystore). OS sandbox. `android:allowBackup` reviewed. |
| Backend operator, a breach of Supabase or our project, legal compulsion of the provider | Read health data | **End-to-end encryption**: the server has ciphertext only. Opaque ids, padding. |
| Network attacker | Read or modify traffic | TLS, plus AEAD with AAD binding on every record |
| Malicious or compromised device of the same user | Keep access after it is lost | Revocation plus DEK rotation |
| The app developers and third-party SDKs | Profile users | No ad, analytics or attribution SDKs. No crash reporting by default. Dependencies reviewed. |
| Coercion (someone forces the user to unlock) | Read the data | Out of scope for v1. Ideas for later: a decoy PIN, hiding the notification content. |

## 3. Current state (audit findings)

| Control | State |
|---|---|
| App lock (PBKDF2-SHA256, 60k iterations, constant-time compare, biometric option) | ✓ Implemented |
| FLAG_SECURE (Android screenshots and app switcher) | ✓ Implemented, Android only |
| Discreet notification text | ✓ Implemented |
| Lock settings never exported | ✓ Implemented |
| Encryption at rest | ✗ **Missing (F1, high)** |
| Encrypted backups | ✗ **Plaintext JSON (F2, high)** |
| Offline brute force of the PIN | ✗ Possible because of F1 (F3) |
| Persistent lockout counter | ✗ In memory (F4) |
| iOS/Windows privacy screen | ✗ Not yet (F11) |
| Sensitive data in logs | ✓ None found. The only `debugPrint` is a reminder error with no health data. |
| Signing key | ✓ Outside the repo and git-ignored. ⚠ **No backup yet: the owner must back it up.** |

## 4. Mandatory controls (proposed, M5–M6)

1. **Database encryption at rest:**
   - sqlite3mc through the sqlite3 build hook;
   - a random 256-bit `dbKey` in flutter_secure_storage;
   - check with `PRAGMA cipher` at open;
   - in-place migration of existing databases (`VACUUM INTO` a temporary file, encrypt, swap, securely delete the old file).
2. **E2EE sync:** see [SYNC_DESIGN.md](SYNC_DESIGN.md):
   - libsodium XChaCha20-Poly1305;
   - Argon2id for the recovery code and backups;
   - X25519 sealed boxes for device enrolment.
3. **Encrypted backups by default** (`.ldbackup`, passphrase with Argon2id). Plaintext export becomes an explicit, warned option.
4. **PIN hardening:**
   - move the lockout counter and timestamps into the encrypted database;
   - exponential backoff;
   - the PIN wraps nothing and stays a UI gate. The documentation says this honestly.
5. **No sensitive data in logs:**
   - a lint or review rule: no `print` or `debugPrint` of model objects;
   - release builds strip `debugPrint`;
   - sync diagnostics report counts only.
6. **Privacy screen on every platform:** Android FLAG_SECURE (done), an iOS blur overlay, and an optional Windows "lock when minimised".
7. **Data rights:** export (encrypted, plus plaintext JSON and CSV), delete all data on this device, and delete synced data and the account.
8. **Dependency hygiene:**
   - `pubspec.lock` committed;
   - pin crypto and SQLite packages;
   - review changelogs on upgrade;
   - no packages that phone home (verify network calls at build review).
9. **Android backup:** set `android:allowBackup="false"`, or exclude the database and keystore-bound files with `dataExtractionRules`, so encrypted blobs aren't put in cloud backups that are useless or confusing without the key.
10. **Fonts and assets bundled.** No runtime fetching (for example `google_fonts` fetching), which would leak IP addresses and usage.

## 5. Crash reporting decision

**Recommendation: no crash-reporting SDK in private releases.**
- With 5–20 known users, direct feedback plus an in-app "Copy diagnostics" button suffices. Diagnostics hold the app version, platform and counts only, with **no health data or identifiers**.
- **Before a public release, reconsider opt-in crash reporting:**
  - off by default, explicit opt-in;
  - Sentry with EU data residency (`sentry_flutter` supports Android, iOS and Windows);
  - `sendDefaultPii=false`, no screenshots or view hierarchy, a `beforeSend` scrubber, no breadcrumbs of navigation labels that could reveal a cycle state.
- Self-hosted Sentry is too heavy for this project (it needs 16 GB+ of RAM).

## 6. Secrets handling

Never committed:
- keystores and `key.properties`;
- Supabase service-role keys;
- passwords and recovery codes;
- personal data;
- reference-app binaries.

The Supabase **anon** key and project URL are public by design. Security relies on RLS, which is reviewed and tested.

CI will get secrets only through GitHub encrypted secrets, and only when release signing in CI is approved.

## 7. Owner actions (outstanding)

- [ ] Back up the release keystore and `key.properties` offline, for example in a password manager plus a USB copy.
- [ ] Approve the encryption-at-rest plan (D6) and the sync and key design (D7/D8).
- [ ] Decide on crash reporting (D5; the recommendation is none for private releases).
