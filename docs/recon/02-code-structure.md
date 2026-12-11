# 02: Code structure, predictions and server-driven UI

- **Source:** Flo Android 10.10.0 (`base.apk` SHA-256 `0e3c1371…7f18`), loaded in JADX via REA with a 3 GB heap. The class list was read directly from the DEX headers.
- **Method:** static analysis only (class, field and method signatures, plus DEX string tables). No code was run.
- **Date:** 2026-12-11

## Size and obfuscation

| Measure | Count |
|---|---|
| Classes in DEX (including inner classes) | 104,846 |
| Top-level classes (JADX) | 48,145 |
| App classes (`org.iggymedia.periodtracker.*`) | ~29,000 |
| App classes with obfuscated names | ~2,800 |

R8 is applied, but most of the app's own class and member names are kept. That makes the architecture easy to read.

## Module layout

The app uses a **modular clean architecture**, built from about 120 `core.*` modules and about 90 `feature.*` modules. Each module exposes an `*Api` interface and a Dagger component (`di/`), and is layered into `data` (remote/cache/mapper), `domain` (use cases, repositories) and `ui`. There's also an older layer (`ui`, `activities`, `newmodel`, `coordinators`, `network`, `serverconnector`).

Largest modules by class count:

| Module | Classes | Notes |
|---|---|---|
| core.ui (mostly `core.ui.constructor`) | 2,377 | Server-driven UI engine (see below) |
| feature.onboarding | 2,165 | Large quiz-style onboarding |
| feature.social | 1,878 | Community |
| ui (legacy) | 1,410 | Older screens |
| feature.cycle / core.calendar / feature.calendar | 643 / 579 / 477 | Cycle tracking and calendar |
| feature.pregnancy | 425 | |
| core.survey, core.cards, feature.stories | ~370 each | |
| core.virtualassistant + feature.virtualassistant | 323 + 279 | AI assistant |
| core.estimations | 244 | Cycle predictions (see below) |
| core.billing / core.premium / core.purchases | 235 / 123 / 69 | Subscriptions |

**Libraries:**

| Area | Libraries |
|---|---|
| Networking | Retrofit + OkHttp |
| JSON | Gson and kotlinx.serialization |
| Dependency injection | Dagger |
| Concurrency | RxJava 2 and Kotlin coroutines |
| Storage | Realm and Room |
| UI | Jetpack Compose, Glance, Media3 (video), Glide, Lottie, Rive |
| Content | Markwon (Markdown, `io.noties`) |
| Dates | Joda-Time |
| Health / integrations | Health Connect SDK, Auth0 |
| Attribution / tracking SDKs | AppsFlyer, Facebook SDK, **TikTok SDK** |
| Monitoring | Sentry |

## Finding: cycle predictions are computed on the server

`core.estimations` contains no prediction algorithm. Its job is to **fetch, cache and serve predictions computed by Flo's backend**:

- **Remote API:**
  - `GET v3/estimations/current` returns the current and future cycles.
  - `GET v3/estimations/past` returns past cycles. It's paginated: the client follows "next page" URLs until there are none.
  - Base host: `api.owhealth.com`. Authentication goes through `auth.flo.health` (Auth0).
- **Response model:** a list of estimations. Each one is a **cycle** plus a list of **intervals**:
  - Cycle: id, type (enum), start date (both UTC and local), length in days.
  - Interval: type, a "family" grouping, start and end day (offsets within the cycle), a weight/probability (float), a filter key, and deep links for status/info screens.
  - The intervals are presumably periods, fertile windows, ovulation and so on, with confidence weights. The actual values aren't confirmed yet.
- **Client side:**
  - The app caches predictions in a Room database (`EstimationsDatabase`) and refreshes them through a WorkManager job.
  - Refreshes are also triggered when the user's logged data syncs, when the day changes, and when the app comes to the foreground.
  - Local use cases are limited to arithmetic on the downloaded data: cycle day number, the position of a date relative to the current cycle, and splitting predictions into past, current and future.
- **Legacy path:** an older Realm model (`newmodel.ServerCycleEstimation`) and "legacy" mappers still exist. A use case reconciles the old estimations with the newer "master" estimations. *This partly answers why both Realm and Room exist: an ongoing migration from Realm to Room.*
- `ShouldShowPredictionsUseCase` and `IsFutureEstimationsAvailableUseCase` suggest that prediction visibility is gated, possibly by subscription or onboarding state.

**What this means for our design:** we can't learn Flo's prediction algorithm from the app because it isn't in the app. Our app needs its own prediction logic. We can design that independently, local-first, from published cycle-tracking methods and calendar arithmetic.

## Finding: much of the UI is server-driven ("UI constructor", UIC)

`core.ui.constructor` (~2,240 classes) is a rendering engine for **UI trees described in JSON and sent by the server**:

- Element types include layout containers (flex using Yoga, layered, edge, deck, carousel, list, scroll), basic widgets (text, image, button, switch, slider, text field, date and measurement pickers), and media (Lottie, Rive, video preview, stories).
- There are also domain widgets: symptom-logging panels, symptom score charts, temperature charts and day widgets, an editable calendar, paywall and premium blocks, quiz selectors for onboarding, and Ask Flo and symptom-checker headers.
- About 260 classes define **actions** (navigation, logging, purchases and so on) that the server can attach to elements.
- There are also templates (`TemplatesProvider`, `TemplateInstanceJson`), styles, accessibility metadata, impression tracking, and a "user data observer" that reacts to sync events.
- Screens that use it include the UIC calendar, cycle history, feature overview, search results, onboarding quizzes, paywalls and parts of the symptoms panel.

**What this means for our design:** Flo can change onboarding, paywalls and content screens without shipping an app update. That's powerful but expensive to build. For our first version, native screens are simpler. Whether we need server-driven UI is a later decision.

## Updates to open questions from 01

| # | Question | Status |
|---|---|---|
| 1 | What drives the UIC screens? | **Answered:** a server-sent JSON element tree rendered by `core.ui.constructor`. |
| 2 | Why both Realm and Room? | **Partly answered:** a migration from the legacy Realm model to newer Room caches. |
| 4 | Where are predictions computed? | **Answered:** on the server (`v3/estimations/*`); the client only caches and displays them. |
| 3, 5, 6 | `libapprelay.so`; anonymous mode; analytics data flows | Still open |

## Next

- Map the logged-data model, i.e. what the app *sends*: period days, symptoms, temperature and so on, and how it syncs to `api.owhealth.com`.
- Anonymous mode: how it changes identity and sync.
- `libapprelay.so` in Ghidra.
