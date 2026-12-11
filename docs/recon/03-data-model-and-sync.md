# 03: Logged-data model, sync and the API surface

- **Source:** Flo Android 10.10.0 (`base.apk` SHA-256 `0e3c1371…7f18`; `libapprelay.so` SHA-256 `0dc941b8…b853`).
- **Method:** static analysis only, via REA + JADX class/field/method metadata, the DEX string table and the ELF export table. No code was run, and no network traffic was captured.
- **Date:** 2026-12-11

## 1. Local data model

### Core user data (legacy Realm, `newmodel` package)

All user-logged data still lives in a Realm database. The core object types:

| Object | Purpose | Key fields (summarised) |
|---|---|---|
| **Cycle** | One menstrual cycle | id; local start and end dates of the period; period intensity (structured); pregnancy flag with local start, due and end dates and an end reason; source + source id (where the record came from); extra fields |
| **Point event** | **Every logged item** (symptom, mood, temperature, etc.) | id; category; subcategory; date + timezone; numeric value; source + source id; extra fields (JSON) |
| **Note** | Free-text daily note | — |
| **Scheduled repeatable event** | Recurring schedules, such as pills or contraception | id; category/subcategory; start and end dates; repeat rule (JSON); notification settings (JSON); extra fields |
| **Repeatable child point event** | One occurrence of a schedule (e.g. "pill taken") | — |
| **Profile** | Body and goal settings | birthday + its precision; height; goals for weight, steps, water and sleep; calorie norm; **average cycle, period and luteal-phase lengths**; usage purpose and sub-purpose (track cycle / conceive / pregnancy, etc.); extra fields |
| **User**, **Preferences**, **Installation** | Account, settings, device install | — |
| **Deleted object** | Deletion records kept so deletions can sync | — |
| **User-data sync info** | Sync bookkeeping | — |
| **Server cycle estimation** | Legacy copy of server predictions (see 02) | — |

**Design pattern:** a small fixed schema (cycle + point event) with **category/subcategory strings and a JSON "additional fields" bag**. That lets the server and app add new trackable things without changing the database schema.

### Logged-event categories

Category identifiers found in the code:

- **Cycle:** Period (start, end, intensity), Ovulation (fertile / non-fertile), Ovulation test, Pregnancy test
- **Body:** Symptom, Fluid (discharge), Digestion & stool, Temperature (basal body temperature, with deviation and trend), Weight
- **Mood and activity:** Mood, Sex / sexual activity, Sport, Sleep, Water
- **Contraception and medication:** Pills, Contraception
- **Other:** Disturber (things that disrupt the cycle, e.g. stress or travel), Lochia (post-birth bleeding)

Some subcategories are mutually exclusive within a category (an "exclusive events" rule), and there are dedicated paths for value-type events (temperature, weight, water, distance).

### Newer Room databases (partial migration away from Realm)

| Database | Purpose |
|---|---|
| Estimations | Server predictions (see 02) |
| Temperature deviation | Temperature analysis results |
| Health Connect change log | Pending exports to Health Connect |
| Plain / aggregated health data points | Raw and aggregated wearable / Health Connect data |
| Activity log | Usage/activity logs synced to the server |
| User, installation, products, target config, card feedback, pregnancy details | — |

The virtual assistant's conversation history is also stored locally in Realm.

## 2. Sync

- **Logged data (legacy sync engine):** the client keeps changed objects plus deletion records. A single "update objects" call sends the changed and deleted lists to the server and returns the merged result. *Hypothesis: last-write-wins per object.* Every object has a client-generated id and a source.
- **Newer sync paths:** `v2/userdata/` and `v2/users/`, profile/preferences sync, and separate pipelines for wearable/Health Connect data points (`hdps`) and activity logs.
- **Triggers:** WorkManager jobs with a retry worker. Syncs are also triggered when health data syncs, when the user's age or usage mode changes, and by "soft" and "hard" user-data refresh triggers. Background sync can be turned off.
- **Knock-on effects:** after logged data syncs, the app refreshes the server predictions (02). Server-driven UI screens can also watch for "point events changed", "estimations synced" and "profile updated" events and re-render.

## 3. API surface

### Hosts

| Host | Use (inferred) |
|---|---|
| `api.owhealth.com` | Main API: user data, predictions, sessions, feed and community, assistant (`/call/v1/...`) |
| `auth.flo.health` | Sign-in (Auth0) |
| `content.owhealth.com`, `health-pages.owhealth.com` | Content |
| `app.flo.health`, `flo.health` | Web, deep links, web purchases |
| `flo.privacy-gateway.cloudflare.com/relay` | **OHTTP relay** (Cloudflare) |
| `ohttp-gateway-bhttp-public.owhealth.com/ohttp-keys` | **OHTTP gateway** key configuration |

### Endpoint groups

There are 91 path strings in total. Grouped:

| Group | Examples (paths only) |
|---|---|
| Sessions / auth | `v1/sessions/login/third_party`, `…/restore`, `…/logout`, `…/tokens/relogin`, `…/auth-code-exchange`, `…/companion` |
| User | `v1/users/me`, `change_email`, `change_password`, `v1/users/me/accounts/{id}` |
| **Anonymous mode** | `v1/users/me/anonymized`, `v1/users/anonymized/finalization` |
| User data | `v2/userdata/`, `v2/users/`, `v1/installations` |
| Predictions | `v3/estimations/current`, `v3/estimations/past` |
| Insights | `v1/personal_insights`, `…/cycle_details`, `…/cycle_history`, `v1/streaks/{state,events}` |
| Feed & community | `/feed/v1/users/{userId}/cards`, `…/stories`, `…/video`, `…/social/{cards,groups,comments,experts,profile,bookmarks…}` |
| Assistant | `/call/v1/assistant/inbox/…`, `v1/assistant/sessions`, `v1/dialog_sessions/…` |
| Family | `/v1/family`, `…/invite`, `…/member/{id}` |
| Purchases | `/v1/web_purchase_session/{id}`, `…/claim`, `/v1/web_purchase_token/redeem` |
| Analytics | `/v1/analytics`, and the AppsFlyer SDK's own `/api/v1/app_sdk/…` |

## 4. Finding: Oblivious HTTP (OHTTP) for privacy

Flo routes some API traffic through **Oblivious HTTP**. Each request is encrypted for Flo's gateway and sent via a Cloudflare relay, so:

- the relay sees the user's IP address but not the content, and
- Flo's gateway sees the content but not the user's IP address.

| Piece | Evidence |
|---|---|
| Java/Kotlin client | `health.flo.network.ohttp.*`: an OkHttp interceptor that packs requests, a crypto-config provider and an encapsulator/decapsulator. It's switchable via `IsOhttpEnabledProvider`, with debug overrides through local `X-Local-Force-Ohttp-Enabled` headers. |
| Native crypto | **`libapprelay.so` is identified:** its exports are exactly the JNI methods of `OHttpNativeWrapper` (init, encapsulate request, get encapsulated request, decapsulate response, drop, last error), plus C-style `*_ffi` functions. *Hypothesis: a Rust OHTTP/BHTTP library behind a C FFI* (the string table names `lib-ohttp-plugin` and `lib-bhttp`). |
| Message formats | `message/ohttp-req` / `message/ohttp-res`, binary HTTP (BHTTP) |
| Key config | Fetched from the gateway's `/ohttp-keys` endpoint and cached. There's handling for stale configs. |

*Open:* which requests go through OHTTP (all requests, or only in anonymous mode or for sensitive endpoints) is decided at runtime. This needs a deeper look at `IsOhttpEnabledProvider`, or traffic observation.

**What this means for our design:** this is strong prior art for privacy. A local-first design (data never leaves the device unless the user opts in) avoids the need for it entirely. If we add cloud sync later, end-to-end encryption or OHTTP are options to evaluate then.

## 5. Status of open questions

| # | Question | Status |
|---|---|---|
| 1 | What drives the UIC screens? | Answered in 02 |
| 2 | Realm vs Room | Answered: core user data is still in Realm; newer features use Room |
| 3 | What does `libapprelay.so` do? | **Answered:** native OHTTP encapsulation (above) |
| 4 | Where are predictions computed? | Answered in 02 (server) |
| 5 | Anonymous mode | **Partly answered:** dedicated anonymize and finalize endpoints exist, and OHTTP is likely involved. The exact data flow is still open. |
| 6 | What goes to analytics / attribution? | Open. Firebase Analytics, AppsFlyer, Facebook and TikTok SDKs are present, plus Flo's own `/v1/analytics`. |

## Next

- Prediction interval types and values, and how the calendar presents them.
- The onboarding flow: what is asked, and what feeds the profile.
- Anonymous mode and OHTTP routing rules.
- Optional: observe a running session (BlueStacks + REA) to confirm the hypotheses above.
