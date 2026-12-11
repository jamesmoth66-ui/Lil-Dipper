# Machine setup

How to prepare any machine to work on this project. The project state lives in GitHub; everything below is local and must **not** be committed (no absolute paths, credentials, Ghidra project files or local databases).

## Required tools

| Tool | Version | Purpose | Check |
|---|---|---|---|
| Git | 2.4x+ | Source control | `git --version` |
| Git Credential Manager | bundled with Git for Windows | GitHub auth over HTTPS | `git config --system credential.helper` → `manager` |
| JDK (64-bit) | 25+ | Required by Ghidra 12.x | `java -version` |
| Ghidra | 12.2+ (12.x) | Native disassembly/decompilation | `%GHIDRA_INSTALL_DIR%\ghidraRun.bat` exists |
| Node.js | 22+ | Runs the REA MCP server (`npx rea-agents`) | `node --version` |
| Python | 3.12+ | Scripting, tooling | `python --version` |
| Claude Desktop / Claude Code with REA MCP | REA 7.x | Reverse-engineering tool server | `binary_session` reports Ghidra `available` |

Optional, depending on what the target turns out to be:

| Tool | When needed | REA setting |
|---|---|---|
| Android platform-tools (`adb`) | Target is an Android app on a device/emulator | `REA_ADB_PATH` or on `PATH` |
| JADX headless MCP JAR | Decompiling Android APKs | `REA_JADX_MCP_JAR` |
| apktool | Decoding Android resources | `REA_APKTOOL_COMMAND` |
| GitHub CLI (`gh`) | PRs/issues from the terminal | — |

## Setup steps (Windows)

1. Install Git for Windows, a JDK 25+ (e.g. Eclipse Temurin), Node.js LTS and Python 3 (`winget` works for all of these).
2. Download a Ghidra 12.2+ release from <https://github.com/NationalSecurityAgency/ghidra/releases> and extract it to a stable folder (not `Downloads`), e.g. `C:\tools\ghidra_12.2_PUBLIC`.
3. Point REA at Ghidra by setting a user environment variable, then fully restart Claude:
   ```powershell
   [Environment]::SetEnvironmentVariable('GHIDRA_INSTALL_DIR', '<path to ghidra_12.x_PUBLIC>', 'User')
   ```
4. Configure Git identity (once per machine):
   ```powershell
   git config --global user.name "<name>"
   git config --global user.email "<github noreply or email>"
   ```
5. Android decompilation (JADX for REA): download `jadx-headless-mcp-0.8.0-all.jar` from <https://github.com/1013503897/jadx-headless-mcp/releases/tag/v0.8.0> into a tools folder outside the repo. Check that its SHA-256 is `4b9a01c23845c123c217840182d2b5f2c26a7ca20dec3d08810b310fc80a2372`, then set the variable and restart Claude:
   ```powershell
   [Environment]::SetEnvironmentVariable('REA_JADX_MCP_JAR', '<path to jadx-headless-mcp-0.8.0-all.jar>', 'User')
   ```
   Flo's code is large (about 61 MB of DEX), so JADX's default 1.5 GB heap runs out. Set a bigger heap, sized to the machine's free RAM:
   ```powershell
   [Environment]::SetEnvironmentVariable('REA_JADX_HEAP_MIB', '3072', 'User')
   ```
6. Getting the target APK without an Android phone: in BlueStacks 5, create an **Android 11+ 64-bit** instance (the default Nougat 32-bit instance is too old for Flo), install Flo from Google Play, and turn on Settings → Advanced → ADB. Then copy the package off with BlueStacks' bundled `HD-Adb.exe` (in the BlueStacks install folder):
   ```powershell
   & "<BlueStacks dir>\HD-Adb.exe" connect 127.0.0.1:5555
   & "<BlueStacks dir>\HD-Adb.exe" -s 127.0.0.1:5555 shell pm path org.iggymedia.periodtracker
   # adb pull each listed path into .local/targets/flo-android-<version>/
   ```
7. App development (Flutter, no Android Studio needed):
   - Flutter 3.50.3 stable: get the Windows zip from <https://docs.flutter.dev/release/archive>, check its SHA-256 against Google's published value, and extract it to `<tools>\flutter`.
   - Android command-line tools from <https://developer.android.com/studio#command-tools>, extracted to `<tools>\android-sdk\cmdline-tools\latest`.
   - Install the SDK packages with the Android CLI (`sdkmanager` now forwards to it):
     ```powershell
     & "<tools>\android-sdk\cmdline-tools\latest\bin\android.exe" --sdk=<tools>\android-sdk sdk install platform-tools platforms/android-36 platforms/android-37.0 build-tools/37.0.0 ndk/28.2.13676358
     ```
   - Set `ANDROID_HOME=<tools>\android-sdk`, and add `<tools>\flutter\bin` and `<tools>\android-sdk\platform-tools` to the user PATH. Then run `flutter doctor`; the Android toolchain should show ✓.
   - Run on BlueStacks (Android 13 instance with ADB on):
     ```powershell
     cd app; flutter build apk --debug --target-platform android-x64
     adb connect 127.0.0.1:5555; adb install -r build\app\outputs\flutter-apk\app-debug.apk
     ```
     Use the SDK's `adb`, not BlueStacks' bundled `HD-Adb.exe`, which is an older version and they conflict. Debug builds turn off Impeller because BlueStacks renders it black.
8. Release signing (optional; without it release builds use the debug key):
   - Create a keystore **outside the repo**, for example `<home>\.android-keys\lil-dipper.jks`:
     ```powershell
     keytool -genkeypair -v -keystore <path>\lil-dipper.jks -alias lil-dipper -keyalg RSA -keysize 4096 -validity 10000
     ```
   - Create `app/android/key.properties` (git-ignored) with `storeFile=<path>/lil-dipper.jks`, `storePassword=…`, `keyAlias=lil-dipper` and `keyPassword=…`.
   - Back up the keystore and its passwords somewhere safe: updates must be signed with the same key.
   - Build with `flutter build apk --release` (add `--target-platform android-x64` for BlueStacks only). On BlueStacks, release builds show black backgrounds because Impeller is on; real phones render correctly.
9. Clone the repo: `git clone https://github.com/jamesmoth66-ui/Lil-Dipper`.
10. Verify: in Claude, ask for a REA `binary_session` check. The `ghidra` candidate must report `available`, and the Android tools (`inspect_android_package` etc.) must no longer report `provider_missing`.

## Local-only locations (never commit)

| What | Suggested location |
|---|---|
| Ghidra projects (`*.gpr`, `*.rep`) | `<repo>/.local/ghidra/` (git-ignored) or outside the repo |
| Original application binaries / extracted copies | `<repo>/.local/targets/` (git-ignored) |
| Secrets, API keys | `.env` (git-ignored); document names in `.env.example` |
| REA evidence bundles with target content | `<repo>/.local/evidence/` unless reviewed for redistribution |

## Known machine constraints

- Ghidra analysis is memory-hungry; on machines with < 8 GB RAM analyse one binary at a time and close other apps.
