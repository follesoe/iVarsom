# Screenshot plan

A reusable way to retake every store screenshot with one consistent, interesting
forecast day. Written 29 December 2026 for [#19](https://github.com/follesoe/iVarsom/issues/19).

**Status:** the scene date is chosen and tried in the app. The tooling under
[What to build](#what-to-build) does not exist yet. Take the store set after the UX
round planned before 6.1.

## The rule

Move the clock, never the forecast. Every image shows a real bulletin with its real
date, danger level and text. Do not re-date, edit or invent bulletins.

## Scene date

Use **19 March 2026, 16:00 UTC** (17:00 in Norway and Sweden) for Norway and Sweden:

```
SKREDVARSEL_PREVIEW_DATE=2026-03-19T16:00:00Z
```

- Norway has four danger levels that day: level 1 in 4 regions, level 2 in 9, level 3
  in 8 and level 4 in 3 (Ofoten, Salten and Svartisen). On 21 February 2026, the date
  used for the Duo set, there were only levels 2 and 3.
- Sweden has levels 2, 3 and 4. Södra Jämtlandsfjällen was split into two sub-areas that
  day (levels 2 and 1), and the app shows both. Skäcker- och Offerdalsfjällen has no
  bulletin that far back.
- The hour suits both countries. The checked Norwegian bulletins for 20 March were
  published at 15:36 on the 19th, so "tomorrow" is filled in. The Swedish bulletins for
  the 19th are valid until 18:00 local time (17:00 UTC).

| Use | Region | Why |
| --- | --- | --- |
| Main forecast, en-US and no | Svartisen (3017) | Level 4, emergency banner, two problems, levels 3 3 3 3 4 4 3 for 14–20 March |
| Main forecast, sv | Kebnekaisefjällen (100008) | Level 4 with native Swedish text, two problems |
| Widgets, en-US and no | Tromsø (3011) | A familiar name; level rises from 2 to 3 during the week |
| Widgets, sv | Abisko/Riksgränsfjällen (100002) | Level 3, well-known touring area |

Other Norwegian days with four levels: 3, 4, 8 and 20 March 2026. Check Sweden before
using them.

### Iceland has its own date

Veðurstofa Íslands only publishes current bulletins, so Iceland cannot be shown on
19 March. Record Iceland when conditions are interesting, and show Iceland scenes with
only Iceland selected in Settings, using the recorded date.

If one day this winter looks good in all three countries, record all three and use that
day for the whole set. That is the only way to get one shared date everywhere.

## Known traps

1. **The Swedish list and map ignore the preview date.** The provider's overview has no
   date parameter, and the app labels today's levels with the preview date. On 29 December
   the list showed Kebnekaisefjällen on 19 March as not assessed, while the real level was
   4. In season this looks believable, so it is easy to miss. Do not publish a Swedish
   list or map until recordings are in place. Forecast pages use dated bulletins and are
   not affected.
2. **Iceland is empty at a past date.** Hide it in Settings for Norway and Sweden scenes.
3. **Links can prompt.** The first `simctl openurl` on a simulator shows "Open in…?".
4. **Cold starts are slow.** The lists were still empty 11 seconds after launch. Wait for
   the data, not for a fixed time.
5. **The Siri tip** can take space on the forecast page.
6. **Widgets need the clock in shared preferences**, and an ad hoc signed build. See
   [Widget capture setup](iphone-duo.md#widget-capture-setup).
7. **The status bar date is separate, and the order matters.** Set the icons first and the
   time last, in two commands. Together, or in the other order, the iPad showed "Sun 19 Mar"
   for a Thursday. The time needs a full timestamp with milliseconds:

   ```sh
   xcrun simctl status_bar <device> override --wifiBars 3 --batteryState charged --batteryLevel 100
   xcrun simctl status_bar <device> override --time 2026-03-19T09:41:00.000+01:00
   ```

   The Lock Screen clock is not tested with this override.

## Scenes

At most ten images per device class and locale. Widgets lead, as #19 asks.

| # | Scene | iPhone | iPad | Duo | Mac |
| --- | --- | :-: | :-: | :-: | :-: |
| 1 | Home Screen or desktop widgets | ✓ | ✓ | ✓ | ✓ |
| 2 | Map of Norway and Sweden | ✓ | ✓ | ✓ | ✓ |
| 3 | Main forecast with avalanche problems | ✓ | ✓ | ✓ | ✓ |
| 4 | Region list with favorites | ✓ | | | |
| 5 | Lock Screen widgets | ✓ | ✓ | | |
| 6 | Iceland map | ✓ | ✓ | | ✓ |
| 7 | Iceland forecast | ✓ | ✓ | | ✓ |
| 8 | Main forecast, dark | ✓ | ✓ | ✓ | ✓ |
| 9 | Country settings | ✓ | | | |
| 10 | Forecast on the outer display | | | ✓ | |

Locales are `en-US`, `no` and `sv`. Use Swedish forecasts in the Swedish set, so no
Norwegian text appears there. Revisit the list after the UX round.

## What to build

1. **Recordings.** A script saves the providers' responses for a chosen date to a folder.
   For Sweden it fills the overview with the levels from that day's bulletins, which fixes
   trap 1. A Debug-only branch in `URLSessionTransport` answers from the folder, so the
   app, widgets and Siri share it without other changes. The script copies the folder to
   the app-group container. This also makes captures fast and repeatable.
2. **Scenes.** A Debug-only `SKREDVARSEL_SCENE` launch value opens the map, a region, the
   list or Settings directly. It also hides the Siri tip and the review and location
   prompts, and reports when the data is loaded.
3. **One command.** `scripts/screenshots.sh` reads a scene list and, for each locale and
   device, sets the language, status bar and scene, waits, and calls the existing
   `screenshots_simulator.sh`, `screenshots_duo.sh` and `screenshots_mac.sh`. New images go
   to `build/screenshots` with a contact sheet. They move to `fastlane/` only after review.

These steps stay manual:

- Placing widgets on the Home and Lock Screen. Do it once in a simulator kept for
  screenshots, then reuse it.
- Folding and rotating iPhone Duo, and rotating iPad. The script can check the image size
  and stop if it is wrong.

## Every time

1. Build Debug from the version being released.
2. Choose the date: keep 19 March 2026, or pick a new day with at least three danger
   levels in Norway, two in Sweden and a next-day forecast.
3. Run the command and review the contact sheet: language, date, levels, map tiles,
   cropped text, prompts.
4. Compare the danger levels in the images with varsom.no, lavinprognoser.se and vedur.is.
5. Move the approved images to `fastlane/`, then run `fastlane ios validate_release`.
6. Clear the status bar, preview date and scene values on the simulators.
7. Upload with `scripts/prepare_release.sh`. It replaces all screenshots in both drafts.

## Saved so far

`build/forecast-recordings/2026-12-29` (ignored by Git) holds the five Icelandic
bulletins in English and Icelandic, and the Swedish overview in both languages. Neither
can be downloaded later. Norwegian forecasts and Swedish bulletins remain available by date.
