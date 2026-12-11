# Testing

## How to run

```powershell
cd app
flutter analyze
flutter test
```

To render the willow design images, which are not part of CI and are written to `docs/design/img/`:

```powershell
flutter test tool/render_willow_test.dart
```

To run the home-screen design preview on a device:

```powershell
flutter run -t lib/preview_main.dart --dart-define=LD_PHASE=luteal
```

## Current suite

**59 tests** on branch `m5/audit-architecture-design`, all passing on 2026-12-11.

| File | Covers |
|---|---|
| `period_ranges_test.dart` | Mark, unmark, toggle; merge and split of period ranges; cycle day; cycle lengths |
| `predictions_test.dart` | Weighted cycle length, spread, irregular flag, fallback, late periods, LH-confirmed ovulation |
| `repositories_test.dart` | drift repositories against in-memory SQLite |
| `backup_test.dart` | Encrypted `.ldbackup` round trip with no plaintext leaks; wrong passphrase and tampered header rejected; merge keeps newer local edits; format 1 import; invalid files change nothing; lock keys excluded |
| `encrypted_db_test.dart` | sqlite3mc is loaded; keyed files unreadable without or with the wrong key; legacy plaintext file encrypted in place with no data loss; drift executor writes encrypted |
| `migration_test.dart` | A real v1 database (raw SQL) upgrades to v2: ranges become days, churned duplicates collapse, notes kept, old table preserved; later edits get newer HLCs and reuse rows |
| `hlc_test.dart` | Text order matches clock order; monotonic under stalled or backwards wall time; receive; future-skew clamp; tie-break; 500-step two-device fuzz |
| `lockout_test.dart` | Escalating delays; failure count persists in the database and resets |
| `sync_crypto_test.dart` | Sealed boxes (wrong key or tamper rejected); key pairs from seed; keyring encoding and rotation; recovery code format, normalisation and wrong code; HMAC record ids (stable across rotation, unlinkable across accounts); padding; AAD binding user, id and HLC; pairing code |
| `sync_engine_test.dart` | Changes reach other devices with no plaintext on the server; latest change wins, including deletes; concurrent note edits keep both; interrupted push loses nothing; server rejects older versions; stale offline edits lose; **fuzz: 3 devices × 150 random edits × 3 seeds with random outages converge exactly, with empty outboxes** |
| `account_test.dart` | First device, pairing with matching codes, local data merged on join; recovery code (right and wrong); revocation with key rotation and re-encryption, a stale device refreshing its key, the revoked device locked out, recovery after rotation; leaving and deleting synced data |
| `supabase_transport_test.dart` | HTTP contract with the SQL functions (mock client): invite-only OTP, token refresh and sign-out, push/pull shapes, `stale_key` and revoked errors mapped, keys and devices endpoints |
| `today_screen_test.dart` | Cycle day mapped to phase from predictions (including a long period); willow, cycle card, saving a feeling, moon sheet with disclaimer |
| `sync_screen_test.dart` | "Not set up" state (tap targets, contrast); sign-in with a wrong then right code, first-device setup, recovery code confirmation |
| `reminder_plan_test.dart` | Daily roll-over, period reminders, skipped while late |
| `pin_hash_test.dart` | PBKDF2 RFC 7914 vector; verify |
| `widget_test.dart` | Onboarding, tab switching, Settings rows (stubbed providers) |
| `accessibility_test.dart` | Tap-target, label and contrast guidelines on every tab, light and dark; no overflow at 2× text |
| `moon_test.dart` (new) | Meeus examples 47.a and 25.a; JPL Horizons longitudes (±0.02°); USNO and eclipse phase instants (±5–10 min); sign checks; day naming |
| `cycle_phase_test.dart` (new) | Phase boundaries, seasonal blending, short cycles, lunar-alignment classification on real dates |
| `preview_home_test.dart` (new) | Home preview content, moon sheet, phase switching, logging confirmation, accessibility guidelines, 2× text |

## Reference data used for astronomy tests

- Meeus, *Astronomical Algorithms*, 2nd ed., examples 47.a (Moon, 1992-04-12) and 25.a (Sun, 1992-10-13).
- JPL Horizons, geocentric apparent ecliptic longitude of date (quantity 31):
  - 2025-01-01 00:00 UTC: 293.9136°
  - 2026-03-19 01:23: 358.4467°
  - 2026-07-01 12:00: 296.2158°
  - 2027-01-01 00:00: 204.6139°
- USNO phase times:
  - full moon 2025-03-14 06:55
  - new moon 2026-03-19 01:23
  - full moon 2026-12-24 01:28
  - new moon 2027-01-07 20:24
- Eclipse instants: 2024-04-08 new moon; 2025-09-07 full moon.

## Conventions

- Domain logic is pure Dart and takes an explicit `today`/`now` so tests are deterministic.
- Widget tests stub the drift stream providers, because drift timers deadlock under the fake clock.
- Animated widgets are tested with `disableAnimations: true`, which stops the willow's ticker.
- Every new screen gets accessibility guideline checks and a 2× text-scale layout test.

## Planned (from M5)

- Encryption: the database opens with a key and fails without it; the plaintext-to-encrypted migration preserves every row.
- Sync: HLC property tests, multi-device convergence fuzzing, AAD-binding and revocation tests (see SYNC_DESIGN.md §13).
- Predictions: BBT 3-over-6 rule; missing data; very long and very short cycles; post-pill; data gaps.
- Golden images for the willow per platform (generated, not committed, to avoid cross-platform pixel differences).

## Real-device checklist (per release)

- [ ] Install over the previous version and confirm data is preserved.
- [ ] Onboarding → log a period → prediction appears → calendar marks.
- [ ] Reminder fires (set a time 2 minutes ahead).
- [ ] App lock: PIN, biometric, relock after 30 s in the background; privacy screen in the app switcher.
- [ ] Export, then import, through the system file picker.
- [ ] Willow animation is smooth; turning on reduced motion stops it; battery use is acceptable over 10 minutes.
- [ ] TalkBack/VoiceOver reads the home screen sensibly; large text works.

**Known emulator caveat.** BlueStacks draws release builds (Impeller) with black backgrounds, and crashed once in its GPU bridge while rendering the willow preview. Use `--ez enable-software-rendering true` for screenshots there. Real devices must be checked.
