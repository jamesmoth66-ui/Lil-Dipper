# 01: Manifest, permissions and feature map

- **Source:** Flo Android 10.10.0 (`base.apk` SHA-256 `0e3c1371…7f18`). The manifest was decoded with REA + JADX from an analysis copy that contains only the manifest and resource table (`.local/work/`), because loading the full APK ran out of memory on this machine.
- **Method:** static declarations only. Nothing here shows how the app behaves at runtime.
- **Date:** 2026-12-11

## Summary

The manifest declares 223 components: 167 activities, 4 activity aliases, 21 services, 27 receivers and 4 providers. Of these, 25 are explicitly exported. The code is organised as a large modular app under `org.iggymedia.periodtracker`, split into `core.*` (shared infrastructure) and `feature.*` (one module per product feature) packages. There is also an older layer in `ui.*` and `activities.*`. That suggests a long-lived codebase that has been migrated piece by piece.

## Permissions by purpose

| Purpose | Permissions |
|---|---|
| Network | INTERNET, ACCESS_NETWORK_STATE, ACCESS_WIFI_STATE |
| Reminders / notifications | POST_NOTIFICATIONS, SCHEDULE_EXACT_ALARM, RECEIVE_BOOT_COMPLETED, WAKE_LOCK, VIBRATE, FCM (C2D_MESSAGE, c2dm RECEIVE) |
| Background work | FOREGROUND_SERVICE, FOREGROUND_SERVICE_DATA_SYNC, FOREGROUND_SERVICE_MEDIA_PLAYBACK |
| **Health Connect: read** | menstruation, intermenstrual bleeding, ovulation test, cervical mucus, basal/body temperature, sexual activity, sleep, steps, distance, exercise, heart rate, HRV, resting HR, active/total calories, weight, height, plus background reads |
| **Health Connect: write** | basal body temperature, cervical mucus, ovulation test, sexual activity, sleep, weight |
| Activity tracking | ACTIVITY_RECOGNITION (Android and Google Play services) |
| Security | USE_BIOMETRIC, USE_FINGERPRINT, DETECT_SCREEN_CAPTURE |
| Monetisation | Play BILLING, CHECK_LICENSE |
| Attribution / advertising IDs | AD_ID, ACCESS_ADSERVICES_AD_ID, ACCESS_ADSERVICES_ATTRIBUTION, Play install referrer |
| Other | READ_BASIC_PHONE_STATE; Samsung and Huawei app-store helper permissions |

**Takeaway:** Health Connect is a major integration. Flo writes cycle-related records back to it as well as reading them. The absence of location permissions in the manifest is notable, even though the Play services location module is bundled.

## Feature map (from component and package names)

| Area | What the components suggest |
|---|---|
| **Startup and onboarding** | A startup dispatcher picks the entry point. Three launcher aliases (default, "Sale", "Premium") suggest the app icon or entry can change with subscription state. There are two onboarding generations (v1 and v2) and a welcome animation. |
| **Calendar and logging** | Several calendar screens (standalone, edit, settings, and a server-driven "UIC" calendar), a symptoms panel (full screen and bottom sheet), a timeline, and sleep editing. |
| **Cycle settings and insights** | Cycle settings, cycle history, cycle details, a cycle-length chart, and temperature insights. |
| **Charts** | Basal body temperature, weight, activity, water and general graphs. |
| **Lifestyle tracking** | Water intake options, lifestyle settings, sleep tracking (an activity-transition receiver and a sleep data receiver) and step/activity recognition. |
| **Reminders** | Notifications for cycle events, contraception and pills ("drugs"), interval notifications, a reminder list, and boot/next-day receivers that reschedule them. |
| **Pregnancy mode** | Switch on, week selection, activation, details, finish, baby born, editing and settings, plus a home-screen pregnancy widget built with Glance. |
| **Goal switching** | Switching between modes (likely: track cycle, get pregnant, pregnancy). |
| **Content** | Feed, vertical feed, stories, topics, video (with a media playback service), "Ask Flo" content, content preferences, and search. |
| **Community** | Social groups, comments, replies, bookmarks, expert blog, user profiles with nickname, tags, background and an avatar constructor. |
| **AI / assistant** | A virtual assistant (with images), a symptom checker (conditions), a well-being level screen (with a chat variant), "Flori" settings, and start-new-chat messaging. |
| **Partner and family** | Partner mode (invite, stop sharing, cancel invite) and family subscription management (join family). |
| **Accounts** | Sign-up promos, account creation, login, MFA, change email/password, user ID, relogin, web OAuth, Auth0 redirect and a "Flo auth" callback. |
| **Privacy** | **Anonymous mode** (status and setup wizard), GDPR screen, consent management, manage/restore user data, account deletion (with an exit survey), and an app lock (passcode/biometric). |
| **Subscriptions** | Subscription hub, payment-issue screen, HTML promos, referral codes, features overview, in-app review prompt. |
| **Integrations** | Health Connect (setup, data sources, permission rationale), Google Health deep link, **Oura ring** connector, and a **Wear OS** connector (an RPC service and a notification listener). |
| **Support** | Help centre proxy, help info, surveys, language settings. |
| **Debug** | Debug screens shipped in the release build (user, UI, scheduled pill reminders, other). |

## Architecture signals

- **Server-driven UI.** The `core.ui.constructor` package and several "Uic" screens (calendar, cycle history, feature overview, search "see all") point to screens laid out from server-sent definitions. Yoga, which is bundled natively, fits this: it's a flexbox layout engine typically used to lay out such server-defined UIs. *Hypothesis; to be confirmed in code.*
- **UI toolkits:** Jetpack Compose (a Compose tooling activity is present) alongside classic activities, plus Glance for widgets.
- **Persistence:** Realm (native library) and Room (an invalidation service) are both present. They may be old and new storage layers.
- **Background:** WorkManager and AlarmManager-style receivers handle reminders.
- **Third parties:**

  | Library / service | Purpose |
  |---|---|
  | Firebase | Messaging (FCM) and Analytics |
  | AppsFlyer | Install attribution |
  | Auth0 | Authentication |
  | Sentry | Crash reporting and performance monitoring |
  | Google Play Billing | Purchases |
  | Google Sign-In / Credential Manager | Sign-in |
  | Rive | Animations |
  | Health Connect SDK | Health data sync |

## Open questions

1. What drives the server-driven "UIC" screens, and which screens use them? (Requires code analysis.)
2. Why are both Realm and Room present: migration, or separate data domains?
3. What does `libapprelay.so` do? (Native; Ghidra.)
4. Where are cycle predictions computed: on the device, on the server, or both?
5. How does anonymous mode change data flow and storage?
6. Which data goes to AppsFlyer and Firebase Analytics, given that this is health data?
