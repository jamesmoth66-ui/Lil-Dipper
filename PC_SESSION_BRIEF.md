# Brief for Claude Code on the owner's Windows PC

You are continuing an existing project. Read this whole file before doing anything.

## 1. What this project is
**Lil Dipper**: a private, independently designed menstrual health and lifestyle app for Windows,
Android and iPhone. It aims to match Flo's functional breadth and add a lunar/astrology layer,
cycle-phase lifestyle guidance and end-to-end encrypted sync between devices. It is for the owner's
private use.

We are in **Phase 1: Reconnaissance**. **Do not write application code.** The owner must approve
the reconnaissance and architecture first.

## 2. Get the project state
- Repo: `https://github.com/jamesmoth66-ui/Lil-Dipper`, branch `claude/elegant-keller-0dppx1`.
  Clone it or pull it. If the owner's working folder is already a clone, `git pull` that branch.
- Then read, in this order: `CLAUDE.md`, `documentation/PROJECT_STATUS.md`,
  `documentation/DECISION_LOG.md`, `documentation/RECONNAISSANCE_REPORT.md`,
  `documentation/MASTER_FEATURE_INVENTORY.md`, `documentation/recon/FLO_WALKTHROUGH_CHECKLIST.md`.
- Create `documentation/recon/private/` if it is missing. It is git-ignored. Check with
  `git check-ignore documentation/recon/private/x` before putting anything in it.

## 3. Rules (also in CLAUDE.md)
- **Never fabricate findings.** Tag every finding `OBS` (observed this session, with the evidence path),
  `PUB` (public source, with a link) or `KNOW` (unverified general knowledge).
- **Legitimate inspection only.** Do not bypass authentication, subscription checks, root detection,
  certificate pinning or DRM. Do not intercept or decrypt Flo's traffic or call its private APIs. Do not
  extract keys, tokens, ML models or proprietary content. iPhone inspection is black-box only.
- **Do not copy** Flo's code, copy, illustrations, icons or distinctive UI into this project. Record
  behaviour and structure only.
- **The owner's real health data** (screenshots, data export, APK, Ghidra projects) stays in
  `documentation/recon/private/`. Never commit it, quote it in committed files, or send it to any
  external service or MCP server. Committed findings must be de-identified.
- Commit and push to `claude/elegant-keller-0dppx1` only. **Update `documentation/PROJECT_STATUS.md`
  at the end of each block of work.** It is the checkpoint the next session resumes from.

## 4. Work to do this session, in order

### Step 1: Inventory the PC (5 min)
Check what's available and record it in `RECONNAISSANCE_REPORT.md` §4: `git --version`, `node -v`,
`java -version`, `adb version`, Ghidra install path and version, jadx/apktool if present, Android
Studio and emulator, and the reverse-engineering plugin and its skills.

### Step 2: Ask the owner three questions (record answers in TECHNICAL_FINDINGS §1)
1. Which device(s) is Flo on: Android, iPhone or both?
2. Which Flo version? (Flo → Settings → About, or the store page.)
3. Free or Premium?

### Step 3: Android technical inspection (only if Flo is on Android)
- Ask the owner to connect the phone with USB debugging enabled, then pull **their own installed** package:
  `adb shell pm path org.iggymedia.periodtracker`, then `adb pull <each path> documentation/recon/private/apk/`
  (it may be split APKs). Never download APKs from third-party sites.
- Use jadx/apktool to fill in `TECHNICAL_FINDINGS.md` §3: permissions, min/target SDK, UI framework
  (Views or Compose), third-party SDKs (analytics, crash, ads, payments, attribution), local storage
  tech, Health Connect use, widgets, background workers and native libraries.
- Use Ghidra or the RE plugin **only** to answer a specific question that static resources can't
  (for example, what a native `.so` library is for). Don't produce large dumps of decompiled code.
- Write findings as short facts with the method used. Put no decompiled code in committed files.

### Step 4: Guide the owner through the Flo walkthrough
Follow `documentation/recon/FLO_WALKTHROUGH_CHECKLIST.md`. Do it section by section, **C, B, D first**,
then E, F, I, J, K, G, H, L, M. Section A (onboarding) only if the owner is happy to use a throwaway
account or the Android emulator.
- Tell the owner exactly what to open and capture for one section at a time. Wait for their notes
  and screenshots (saved in `recon/private/<section>/`), then read them.
- For each section, update:
  - `SCREEN_MAP.md`: one entry per screen using the template.
  - `USER_JOURNEYS.md`: step-by-step journeys.
  - `MASTER_FEATURE_INVENTORY.md`: change confirmed rows to `OBS` / `Observed`, delete rows that
    don't exist, add anything new, and write full detail cards for Critical and High priority features.
  - `RECONSTRUCTION_GAPS.md` and `INTEGRATION_MAP.md` where relevant.
- Ask the owner to **request their Flo data export** early (Settings → privacy / download my data).
  When it arrives, analyse its **format only** and document the field structure in TECHNICAL_FINDINGS §4,
  for a future "import from Flo" feature.

### Step 5: Black-box checks
Airplane-mode behaviour, notification timing and wording, widgets, and Health Connect / Apple Health permissions.

### Step 6: Wrap up each block
Update `PROJECT_STATUS.md`, `AGENT_TASKS.md` (T-105 to T-109) and `FEATURE_PARITY_MATRIX.md`
(Inspected column). Commit with a clear message, then push.

## 5. When reconnaissance is complete
Don't start Phase 2 automatically. Tell the owner reconnaissance is complete and offer the next step:
the architecture deliverables (SYSTEM_ARCHITECTURE, TECH_STACK_DECISION, DATABASE_SCHEMA,
API_SPECIFICATION, SECURITY_ARCHITECTURE, SYNCHRONISATION_ARCHITECTURE, DEPLOYMENT_PLAN) and the A–L
summary for approval. The leading stack candidate is in DECISION_LOG D-005 (Expo/React Native + a Windows
target, shared TypeScript engines, encrypted local SQLite, E2E-encrypted sync). It is **proposed, not
decided**. Evaluate it properly against Flutter and the other options.

## 6. Known open items
- The GitHub repo is currently **public**. Remind the owner to make it private before any sensitive
  findings are pushed, if they haven't already.
- iOS builds will need Expo EAS cloud builds plus an Apple Developer account (£79/yr), or a Mac.
  This is a decision for the owner later.
