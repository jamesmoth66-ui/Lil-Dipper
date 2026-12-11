# Changelog

## Unreleased: branch `m5/audit-architecture-design`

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
