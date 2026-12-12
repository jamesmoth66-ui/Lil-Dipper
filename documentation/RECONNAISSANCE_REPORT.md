# RECONNAISSANCE REPORT

_Status: groundwork only — no first-hand inspection of Flo has happened yet._

## 1. Objective
Establish what Flo offers, from the user's point of view and technically, so an independently
designed app with comparable functional breadth can be specified. We document **behaviour and
features**, not Flo's code, copy, art or brand.

## 2. Subject
| Item | Value |
|---|---|
| App | Flo: Period & Cycle Health (Flo Health, Inc.) |
| iOS App Store ID | 1038369065 ([listing](https://apps.apple.com/app/id1038369065)) |
| Android package | `org.iggymedia.periodtracker` (`KNOW` — confirm on device) |
| Versions to inspect | **TBD — owner to record** (Settings → About in Flo, or the store page) |
| Account tier | **TBD** — free or Premium? (determines which features we can observe) |

## 3. Inspection scope & limits (legitimate methods only)
**In scope**
- Normal use of the app on the owner's own device and account; screenshots and screen recordings for internal reference.
- Store listings, Flo's public website, help centre, privacy policy, press releases, engineering blog posts.
- Flo's official "download your data" export of the owner's own data.
- Static inspection of the Android package from the owner's own install: manifest, declared permissions,
  bundled third-party library names, resource structure, framework identification (Ghidra for native `.so` libraries
  only where it answers a concrete question).
- Observing app behaviour: notifications, widgets, offline behaviour, Health Connect / Apple Health permissions.

**Out of scope (will not be done)**
- Bypassing authentication, subscription/licensing checks, root/jailbreak detection, certificate pinning or DRM.
- Intercepting or decrypting Flo's encrypted network traffic; calling Flo's private APIs.
- Extracting keys, credentials, tokens or proprietary content (articles, illustrations, ML models).
- Copying Flo's code, UI layouts, copy or assets into this project.

**iPhone:** App Store binaries are encrypted (FairPlay); decrypting them is out of scope. iOS inspection is
black-box only.

## 4. Environment findings (verified 2026-12-12)
| Environment | Available | Not available |
|---|---|---|
| Cloud session | Node 22, Java, git, Chromium/Playwright, web research | Ghidra, adb, apktool, Android emulator, Flo itself |
| Owner's PC (Windows, Ryzen 7, 32 GB, RTX 3080) | Owner's RE plugin installed; Ghidra status TBD | — to be inventoried in `recon/PC_SETUP.md` step 5 |

## 5. Public-source findings so far (`PUB`)
1. **Free vs Premium:** core cycle tracking, period/ovulation/fertile-window predictions are free; Premium adds
   daily personalised insights, expert video courses, deeper pregnancy features; v5.0 moved some free features
   (incl. many articles) behind Premium. ([App Store](https://apps.apple.com/app/id1038369065))
2. **Modes / goals:** track cycle, try to conceive, pregnancy (switchable later). ([Healthline](https://www.healthline.com/health/flo-period-tracker))
3. **Anonymous Mode** (Sept 2022): use without name/email/device identifiers; Flo published a whitepaper and
   open-sourced the technology. ([Flo](https://flo.health/flo-health-inc/news/anonymous-mode-whitepaper))
   → Relevant prior art for our privacy design.
4. **Symptom Checker** (2023, US, Premium) — not available in the UK/EU. ([Wikipedia](https://en.wikipedia.org/wiki/Flo_(app)))
   → Cannot be observed from the UK; also a regulated-medical-device risk — see RECONSTRUCTION_GAPS.
5. **Tech stack (public engineering posts):** native apps — Swift (iOS, SPM), Kotlin + coroutines/Flow (Android);
   content managed in Contentful. ([Flo engineering, Medium](https://medium.com/flo-health/super-app-evolution-building-a-platform-based-ecosystem-for-holistic-user-experience-fff9f9886a76),
   [Contentful case study](https://contentful.com/case-studies/flo-health))
   → Flo's choice of native apps is informative but not decisive for us (one-person private app, needs Windows).
6. **Regulatory history:** Flo settled with the US FTC (2021) over sharing health data with analytics/marketing
   SDKs. (`KNOW` — confirm source before citing) → reinforces our no-third-party-analytics rule.

## 6. Method for remaining work
1. Owner walkthrough (`recon/FLO_WALKTHROUGH_CHECKLIST.md`) → notes per section.
2. Claude converts notes into SCREEN_MAP, USER_JOURNEYS, inventory (`OBS`).
3. Technical inspection on PC (§3 scope) → TECHNICAL_FINDINGS, INTEGRATION_MAP.
4. Lead review; gaps into RECONSTRUCTION_GAPS; A–L summary to owner.
