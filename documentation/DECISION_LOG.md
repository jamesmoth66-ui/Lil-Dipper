# DECISION LOG

Format: ID · date · status (Proposed / Accepted / Superseded) · decision · alternatives · rationale · consequences.

---

## D-001 · 2026-12-12 · Accepted — Reconnaissance before code
**Decision:** No substantial code until reconnaissance and architecture are documented and approved by the owner.
**Alternatives:** Build a prototype in parallel.
**Rationale:** Owner's brief requires it; the architecture (especially E2E-encrypted sync) is expensive to change later.
**Consequences:** First deliverables are documents; slower visible progress at the start.

## D-002 · 2026-12-12 · Accepted — Source tagging & status ladder
**Decision:** Every inventory item is tagged `OBS` (observed in Flo by owner/Claude), `PUB` (public source, linked) or `KNOW` (general knowledge, unverified). Parity statuses: Inspected → Implemented → Tested → Verified.
**Rationale:** Prevents fabricated or assumed findings being treated as fact.
**Consequences:** Most items start as `PUB`/`KNOW` and must be confirmed by the walkthrough.

## D-003 · 2026-12-12 · Accepted — Split cloud / PC work
**Decision:** Documentation, research and architecture can happen in cloud sessions; reverse engineering, Android emulator, Windows builds and device sync testing happen on the owner's Windows PC (Ryzen 7, 32 GB RAM, RTX 3080). GitHub branch is the single source of truth.
**Alternatives:** All-cloud (can't run Ghidra/emulator/Windows builds); all-PC (fine, but loses ability to work while away).
**Consequences:** Every session must update `PROJECT_STATUS.md` and push.

## D-004 · 2026-12-12 · Accepted — Owner's real data stays out of git
**Decision:** Screenshots, exports and binaries from the owner's real Flo account live in `documentation/recon/private/` (git-ignored). Only de-identified written findings are committed.
**Rationale:** Reproductive health data is highly sensitive; GitHub is a third party.

## D-005 · 2026-12-12 · Proposed — Leading stack candidate (not decided)
**Proposal:** Expo / React Native (TypeScript) for Android + iOS; Windows via Tauri or React Native Windows; shared TypeScript packages for cycle/lunar/recommendation engines; local encrypted SQLite; E2E-encrypted sync.
**Alternatives to evaluate in Phase 2:** Flutter (single codebase incl. Windows), native Swift/Kotlin + separate desktop, PWA, Tauri 2 mobile.
**Status:** To be evaluated properly in `TECH_STACK_DECISION.md`; requires owner approval.

## D-006 · 2026-12-12 · Accepted: Product scope decisions from owner
- **Name:** "Lil Dipper" for now; can change later.
- **Sharing:** the app is personal by default. Optional, user-initiated cycle sharing with a chosen person (opt-in, revocable, with the user choosing what is shared). It needs E2E-compatible design (shared keys per recipient).
- **Pregnancy / trying-to-conceive modes:** out of scope for v1, but the data model should not block adding them later.
- **Astrology:** birth date, time and place are optional. If given, a natal moon sign is calculated (tropical/sidereal option); if not, only the current moon sign and transits are shown. The app explains why it asks and stores this data encrypted like health data.
- **iOS distribution:** pending; options explained to owner.

## D-007 · 2026-12-12 · Accepted: Reconnaissance subjects
- The owner's Flo install is **iPhone only, latest version, free tier**. Premium features are observable only from public sources (`PUB`).
- The owner is not the primary user of Flo/the app. The **primary user is the owner's partner**: she supplies the likes/dislikes and, if her account is used, real-usage screens. **To confirm:** whether the iPhone Flo account (and the requested export) is hers or a fresh account of the owner's. If it is hers, her consent is needed for screenshots and the export, and everything stays in `recon/private/`.
- **Android inspection route:** install Flo from Google Play inside **BlueStacks** on the PC, on a throwaway account with made-up data. This allows the onboarding walkthrough (section A) and static inspection of the package pulled with adb from that install. No third-party APK sites.
