# Lil-Dipper

Cycle-tracking app project. It starts with reconnaissance of the Flo app (flo.health) to understand what it does and how it behaves, then designs an independent implementation.

## Layout

| Path | Contents |
|---|---|
| `docs/recon/` | Reconnaissance log and findings about the reference app |
| `docs/architecture/` | Architecture proposal and decisions for our own app |
| `MACHINE_SETUP.md` | How to set up any machine to work on this project |
| `.local/` | Git-ignored working area: target binaries, Ghidra projects, raw evidence |

## Ground rules

- **Clean room.** Recon docs describe features, behaviour, data models and flows in our own words. Never commit decompiled code, copied source, extracted assets (images, strings, fonts, sounds) or Flo branding. Those stay in `.local/`.
- **No personal or health data** in the repo, including any captured from a real account.
- **Machine-independent.** No absolute paths, credentials or machine-specific config are committed. See `MACHINE_SETUP.md`.
