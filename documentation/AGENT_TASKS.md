# AGENT TASKS

Status: `Todo` · `In progress` · `Blocked` · `Review` · `Done (verified by …)`.
An agent never verifies its own work; the lead architect (or QA agent) signs off.

## Workstreams
| # | Workstream | Phase active | Notes |
|---|---|---|---|
| 1 | Reverse engineering & app intelligence | 1 | Runs on owner's PC only |
| 2 | Product & UX research | 1 | Driven by owner walkthrough |
| 3 | Backend & data architecture | 2+ | |
| 4 | Frontend & design system | 2+ | |
| 5 | Cycle & prediction engine | 2+ | |
| 6 | Lunar & astrology engine | 2+ | Validate vs published ephemerides |
| 7 | Lifestyle & personalisation | 2+ | Evidence classification required |
| 8 | QA & testing | 1+ (strategy) | Independent verification |
| 9 | Security & privacy | 1+ (threat model) | |

## Phase 1 tasks
| ID | Task | Owner | Depends on | Status | Acceptance criteria / verification |
|---|---|---|---|---|---|
| T-101 | Documentation skeleton + project rules | Lead | — | Done (lead) | Files exist; README links resolve |
| T-102 | Public-source desk research → candidate inventory | WS2 | — | Done (lead) | Every item tagged PUB/KNOW with Unverified status |
| T-103 | Owner walkthrough checklist | WS2 | T-102 | Done (lead) | Covers every brief §4.1 area; capture instructions precise |
| T-104 | PC setup guide | Lead | — | Done (lead) | Owner can follow without prior Claude Code knowledge |
| T-105 | Record Flo versions/platforms available | Owner | — | Todo | Version numbers in TECHNICAL_FINDINGS §1 |
| T-106 | Walkthrough sections A–M | Owner + WS2 | T-103 | Todo | Notes per section; screenshots in recon/private |
| T-107 | Turn walkthrough into SCREEN_MAP / USER_JOURNEYS / OBS tags | WS2 | T-106 | Todo | Each screen has layout, actions, states |
| T-108 | Technical inspection (manifest, permissions, libraries, data formats) | WS1 | PC setup | Todo | Findings cite tool + artefact; limits in RECON_REPORT §3 respected |
| T-109 | Flo data export → format analysis | Owner + WS1 | — | Todo | Field list for an import feature; raw export stays private |
| T-110 | Threat model draft | WS9 | — | Todo | Assets, actors, data flows, STRIDE table |
| T-111 | Test strategy draft | WS8 | — | Todo | Levels, tools per platform, sync test matrix |
| T-112 | Lead review + A–L summary to owner | Lead | T-105…T-111 | Todo | Owner approval recorded in DECISION_LOG |
