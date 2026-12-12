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
