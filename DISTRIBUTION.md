# Distribution

- **Status:** Android private builds work. iOS and Windows are planned (M10).
- **Dates:** prices checked 2026-12-11 unless marked [A] (unverified).

## Android

| Channel | Requirements | Notes |
|---|---|---|
| **Signed APK (private, now)** | The release keystore (exists, outside the repo); `flutter build apk --release` | Share the APK directly. Testers enable "install unknown apps". Updates must be signed **with the same key**, so back the key up. |
| Play Console, internal testing (optional) | Developer account, $25 one-off [A] | Up to 100 testers, near-instant. Production for **new personal accounts** needs a **closed test with 12+ opted-in testers for 14 consecutive days** first. |
| Split APKs | `--split-per-abi` | About 20 MB each instead of 59 MB for the universal APK. |

CI currently builds a debug-key-signed release APK as an artifact (sideload testing only). Signing releases in CI with the real key is optional and needs GitHub secrets.

## iPhone (iOS)

| Step | Requirement |
|---|---|
| Developer account | Apple Developer Program, $99/year [A] |
| Build machine | **macOS is required.** Options: Codemagic (free tier minutes), a GitHub Actions `macos` runner, or a borrowed Mac. This Windows PC can't build iOS. |
| Signing | Distribution certificate and provisioning profile, managed by Xcode or Codemagic. Kept in CI secrets. |
| TestFlight | Internal testers (up to 100, no review). **External testers (up to 10,000) need Beta App Review** for the first build of a version. |
| Capabilities | Face ID usage string, notifications, Keychain, background fetch. "Data Not Collected" privacy label where true. |
| App Store later | Review guidelines for health apps (no health data for advertising; privacy policy URL; no contraception claims unless regulated). |

## Windows

| Option | Pros | Cons |
|---|---|---|
| **MSIX via the Microsoft Store (recommended)** | Free individual developer registration (since Sept 2025). The Store signs the app. Automatic updates. App identity (needed for notifications). | Store listing and review. |
| MSIX sideload | No Store | Needs a trusted certificate. A self-signed one requires a manual certificate install on each PC. |
| Inno Setup `.exe` | Familiar installer | Unsigned means SmartScreen "unknown publisher" warnings. Azure Artifact Signing is **not open to UK individuals**; an OV certificate costs roughly £100–300/year [A]. |

**Build prerequisites:**
- Locally: Visual Studio 2022 with the "Desktop development with C++" workload. It is **not installed** on this machine; installing it needs the owner's approval.
- In CI: the `windows-latest` runner.

## Release checklist (all platforms)

- [ ] `flutter analyze` is clean and all tests pass.
- [ ] Version bumped in `pubspec.yaml`, and CHANGELOG updated.
- [ ] Encryption-at-rest check passes on the device (`PRAGMA cipher`).
- [ ] Real-device smoke test (TESTING.md checklist).
- [ ] No debug flags (Impeller override is debug-only), and no logging of data.
- [ ] Privacy text and disclaimers present.
- [ ] Signed with the release key; signature verified (`apksigner verify`).
