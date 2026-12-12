# Lil Dipper — project rules for Claude sessions

Private, independently designed menstrual health & lifestyle app (working name **Lil Dipper**),
inspired by the functional breadth of Flo. Targets Windows, Android and iPhone with
end-to-end encrypted sync.

## Start every session here
1. Read `documentation/PROJECT_STATUS.md` (current phase, next actions, blockers).
2. Read `documentation/DECISION_LOG.md` before changing anything architectural.
3. Check `documentation/AGENT_TASKS.md` for open work and owners.

## Ground rules
- **Phase gate:** no substantial application code until the owner approves reconnaissance + architecture.
- **Never fabricate findings.** Every inventory item carries a source tag
  (`OBS` observed in app, `PUB` public source with link, `KNOW` general knowledge — unverified).
- **Status ladder:** Inspected → Implemented → Tested → Verified. Only mark *Verified* with test evidence.
  Agents never verify their own work.
- **No Flo assets:** do not copy Flo's branding, illustrations, copy/articles, icons or distinctive UI.
- **Legitimate inspection only:** no bypassing auth, licensing, DRM, certificate pinning or platform
  protections; no extracting keys, credentials or proprietary content.
- **Owner's health data is sensitive.** Screenshots/exports from the owner's real Flo account go in
  `documentation/recon/private/` (git-ignored) and are never committed or sent to external services.
- **Never log plaintext health data.** Never hardcode secrets.
- Keep `PROJECT_STATUS.md` current at the end of each working block (it is the checkpoint).

## Branch
Development branch: `claude/elegant-keller-0dppx1`.
