# TECHNICAL FINDINGS

_Every finding cites its method and artefact. Scope limits: RECONNAISSANCE_REPORT §3._

## 1. Versions inspected
| Platform | Version | Tier | Date | Inspected by |
|---|---|---|---|---|
| Android | TBD | TBD | | |
| iOS | TBD | TBD | | |

## 2. Public-source technical facts (`PUB`)
- Native apps: Swift (iOS, Swift Package Manager since 2020); Kotlin with coroutines/Flow (Android), some legacy Java/Objective-C.
- Content managed via Contentful (headless CMS).
- Anonymous Mode architecture described in a public whitepaper and open-sourced — **to read in Phase 2** as prior art for identity-unlinked sync.
Sources: RECONNAISSANCE_REPORT §5.

## 3. Android package inspection (`OBS`, PC only)
| Question | Method | Finding |
|---|---|---|
| Declared permissions | manifest via jadx/apktool | |
| Min / target SDK | manifest | |
| UI framework (Views / Compose) | class/package names | |
| Third-party SDKs (analytics, crash, ads, payments) | package names | |
| Local storage technology (Room/SQLite/…) | package names, `databases/` naming | |
| Health Connect usage | manifest permissions | |
| Widgets / background workers | manifest receivers/services | |
| Native libraries (`.so`) and purpose | file list; Ghidra only if needed | |

## 4. Black-box behaviour (`OBS`)
| Question | Method | Finding |
|---|---|---|
| Works offline? Which features? | airplane mode | |
| Notification timing/content | observation | |
| Export format | official data export | |
