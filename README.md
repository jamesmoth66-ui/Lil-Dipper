# Lil-Dipper

Cycle-tracking app project. It starts with reconnaissance of the Flo app (flo.health) to understand what it does and how it behaves, then designs an independent implementation.

## Layout

| Path | Contents |
|---|---|
| `docs/recon/` | Reconnaissance log and findings about the reference app |
| `app/` | The Flutter app (Android today; iOS and Windows planned) |
| [PROJECT_STATUS.md](PROJECT_STATUS.md) | Verified audit of what exists and works |
| [ARCHITECTURE.md](ARCHITECTURE.md) | Architecture, decisions and public-release readiness |
| [SYNC_DESIGN.md](SYNC_DESIGN.md) · [SECURITY.md](SECURITY.md) | End-to-end encrypted sync; security and privacy |
| [UI_DESIGN_SYSTEM.md](UI_DESIGN_SYSTEM.md) | Design system and the living-willow proposal (`docs/design/img/`) |
| [ROADMAP.md](ROADMAP.md) · [CHANGELOG.md](CHANGELOG.md) | Plan and history |
| [DISTRIBUTION.md](DISTRIBUTION.md) · [TESTING.md](TESTING.md) | Releasing and testing |
| [`supabase/`](supabase/README.md) | Sync server schema and owner setup steps |
| `MACHINE_SETUP.md` | How to set up any machine to work on this project |
| `.local/` | Git-ignored working area: target binaries, Ghidra projects, raw evidence |

## Ground rules

- **Clean room.** Recon docs describe features, behaviour, data models and flows in our own words. Never commit decompiled code, copied source, extracted assets (images, strings, fonts, sounds) or Flo branding. Those stay in `.local/`.
- **No personal or health data** in the repo, including any captured from a real account.
- **Machine-independent.** No absolute paths, credentials or machine-specific config are committed. See `MACHINE_SETUP.md`.
