# Lil Dipper: UI/UX design system and proposal (v1)

- **Status:** approved. **M7 (0.4.0) built the core into the app:** the token theme is applied app-wide, and Today is the willow home with live cycle and moon data. Fonts and the shared components are still to come. The original preview:
  - the willow painter (`app/lib/ui/willow/`);
  - design tokens (`app/lib/ui/design/tokens.dart`);
  - a home-screen preview (`app/lib/ui/design/preview_home.dart`, run with `flutter run -t lib/preview_main.dart`).
- **The shipping app is unchanged.** The preview is a separate entry point.

Screenshots below come from the running preview on Android 13 (BlueStacks) and from renders made by `tool/render_willow_test.dart`. The moon data in the screenshots is real, for 11 December 2026: a waxing crescent, Moon in Capricorn. The cycle data is sample data.

---

## 1. Overall visual direction: "a living botanical journal"

- **Feel:** calm, editorial, natural, a little magical. Think of a beautifully printed field guide, not a clinical dashboard or a cartoon.
- **One hero, many quiet surfaces.** The willow carries the atmosphere; everything else is restrained: cream paper, soft tints, generous spacing, and serif headings used sparingly.
- **The willow is an ambient indicator.** Information is always also given in text: "Cycle day 14 · Ovulation phase · Estimated".
- **Honesty in the visuals.** Recorded data uses solid fills; predictions use soft or outlined treatment and the word "Estimated".
- **Never at the expense of function.** Period, Symptom, Mood and Note logging sit directly below the hero.

## 2. Colour palette

| Token | Hex | Use |
|---|---|---|
| `deepBotanical` | `#1F3A2E` | Primary (light theme), headings on cream |
| `sage` | `#8FA98A` | Seed colour, selected states, follicular accents |
| `moss` | `#6E7F4E` | Nourish cards, Note action |
| `bark` | `#5B4636` | Illustration trunk, rare strong accents |
| `cream` | `#F5F0E6` | Light surface ("paper") |
| `riverSlate` | `#4F6670` | Secondary text accents, Symptom action |
| `amber` | `#C08A3E` | Ritual cards, Mood action, luteal accents |
| `lavender` | `#9A8FB5` | Spiritual cards, lunar accents |
| `twilight` | `#1A2340` | Night scenes, dark-mode hero |
| `period` | `#B4533C` | **Terracotta**, recorded period (replaces clinical red `#E5484D`) |
| `periodPredicted` | `#E9C3B6` | Predicted period (soft fill plus dashed outline) |
| `fertile` / `fertileSoft` / `ovulation` | `#3F8A7A` / `#CFE3DC` / `#2E6B5C` | Fertile window and ovulation |
| `surfaceDark` / `inkDark` | `#151B17` / `#EDE8DC` | Dark theme |

**Rules:**
- Colour is never the only signal. Calendar marks also differ by shape: a solid dot for recorded data, a ring for predicted, a diamond for ovulation.
- Text contrast is at least 4.5:1, checked by the existing `textContrastGuideline` tests.
- Seasonal scene palettes (sky, water, foliage) live in `WillowPalette` and do **not** drive UI chrome. The chrome stays consistent across phases, so the app never feels like it is changing theme every few days.

## 3. Typography

| Role | Proposed font | Size / weight | Notes |
|---|---|---|---|
| Display (sheet titles, onboarding) | **Fraunces** (SIL OFL) | 30 / regular, optical size high | Editorial serif; used sparingly |
| Titles (cards, sections) | Fraunces | 18–20 | |
| UI text | **Inter** (SIL OFL) | 15 body, 13 secondary | Clear at small sizes |
| Labels | Inter | 12 / 600, letter-spacing 1.1, uppercase | "CYCLE DAY", "TONIGHT" |
| Cycle numbers | Inter, light weight | 44 / 300, **tabular figures** | So digits don't jump |

- The fonts are **bundled in the app** and never fetched at runtime (privacy).
- The preview currently uses the system serif and sans as stand-ins.
- All sizes scale with system text size. There are 2× overflow tests.

## 4. Component system

These live in `lib/ui/design/`, are built from tokens and are reused everywhere:

| Component | Description |
|---|---|
| `LdCard` | Paper card with a 20 px radius and a 1 px tinted border. Variants: content, stat, warning. |
| `LdGlassPanel` | Blurred translucent panel, **only over the willow** (cycle summary). Has a fallback for low-end and reduced-transparency devices. |
| `LdQuickAction` | Large tinted tile with icon and label (Period, Symptom, Mood, Note). 48 px+ targets. |
| `LdChip` / `LdChoiceChip` | Logging values and atmosphere choices |
| `LdSheet` | Bottom sheet with a 28 px radius and drag handle. Used for the moon, logging and details. |
| `LdDialog` | Confirmation and destructive actions (red text only for destructive) |
| `LdBadge` | "Estimated", "Confirmed", "Conflict copy" |
| `PhaseIndicator` | Four-segment ring or linear bar for the cycle phase, with the current segment labelled |
| `LunarIndicator` | Small drawn moon (same geometry code as the willow moon) plus phase name and sign |
| `CalendarDay` | Solid fill or dot for recorded, ring for predicted, diamond for ovulation, today outline. Semantics labels. |
| `Chart` primitives | Cycle-length history, BBT line with cover line, symptom frequency. Clear axes, legend, accessible summary text. |
| `WillowView` | The scene. Parameters: season, moon elongation, atmosphere, controller to drop a leaf. |
| States | `EmptyState` (illustrated: a single willow leaf), `LoadingState` (subtle shimmer), `ErrorState` (plain words plus a retry), `SuccessToast`, `PermissionCard` (explains before the OS prompt) |

## 5. The living willow

### 5.1 Implementation

- **Approach:** a Flutter `CustomPainter` with **one fixed, seeded geometry**:
  - trunk, fork and limbs;
  - 72 hanging strands on three depth layers;
  - 34 leaf positions per strand.
- **What changes between seasons:**
  - colour, through `WillowPalette`, with eased interpolation;
  - leaf density (28% in winter → 100% in summer);
  - light and night level;
  - particles.
- It is the **same tree in every phase**, and it transitions smoothly: the last day of each phase blends half-way to the next (`PhasePosition`).

![Four seasons of the willow](docs/design/img/sheet-seasons.png)

*Menstrual / winter, Follicular / spring, Ovulation / summer, Luteal / autumn. The same geometry throughout.*

![Transitions](docs/design/img/sheet-transitions.png)

*Between-season blends at 0.5, 1.5, 2.5 and 3.5. These are what the user sees on the last day of each phase.*

**Why code, not Rive, Lottie or SVG frames:**
- Exact control (the moon's shape from real astronomy, leaf density as data).
- No extra runtime.
- Tiny install size.
- Deterministic, so it is testable.
- No designer pipeline needed for every change.
- Rive remains an option later for bespoke hero moments.

**Performance and battery:**
- Leaves are drawn as batched round-capped line segments: 3 draw calls per depth layer.
- The reflection draws every other strand.
- The ticker is throttled to about 30 fps and runs only while visible.
- `RepaintBoundary` isolates the scene.
- With **reduced motion** on, there is no ticker at all: one still frame, and logging feedback becomes a static ripple.
- **[A]** Low-end real devices still need profiling. One option is a "simple scene" setting that halves the strand count.

### 5.2 Moon and reflection

- The moon is drawn from the **real Sun–Moon elongation** (Meeus, verified; see TESTING.md): crescent through gibbous with the correct terminator, waxing lit on the right for the northern hemisphere.
- The reflection sits in the pond with a gentle shimmer.
- Tapping the moon opens the moon sheet.

![Moon phases on the willow](docs/design/img/sheet-moons.png)

*New, waxing crescent, first quarter, waxing gibbous, full, waning gibbous, last quarter, waning crescent.*

**[R] Southern-hemisphere option:** a setting that mirrors the moon, derived from the device locale or chosen by the user.

### 5.3 Ambient interactions

- **Logging feedback:** after any log, one leaf falls from the canopy, touches the water and sends out two ripples (about 5 s total). It is subtle and never blocks input.
- **Atmosphere, chosen by the user and never inferred:**
  - Still water: calm
  - Mist: low energy
  - Breeze: restless (stronger sway)
  - Warm sun: bright
  - Rain: overwhelmed
- The choice is stored as that day's log (an `atmosphere` entry), so it also becomes a mood-like record the user deliberately made.

![Atmospheres and leaf drop](docs/design/img/sheet-atmospheres.png)

*Still, Mist, Breeze (motion only), Warm sun, Rain, and the luteal scene with a falling leaf and a ripple.*

## 6. Home screen concept

| Ovulation (summer) | Menstrual (winter) |
|---|---|
| ![Home, ovulation](docs/design/img/home-ovulation.png) | ![Home, menstrual](docs/design/img/home-menstrual.png) |

| Follicular (spring) | Luteal (autumn) |
|---|---|
| ![Home, follicular](docs/design/img/home-follicular.png) | ![Home, luteal](docs/design/img/home-luteal.png) |

**Hierarchy:**
1. Minimal brand and settings.
2. The willow, about 56% of the height.
3. A glass cycle panel: **Cycle day N**, "*Phase* phase · Estimated", and moon phase plus sign (tappable).
4. Quick log: Period, Symptom, Mood, Note.
5. Spiritual, Nourish and Ritual cards for the current phase (horizontal).
6. "How does today feel?" atmosphere chips.
7. Bottom navigation: **Today, Calendar, Moon, Journal, Insights**. Settings and profile sit behind the top-right icon.

**Notes and fixes found while previewing:**
- Status-bar icons now follow the scene (light on night skies); fixed after the menstrual screenshot was taken.
- The cards need a "useful / not for me" control and a "See all" link to the general library (§8).
- The quick-log tiles open focused sheets: Period is a one-tap toggle for today with flow on a second tap; Symptom, Mood and Note open short sheets.

## 7. Moon sheet

![Moon sheet](docs/design/img/moon-sheet.png)

The sheet contains:
- the phase name (display serif);
- facts as chips: % lit, Moon in *sign*, cycle day, current phase;
- **alignment** (White, Red, Pink or Purple Moon cycle), with a meaning and **a disclaimer that it is a traditional interpretation, not science**, and that no alignment is better or worse;
- an optional reflection prompt.

The astrology interpretation is **off by default** in Settings ("Show astrology and spiritual content"). The alignment is computed from the user's latest recorded period start, never a predicted one.

## 8. Spiritual, Nourish and Ritual content rules

- Starter content is in `lib/ui/design/phase_content.dart`. It is gentle and optional, and nutrition copy is general. No claims of hormonal effects, no calorie or weight content, no supplements.
- **Personalisation:**
  - each card has 👍 "Useful" and "Not for me" (dismiss);
  - preferences: dietary pattern (vegetarian, vegan and so on), exercise likes, content types on or off;
  - cards learn locally, never on a server.
- **General library:** all content is browsable regardless of phase (Journal → Library).
- **Copy rule:** "Some people find…" and "If it feels right…", never "During luteal you need…".
- Before a public release, a qualified nutrition professional reviews the content and sources are cited in-app.

## 9. Calendar concept

- A month grid on cream paper.
- **Recorded period:** a terracotta filled circle. **Predicted period:** a soft terracotta ring with a dashed outline. **Fertile window:** a sage-teal band behind the days. **Ovulation:** a diamond. **Today:** a bold outline. **Logged other data:** a small dot.
- A tiny moon glyph on new and full moon days (toggleable).
- Tapping a day opens a day sheet with recorded entries, predictions labelled "Estimated", and edit actions.
- On desktop, a two-pane layout: the month on the left, the selected day's detail on the right.

## 10. Tracking screens

- **Period:** a today toggle, a flow scale (light, medium, heavy) as large chips, and quick back-dating ("It started 2 days ago").
- **Symptoms:** searchable chips grouped by body area, with favourites first. Severity is optional (a tap cycles mild → moderate → strong).
- **Mood:** a small set of words, never emoji faces, plus the optional atmosphere.
- **Notes / Journal:** a day note, plus phase-aware prompts (opt-in).
- **Temperature (BBT):** number entry with the unit setting; a chart with the cover line; ovulation "confirmed" only by the 3-over-6 rule, labelled clearly.
- **Ovulation tests:** negative or positive (existing).

## 11. Lunar screens

- **Moon tab:**
  - tonight's moon, large;
  - the next new and full moon dates (`Astro.nextPhaseInstant`);
  - a moon calendar month view with phase glyphs;
  - the last six period starts plotted on the lunar month, labelled "for reflection, not prediction".
- **Astrology:** the Moon's sign today and the Sun's sign. Optional, off by default.

## 12. Desktop (Windows) layout

- **Navigation:** a navigation rail on the left (Today, Calendar, Moon, Journal, Insights, Settings).
- **Today:** the willow on the left (about 45% wide); the cycle panel, quick log and cards on the right.
- **Calendar:** month plus day detail side by side; keyboard navigation with the arrow keys; `Ctrl+L` logs today.
- **Window:** resizable with a minimum of 900×600; adapts at the 600 px, 900 px and 1200 px breakpoints; the same components with denser spacing.

## 13. Navigation model

| Mobile (bottom nav) | Desktop (rail) |
|---|---|
| Today · Calendar · Moon · Journal · Insights | Same, plus Settings at the bottom of the rail |

- Settings and profile: the top-right icon on mobile.
- **Sync status:** a small chip in Settings and in the profile header ("Synced 2 min ago", "Offline, changes saved", "Sync paused").
- **Onboarding:**
  - welcome (with the willow) and disclaimers;
  - goal;
  - last period;
  - optional content preferences (astrology on or off);
  - an app-lock offer;
  - an optional "Sync across devices" step, which can be skipped and set up later.

## 14. States inventory

Every screen defines these states:

| State | Treatment |
|---|---|
| **Empty** | One falling willow leaf, a single sentence, a primary action (for example "Log your first period"). |
| **Loading** | Subtle shimmer on cards. The willow appears immediately because it is local. |
| **Error** | Plain-English cause plus action ("Couldn't save. Try again"). Never a raw exception. |
| **Success** | A leaf drop plus a short snackbar ("Period logged"). |
| **Permission** | A pre-prompt card explaining why (notifications, biometrics), then the OS prompt; a denied state links to settings. |

## 15. Approval checklist for the owner

- [ ] Overall direction (botanical editorial, willow hero)
- [ ] Palette, including terracotta for periods instead of red
- [ ] Fonts: Fraunces + Inter
- [ ] Home hierarchy and the five-tab navigation
- [ ] Willow: code-drawn approach and look (any changes: denser canopy, different trunk, more or less stylised?)
- [ ] Astrology and spiritual content off by default, with the disclaimers as written
- [ ] Desktop two-pane approach
