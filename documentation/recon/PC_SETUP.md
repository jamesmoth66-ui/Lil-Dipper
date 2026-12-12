# Moving work onto the Windows PC

About 20–30 minutes. Do steps 1–4 tonight; 5–6 can wait for the technical-inspection session.

## 1. Prerequisites
- **Git for Windows**: https://git-scm.com/download/win (Claude Code on Windows uses its Git Bash).
- **Node.js LTS** (22.x): https://nodejs.org — needed later for Expo/tooling.

## 2. Install Claude Code
In **PowerShell**:
```powershell
irm https://claude.ai/install.ps1 | iex
```
(Alternative if that fails: `npm install -g @anthropic-ai/claude-code`.) Then run `claude` once and sign in
with the same Claude account.

## 3. Get the project
```powershell
cd $HOME\Documents
git clone https://github.com/jamesmoth66-ui/Lil-Dipper.git
cd Lil-Dipper
git checkout claude/elegant-keller-0dppx1
mkdir documentation\recon\private
claude
```

## 4. Install plugins (inside Claude Code)
```
/plugin install context7@claude-plugins-official
/plugin install security-guidance@claude-plugins-official
/plugin install feature-dev@claude-plugins-official
/plugin install playwright@claude-plugins-official
/plugin marketplace add expo/skills
/plugin install expo@expo-plugins
```
Your reverse-engineering plugin is already on this machine. Then say to Claude:
"Read CLAUDE.md and documentation/PROJECT_STATUS.md and continue Phase 1."

## 5. Technical-inspection tools (for workstream 1)
- **Android Studio** (includes `adb`, SDK and the Android emulator): https://developer.android.com/studio
  Enable virtualisation (SVM) in BIOS if the emulator complains — Ryzen boards often ship with it off.
- **Ghidra** (needs JDK 21, e.g. Eclipse Temurin): https://ghidra-sre.org
- **jadx** (readable view of Android packages): https://github.com/skylot/jadx/releases
- Claude will check what's installed with: `git --version; node -v; java -version; adb version`.

## 6. Getting Flo's Android package from your own phone (only if you use Flo on Android)
With USB debugging enabled on the phone:
```powershell
adb shell pm path org.iggymedia.periodtracker
adb pull <path-from-above> documentation\recon\private\flo-base.apk
```
This copies the package already installed on your own device — no downloading from third-party APK sites
(those can be tampered with). The file stays in `private/` and is never committed.
If you use Flo only on iPhone, skip this; iPhone inspection is black-box only.

## Optional: let cloud sessions use the PC
Claude desktop app → Settings → Claude Code → Remote Control → add the `Lil-Dipper` folder. A cloud session can
then ask to run commands there (you approve each attach).
