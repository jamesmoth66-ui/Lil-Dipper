# Reconnaissance

The goal is to understand the Flo app's features, user flows, data model, platform and technology choices, and its network/API surface, so that we can design our own app. Findings are written in our own words. Raw tool output, decompiled code and extracted assets stay in `.local/` and are never committed.

## Status

| Area | Status | Notes |
|---|---|---|
| Public sources (website, store listings, privacy policy) | Not started | |
| Obtain app package | Done | Android 10.10.0 pulled from a BlueStacks (Android 13, x86_64) install via Google Play |
| Package inventory (manifest, permissions, components, SDKs) | Done | [01-manifest-and-features.md](01-manifest-and-features.md) |
| Technology stack (Kotlin/Java, React Native, Flutter, native libs) | First pass | Native Kotlin/Java app; see log |
| Feature map and user flows | First pass | Feature map from component names in 01; user flows not started |
| Code structure | First pass | [02-code-structure.md](02-code-structure.md) |
| Data model | First pass | Predictions (02); logged data and sync in [03-data-model-and-sync.md](03-data-model-and-sync.md) |
| Network / API surface | First pass | Hosts, 91 endpoint paths and OHTTP privacy routing in 03 |

## Log

Newest entries first. Each entry gives the date, what was examined, the method used and what was found.

### 2026-12-11: architecture proposal drafted
- The architecture (now v0.2) is in [../../ARCHITECTURE.md](../../ARCHITECTURE.md). It uses recon 01–03.

### 2026-12-11: logged-data model, sync, API surface
- Core user data is a Realm schema built around **cycles** and **point events**: every logged item has a category/subcategory, a value and a JSON extras bag. Sync works by sending changed objects and deletion records.
- There are 91 API paths across `api.owhealth.com` and related hosts.
- **`libapprelay.so` identified:** native Oblivious HTTP encapsulation, used with a Cloudflare relay to hide the user's IP from Flo.
- Details are in [03-data-model-and-sync.md](03-data-model-and-sync.md).

### 2026-12-11: code structure, predictions, server-driven UI
- Loaded the full APK in JADX with a 3 GB heap (48,145 top-level classes, about 30 s to load).
- Key findings: predictions are computed on the server (`v3/estimations/*` on `api.owhealth.com`) and only cached in the app. Much of the UI is server-driven JSON (`core.ui.constructor`). Details are in [02-code-structure.md](02-code-structure.md).

### 2026-12-11: manifest and feature map
- The full APK ran out of memory in JADX (1.5 GB heap on a 5.9 GB machine). Workaround: an analysis copy containing only the manifest and resource table (`.local/work/`). I raised `REA_JADX_HEAP_MIB` to 3072 for the code work; it takes effect at the next Claude restart.
- Decoded 223 components and 55 permissions. Findings are in [01-manifest-and-features.md](01-manifest-and-features.md).

### 2026-12-11: package obtained, first inventory
**Method:** installed from Google Play into a BlueStacks Android 13 (x86_64) instance, then pulled the files with adb. Inspected with REA (`inspect_apk_signature`, `inspect_artifact`) and by listing the ZIP entries. The files are kept locally in `.local/targets/flo-android-10.10.0/`.

**Package identity**
- Package `org.iggymedia.periodtracker`, version 10.10.0 (versionCode 99700751). Installer: Google Play.
- minSdk 32 (Android 12L), targetSdk 36.
- Split APKs: `base.apk` (89.6 MB), `split_config.x86_64.apk` (18.5 MB), `split_config.hdpi.apk` (1.2 MB).

| File | SHA-256 |
|---|---|
| base.apk | `0e3c13710f13c214cb41a8a39dda0e58e310f6e45f817096ccf406d7cd6a7f18` |
| split_config.hdpi.apk | `26a28468f298eab9a82efd48c65c9ed53c2bf215a5dbae79d695709741a5197e` |
| split_config.x86_64.apk | `46e18ee6f43ff8ca9ea44d83614288767b1caed385fa97055005983dd7a37376` |

**Signing (as the APK declares it; REA doesn't verify signatures, but Android verified them on install from Play):** APK signature schemes v2 and v3, with a single signer. Signing certificate SHA-256 `88c7b8d6e62dbdd3251681c8f185324ed665af11f03f008140f81661c1b25111`. No key rotation. A Play source stamp is present.

**Technology stack (first pass)**
- A native Android app written in Kotlin/Java. There are no Flutter, React Native or Hermes markers.
- Large codebase: 9 DEX files totalling about 61 MB.
- Native libraries in the x86_64 split:
  - `librealm-jni` → **Realm** local database
  - `librive-android` → **Rive** animations
  - `libsentry` → **Sentry** crash reporting
  - `libyoga` → Yoga flexbox layout engine (which UI framework uses it is still to be determined)
  - `libapprelay` (1 MB) → **unidentified**. A candidate for Ghidra analysis.
  - Plus support libraries: `libc++_shared`, androidx graphics, datastore.
- Google Play services modules are present for messaging (FCM), sign-in/identity, FIDO, **Fitness**, **Location**, measurement (analytics) and Blockstore.
- `assets/` holds 65 JSON/JS files, and the package includes 2 `.proto` files (these suggest protobuf is used somewhere).

**Next:** decompile the DEX code and manifest (JADX, apktool) to get the permissions, components, module/package structure and feature map. Run Ghidra on `libapprelay.so`.

### 2026-12-11: project start
- Fresh machine, empty repository. Starting from scratch.
- The target is Flo, a mobile app (Android/iOS) at flo.health. There's no desktop build.
- The toolchain is ready for native analysis (REA + Ghidra 12.2). Android tooling (adb, JADX, apktool) isn't installed yet.
