# Flo walkthrough checklist (for the owner)

Goal: give Claude an accurate picture of every screen and behaviour in Flo. You do the tapping;
Claude does the documenting. Do sections **A–C first** — they matter most. Each section takes 5–15 minutes.

## Before you start
1. Create the folder `documentation/recon/private/` (it's git-ignored — never committed).
2. Inside it, one folder per section: `A-onboarding`, `B-home`, … `M-misc`.
3. Note Flo's **version** (Flo → Settings/Profile → About, or the store page) and whether you have
   **Premium**. Write it in `private/00-versions.txt`.
4. Screenshots: name them `<section>-<nn>-<short-name>.png`, e.g. `C-03-log-flow-intensity.png`.
5. Notes: one text file per section (`A-notes.md`). Short bullet points are fine. For each screen note:
   what's on it, what each button does, and anything surprising.

**Privacy:** your screenshots show your real health data. They stay on your PC. When you share them with
Claude, it happens in a session on your PC (local files), not uploaded elsewhere. If you'd rather not share a
particular screen, describe it in words instead.

**Don't:** buy anything, start a trial you don't want, or change settings you rely on without noting the
original value so you can put it back.

---

## A. Onboarding (optional but valuable)
Only if you're happy to make a **second, throwaway account** (or use a spare phone / Android emulator on the PC).
- [ ] Every onboarding screen in order (screenshot each). Note which questions are skippable.
- [ ] What goals are offered? What changes if you pick each?
- [ ] Account options (email/Google/Apple/skip). Is Anonymous Mode offered here?
- [ ] Which permission prompts appear and when (notifications, health data)?
- [ ] Where does the paywall appear? (screenshot only, don't subscribe)

## B. Home / Today screen
- [ ] Screenshot the home screen at the top and scrolled down.
- [ ] What does the central element show (cycle day, countdown, phase)? Tap it — where does it go?
- [ ] What cards/sections appear below? Which are locked (Premium)?
- [ ] Bottom navigation: list every tab and its icon label.
- [ ] Is there a week strip? What do the markings mean?

## C. Logging a day (most important)
- [ ] Open today's log. Screenshot every category, scrolled fully.
- [ ] List **every** category and **every option** within each (symptoms, mood, discharge, sex, sleep, etc.).
      A typed list is more useful than screenshots here.
- [ ] Can you add custom symptoms/tags? Search?
- [ ] Log a period start: exact steps. How is flow intensity chosen?
- [ ] Edit a past day. Delete a period. What confirmation appears?
- [ ] Log notes, weight, water, temperature, tests — where are they?

## D. Calendar
- [ ] Screenshot the month view. What colours/markers mean what (actual, predicted, fertile, ovulation)?
- [ ] How do you edit period days from the calendar?
- [ ] Tap a past day, today, and a future day — what opens?
- [ ] Is there a year view?

## E. Predictions
- [ ] What does Flo say about next period, ovulation, fertile window? Wording of any disclaimers?
- [ ] Is a "chance of getting pregnant" shown? How is it phrased?
- [ ] What happens when your period is late (if you can recall or see it)?

## F. Insights / Analysis / Reports
- [ ] Find every insights/graphs/trends screen. Screenshot each chart.
- [ ] Cycle history: what's shown per cycle?
- [ ] Is there a "report for doctor"? Generate one if free; note its contents (don't share the file).

## G. Content
- [ ] Article library: list top-level categories. How many are Premium-locked?
- [ ] Courses, videos, quizzes, stories — what formats exist?
- [ ] Community / chats feature: does it exist in your version?
      (We will **not** copy any article text — only note topics and structure.)

## H. Pregnancy / trying to conceive modes
- [ ] Settings → change goal: what options exist? (Look, but don't switch if it would disrupt your data — describe instead.)

## I. Reminders & notifications
- [ ] List every reminder type and its options (time, text, repeat).
- [ ] Can notification text be made discreet?

## J. Settings
- [ ] Screenshot every settings screen and sub-screen.
- [ ] App lock / PIN / biometrics?
- [ ] Units, language, week start, cycle length overrides.
- [ ] Partner sharing?

## K. Privacy & data
- [ ] Anonymous Mode: where is it, what does it explain?
- [ ] **Request your data export** (Settings → privacy / "download my data"). When it arrives, save it to
      `private/K-export/` — Claude will analyse the *format* so we can build a Flo import feature.
- [ ] Account deletion path (look only — do not delete).

## L. Integrations & extras
- [ ] Apple Health / Health Connect settings: what's read and written?
- [ ] Home-screen widgets: add each and screenshot.
- [ ] Watch app (if you have one).

## M. Anything else
- [ ] Any screen not covered above. Anything you love or dislike about Flo — this feeds our design.

---

## Hand-back
When a section is done, tell Claude (in a session on your PC): "Section C done — notes in `private/C-notes.md`".
Claude will turn it into SCREEN_MAP / USER_JOURNEYS entries and update the inventory to `OBS`.
