# Roadmap

M0–M4 are complete (see CHANGELOG.md). Everything below needs the owner's approval of [ARCHITECTURE.md](ARCHITECTURE.md) and [UI_DESIGN_SYSTEM.md](UI_DESIGN_SYSTEM.md) first, except where marked *safe now*.

| Milestone | Scope | Acceptance criteria |
|---|---|---|
| **M5: Foundation** ✅ (0.2.0) | Encryption at rest (sqlite3mc with a keystore key, plus migration of existing installs); schema v2 (period days, HLC, outbox) with v1 migration; backup format 2 (encrypted `.ldbackup`, still imports v1); fixes F4, F5, F6; `flutter create` iOS and Windows folders with platform guards; CI matrix (Android, Windows, iOS build-only) | Existing installs upgrade without data loss (migration tests); `PRAGMA cipher` check passes on Android; app builds on all three platforms in CI; all tests green |
| **M6: Sync and accounts** ✅ code complete (0.3.0); live test waits on the owner's Supabase project | Supabase project (London), RLS, invite-only email OTP; libsodium key management; device pairing (6-digit code or QR); recovery code; sync engine with `SyncTransport`; device list and revocation with rotation; delete synced data | Multi-device convergence fuzz tests pass; manual test with two devices plus Windows; revocation test; recovery test |
| **M7: Design system and home** 🟡 core done (0.4.0): theme, live willow Today, quick log, feelings, moon sheet. Still to do: bundle the fonts, `LdCard`/`LdSheet` components, real-phone frame profiling | Bundle fonts; token-based theme; `LdCard`, `LdSheet` and the other components; willow integrated into Today with live cycle data; quick log; atmosphere entries; moon sheet; status-bar handling | Accessibility guideline tests on the new home; 2× text; reduced-motion still frame; frame time profiled on a real mid-range phone |
| **M8: Tracking, calendar and journal** | Calendar redesign (shape-coded marks, moon glyphs, two-pane on desktop); focused logging sheets; journal and notes with prompts; content cards with feedback and library; CSV export (*safe now*) | Every flow covered by widget tests; empty, error and success states implemented |
| **M9: Predictions** | BBT entry, chart and 3-over-6 confirmation; confidence wording; irregular and long-cycle handling; data-gap handling; luteal length learned from confirmations | Scenario tests for unusual patterns; "Estimated" versus "Confirmed" labelling everywhere |
| **M10: Windows and iOS** | Platform icons (iOS and Windows still use Flutter defaults); desktop layout and keyboard shortcuts; Windows Hello; MSIX packaging; iOS privacy blur, notifications, Face ID; TestFlight pipeline (cloud Mac) | Installs and runs on a real Windows PC and a real iPhone; real-device checklist passes |
| **M11: Private release** | Security self-review of the crypto and sync code; DPIA-lite and consent screen; privacy notice; signed APK, TestFlight build, Store MSIX; key backup confirmed | Release checklist in DISTRIBUTION.md is complete |
| **M12: Public readiness (docs)** | Update ARCHITECTURE.md § Future Public Release Readiness with findings from the private release; regulatory opinion; open-registration design | A reviewed go/no-go list |

## Owner decisions needed now

1. Approve or adjust the architecture (D5–D12 in ARCHITECTURE.md §12).
2. Approve or adjust the UI proposal (checklist in UI_DESIGN_SYSTEM.md §15).
3. Permission to install Visual Studio 2022 Build Tools (C++ workload, about 7 GB) for local Windows builds. CI on `windows-latest` works without it.
4. **Now:** create the Supabase project (London) and follow [supabase/README.md](supabase/README.md). That is the owner's account; Claude never handles its password.
5. Apple Developer membership ($99/year [A]) when iOS work starts (M10).
6. Back up the Android release keystore.
