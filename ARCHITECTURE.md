# Architecture proposal: Lil-Dipper (draft v0.1)

- **Status:** draft for review. Decisions marked **[DECIDE]** need the owner's call.
- **Date:** 2026-12-11
- **Inputs:** recon notes [01](../recon/01-manifest-and-features.md), [02](../recon/02-code-structure.md), [03](../recon/03-data-model-and-sync.md)

## 1. Summary

Lil-Dipper is a **private, local-first cycle tracker**:
- Users log periods, symptoms and body signals.
- The app predicts upcoming periods and fertile windows **on the device**, using transparent rules.
- No account, server or tracking SDKs are needed. Data leaves the phone only when the user explicitly exports or backs it up.

This deliberately differs from the reference app. Flo computes predictions on its server, renders much of its UI from server-sent definitions, and ships several attribution and analytics SDKs. Our approach is simpler to build and run, and its privacy story is easy to explain.

## 2. Goals and non-goals

**Goals**
1. Fast, reliable logging of periods and common signals in a few taps.
2. Clear, explainable predictions: next period, fertile window and estimated ovulation, each with an uncertainty range.
3. Privacy by default: works fully offline, with no account, no ad or attribution SDKs, and an optional app lock.
4. The user owns their data: full export and import, and an optional encrypted backup.
5. Reminders: period due, pills/contraception, logging nudges.

**Non-goals (for now)**
- Community, social feeds, expert content, AI assistant.
- Server-driven UI, A/B experiments, paywalls.
- Pregnancy mode (a candidate for later).
- Any claim of use as **contraception or medical diagnosis**. Predictions are informational only, and the app must say so.

## 3. Scope

| | MVP (v1) | Later |
|---|---|---|
| Onboarding | Last period date, typical cycle and period length (optional), goal (track / conceive / avoid) | Richer profile |
| Logging | Period (start/end, flow intensity), symptoms, mood, discharge, sex (protected / unprotected), notes | Sleep, water, weight, sport, digestion, lochia |
| Fertility signals | Basal body temperature, LH ovulation tests, pregnancy tests | Cervical mucus details |
| Predictions | Next periods, fertile window, ovulation estimate, uncertainty ranges | Temperature-confirmed ovulation charting and insights |
| Views | Calendar (month), today screen, cycle history list | Charts (cycle length trend, BBT chart), statistics |
| Reminders | Period due, daily pill, logging reminder | Flexible repeat rules |
| Privacy | App lock (PIN / biometric), no network by default | Encrypted cloud backup (opt-in) |
| Data | Export / import (JSON + CSV) | Health Connect read/write |
| Modes | Track cycle, trying to conceive | Pregnancy mode, partner sharing |

## 4. Data model

Inspired by the reference app's flexible "event with category" pattern, but our own design and kept small. Stored in **SQLite**.

```
cycle_period
  id            TEXT  (UUID)
  start_date    DATE  (local calendar date, no time zone)
  end_date      DATE  NULL
  created_at, updated_at

entry                          -- every logged item
  id            TEXT  (UUID)
  date          DATE  (local calendar date)
  category      TEXT  (flow | symptom | mood | discharge | sex | bbt | lh_test | pregnancy_test | pill | note | …)
  value         TEXT  (subcategory key, e.g. "cramps", "positive")
  amount        REAL  NULL  (numeric: temperature °C, intensity 1–4, …)
  extras        TEXT  NULL  (JSON for rare fields)
  created_at, updated_at, deleted_at NULL   -- soft delete

reminder
  id, kind, schedule (JSON rule), enabled, last_fired_at

settings (key/value)
  goal, default cycle/period length, luteal length, units, lock enabled, …
```

Principles:
- **Local calendar dates, not timestamps,** for cycle data. Periods are calendar days, which avoids time-zone shift bugs.
- **A fixed category list in code.** Adding a category doesn't need a database migration.
- **Soft deletes plus `updated_at`** from day one, so a future sync or backup can merge changes.
- **Period days are derived from `cycle_period` ranges.** Flow intensity is stored as an `entry` row per day.

## 5. Prediction engine (on-device, deterministic)

These are standard published methods implemented independently, not the reference app's algorithm (which isn't in the app; see 02).

1. **Cycle length:** a weighted average of the last 6 completed cycles, with the most recent weighted highest. Cycles shorter than 15 days or longer than 90 days are excluded as outliers. With fewer than 2 cycles, fall back to the user's stated length or 28 days.
2. **Next period start** = last period start + predicted cycle length. Repeat for 3–6 future cycles.
3. **Uncertainty:** ± the standard deviation of recent cycle lengths, with a minimum of 2 days. The calendar shows this as a lighter "may start" band.
4. **Ovulation estimate** = next period start − luteal length (default 14 days, adjustable).
5. **Fertile window** = ovulation − 5 days to ovulation + 1 day.
6. **Confirmations (when the data exists):**
   - A positive LH test moves the ovulation estimate to the day after the test.
   - A sustained basal body temperature rise (the classic "3 days above the previous 6" rule) confirms ovulation after the fact. Confirmed ovulations then refine the user's personal luteal length.
7. **Irregular cycles:** if cycle variability exceeds 7–9 days, show a wider window and a gentle note rather than a precise date.

The engine is a **pure function from logged data to predictions**, recomputed whenever data changes. That makes it easy to unit-test against fixed scenarios.

## 6. Privacy, security and accounts

- **No account in v1.** The app works fully offline.
- **No third-party analytics, attribution or ad SDKs.** Any crash reporting must be opt-in and must not include health data. **[DECIDE]** whether to have crash reporting at all.
- **App lock:** PIN with optional biometric unlock. Hide content in the app switcher.
- **Encryption at rest:** use the OS's per-app sandbox, plus SQLCipher or equivalent if feasible on the chosen stack. **[DECIDE]** whether that's in the MVP.
- **Export/import:** a plain JSON file the user controls. A later opt-in cloud backup would be **end-to-end encrypted** with a user passphrase, so the server never sees plaintext.

## 7. Platform and technology **[DECIDE]**

The development machine has 5.9 GB of RAM and no Android phone; BlueStacks (Android 13) is used for testing. That constrains the tooling.

| Option | Pros | Cons |
|---|---|---|
| **A. Flutter (Dart)** *recommended* | One codebase for Android now and iOS later. Can be developed without Android Studio (VS Code + command-line SDK), which matters on this machine. Mature packages for SQLite (drift), notifications, biometrics and Health Connect. Runs on BlueStacks. | New language (Dart) if unfamiliar. Larger app size. |
| B. Native Android (Kotlin + Compose) | Best platform fit and first-class Health Connect support. Matches the reference app's stack. | Android only. Android Studio and Gradle are heavy on 5.9 GB of RAM. |
| C. Web app / PWA (TypeScript) | Lightest tooling, runs in any browser, easy to deploy. | Unreliable reminders on mobile, no Health Connect, weaker app lock and storage guarantees. |

Proposed stack if A is chosen:

| Concern | Choice |
|---|---|
| Language and UI | Flutter + Material 3 |
| State | Riverpod |
| Storage | drift (SQLite) |
| Notifications | flutter_local_notifications |
| App lock | local_auth |
| Prediction engine | Pure Dart package with unit tests |
| CI | GitHub Actions: analyse, test, build an APK |

## 8. Proposed structure (Flutter)

```
app/
  lib/
    core/          # dates, theme, routing, DI
    data/          # drift database, repositories, export/import
    domain/        # entities, prediction engine (pure Dart)
    features/
      onboarding/  calendar/  today/  logging/  history/  reminders/  settings/  lock/
  test/            # prediction engine scenarios, repository tests
docs/
```

## 9. Milestones

1. **M0, skeleton:** toolchain set up, app runs on BlueStacks, CI builds an APK.
2. **M1, logging + calendar:** onboarding, log periods and entries, month calendar.
3. **M2, predictions:** prediction engine with tests, calendar overlays, today screen.
4. **M3, reminders + privacy:** notifications, app lock, export/import.
5. **M4, polish:** history list, settings, accessibility, first test release.

## 10. Risks

| Risk | Mitigation |
|---|---|
| Predictions are mistaken for contraception | Clear wording, an onboarding disclaimer, and uncertainty shown visually |
| Accidentally copying the reference app | Clean-room rules in the repo README. Our own UI, copy and assets. No decompiled code. |
| Weak dev machine | Flutter without Android Studio. BlueStacks for testing. CI builds release APKs. |
| Data loss with no account | Prominent export, then a later encrypted backup |

## 11. Decision log

| # | Decision | Status |
|---|---|---|
| D1 | Local-first, no account in v1 | Proposed |
| D2 | Predictions computed on the device with a deterministic, explainable engine | Proposed |
| D3 | No third-party analytics, attribution or ad SDKs | Proposed |
| D4 | Platform/stack: Flutter (A) vs native Kotlin (B) vs PWA (C) | **[DECIDE]**; A recommended |
| D5 | Crash reporting (none vs opt-in) | **[DECIDE]** |
| D6 | Encrypting the database at rest in the MVP | **[DECIDE]** |
