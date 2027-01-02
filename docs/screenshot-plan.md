# Screenshot plan

A reusable way to retake every store screenshot with one consistent, interesting
forecast day. Written 29 December 2026 for [#19](https://github.com/follesoe/iVarsom/issues/19).

[One command](#one-command) takes the app's own screens on iPhone and iPad. Widgets, the page with
both avalanche problems, iPhone Duo, Apple Watch, the Mac and the app preview are done by hand; see
[By hand](#by-hand).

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
   date parameter, and the app labels today's levels with the preview date. A forecast page
   uses dated bulletins, so the two can disagree: on 30 December the map had Södra
   Lapplandsfjällen on 1 while its forecast for 19 March said 3. In season this looks
   believable, so it is easy to miss. `scripts/record_forecasts.py` prepares the overview for
   the chosen day, and `scripts/screenshots.sh` uses it. Without a recording, never publish a
   Swedish list or map.
2. **Iceland is empty at a past date.** Hide it in Settings for Norway and Sweden scenes.
3. **Links can prompt.** The first `simctl openurl` on a simulator shows "Open in…?".
4. **Saved forecasts come first.** A repeat launch shows the previous list with a clock and
   a time in the section headers, also after a change of preview date. Wait until the clocks
   are gone. A first launch on a new simulator can take several seconds.
5. **Widgets need the clock in shared preferences**, and an ad hoc signed build. See
   [Widget capture setup](iphone-duo.md#widget-capture-setup).
6. **The status bar date is separate, and the order matters.** Set the icons first and the
   time last, in two commands. Together, or in the other order, the iPad showed "Sun 19 Mar"
   for a Thursday. The time needs a full timestamp with milliseconds:

   ```sh
   xcrun simctl status_bar <device> override --wifiBars 3 --batteryState charged --batteryLevel 100
   xcrun simctl status_bar <device> override --time 2026-03-19T09:41:00.000+01:00
   ```

   The Lock Screen clock is not tested with this override. The iPad writes this date in
   English in every language, and changing the simulator's language does not help.
7. **English forecasts can contain other languages.** The assessment and snowpack notes from
   Norway are in Norwegian. On 19 March, the English forecast for Kebnekaisefjällen has a
   Swedish sentence, and the one for Abisko/Riksgränsfjällen starts with a standard text that says
   nothing about the day. English therefore uses Svartisen where the assessment is out of view, and
   the Icelandic forecast on iPad. Never show a translated text: the system's translation confuses
   avalanche terms.
8. **An iPad starts in portrait**, and `simctl` can't turn it. The first turn right after a
   start is ignored. Choose Full Screen Apps in Settings › Multitasking & Gestures, or the
   status bar has the app's name in the simulator's language.

## Scenes

At most ten images per device class and locale. Widgets lead, as #19 asks.

| # | Scene | iPhone | iPad | Duo | Mac |
| --- | --- | :-: | :-: | :-: | :-: |
| 1 | Home Screen or desktop widgets | ✓ | ✓ | ✓ | |
| 2 | Map with a region chosen, showing its card (iPhone, Mac) or forecast (iPad, Duo) | ✓ | ✓ | ✓ | ✓ |
| 3 | Main forecast with avalanche problems | ✓ | ✓ | ✓ | ✓ |
| 4 | Both avalanche problems | ✓ | | | |
| 5 | Region list with the local tile and two favorites, next to the forecast on Duo | ✓ | | ✓ | |
| 6 | Lock Screen widgets | ✓ | | | |
| 7 | Iceland map | ✓ | ✓ | | ✓ |
| 8 | Iceland forecast | ✓ | ✓ | | ✓ |
| 9 | Main forecast, dark (the map on iPad in English) | ✓ | ✓ | ✓ | ✓ |
| 10 | Map, dark | | | | ✓ |
| 11 | Swedish region split in two, only in Swedish | | ✓ | | ✓ |
| 12 | Forecast and map on the outer display | | | ✓ | |
| 13 | One large widget | ✓ | | | |

Apple Watch has six: the forecast, a watch face, the region list, an avalanche problem, the map and
the days. Apple refuses the iOS version without Apple Watch pictures.

Locales are `en-US`, `no` and `sv`. Use Swedish forecasts in the Swedish set, so no
Norwegian text appears there. In English, the assessment and snowpack cards of Norwegian
forecasts are in Norwegian: keep them out of the picture. On the Mac they show with the Translate
button, which the simulators don't have.

## One command

Build Debug, install it on the simulator, and run:

```sh
scripts/screenshots.sh --device <simulator> --kind iphone
scripts/screenshots.sh --device <simulator> --kind ipad
scripts/screenshots.sh --device <simulator> --kind iphone --country iceland
```

It takes scenes 2, 3 and 9, the region list on iPhone and the split region on iPad. English on iPad
has no scene 3. The images go to a new folder in `build/screenshots` with a contact sheet. Use iPhone 18 Pro Max and iPad Pro
13-inch for the store's sizes. With `--country iceland` it takes scenes 7 and 8 from the
forecasts recorded on 29 December 2026. Nothing moves to `fastlane/` before review. The parts:

- **Recordings.** `scripts/record_forecasts.py <date>` writes the Swedish overview for that day
  to `build/forecast-recordings/<date>`. The screenshot command runs it when needed, and copies
  the folder to the app group. `ForecastRecording` in a Debug build answers from there and saves
  every other response the first time, so later runs are quick and give the same pictures.
- **Scenes.** `SKREDVARSEL_SCENE` opens a screen directly in a Debug build: `list`, `settings`,
  `map`, `map:3017`, `overview:3017` (every region, with one chosen) or `forecast:3017`.
- **Checks.** An image is taken again while the app has not drawn anything, or while the
  simulator draws the Dynamic Island. A map without its background is not detected: look for it.

The command sets the favorites, location, appearance and status bar. It puts the favorites and
appearance back afterwards, and leaves the simulated location and location access in place.

These steps stay manual:

- Placing widgets on the Home and Lock Screen. Do it once in a simulator kept for
  screenshots, then reuse it.
- Folding and rotating iPhone Duo, and rotating iPad. The script can check the image size
  and stop if it is wrong.

## By hand

- **Favorites.** A star tapped in the app stays in the simulator's iCloud store and overrides
  the favorites the script sets.
- **Home Screen widgets.** They follow the simulator's language and read the preview date from
  the app group. Set the status bar to 17:05, since they say "Downloaded 17:00". Remove the
  Calendar icon, which shows the real date.
- **Lock Screen widgets.** Clear the status bar time and the preview date, and use today's
  forecasts: the clock there can't be moved.
- **Both avalanche problems.** Open `forecast:3017` and drag until both cards are in view. End the drag
  slowly, or the page keeps moving.
- **Apple Watch.** Use an Ultra (422 × 514) and save without transparency. Put the recording, the
  favorites and the preview date in the app group of the Watch app. For the watch face, choose Modular
  Duo with two large forecasts and a round one: the date would show the real day. The face follows the
  simulator's language, which needs a restart.
- **iPhone Duo.** Answer the widget's location question first. Use Partially Open for the map
  with a forecast, and Open with the sidebar hidden for two columns. Restart the simulator before
  each language: once it has been turned, the home indicator is drawn over the forecast. The first
  turn after a start is ignored, so check the picture's size.
- **Mac.** Use a copy of the project with another bundle ID, so that the installed app, its
  widget and its favorites stay untouched. The window is 1280 × 826 points on a Retina screen;
  cut off the title bar (`2560x1600+0+52`) and convert to sRGB. Draw the window as active, set the
  position in the copy, and remove `UserAnnotation`: the map shows where the Mac really is. The
  desktop widgets were left out in 6.1, since they need the person's own desktop.
- **App preview.** 886 × 1920 for iPhone and 1600 × 1200 for iPad, 30 frames per second, 15 to 30
  seconds, H.264, with a silent stereo track. The picture at 5 seconds becomes the poster, so show
  the danger level there. Clips from `simctl` have uneven frame times: convert them to 30 frames per
  second before cutting. Captions need about 62 px to be readable in the store, and stay for the
  whole scene. Show only Norway when changing the map's day, since the Swedish overview has
  one day. Scroll the forecast once, slowly, and stop with both avalanche problems in view.
- **iPad preview.** Record in landscape. The first turn after the simulator starts is ignored, so
  turn it twice. Slow scrolls stutter in the recording: show the forecast page standing still. In
  Swedish, tap Kebnekaisefjällen and then Abisko on the map in place of changing the day.
- **Recording and cutting the previews.** Record a simulator with
  `xcrun simctl io <device> recordVideo --codec h264 --mask ignored <clip>.mp4`, and stop with
  Control-C. Each language has three clips for iPhone (`forecast`, `map`, `widgets`) and two for iPad
  (`map`, and `forecast`, which ends on the Home Screen), named like `iphone-en-US-forecast.mp4`.
  The scenes, their times and the captions are in `scripts/app_previews.json`: change the times to
  fit new clips. Then `scripts/app_previews.py build/app-previews/<version>` writes all six movies
  to `movies/` in that folder.

## Every time

1. Build Debug from the version being released.
2. Choose the date: keep 19 March 2026, or pick a new day with at least three danger
   levels in Norway, two in Sweden and a next-day forecast.
3. Run the command and review the contact sheet: language, date, levels, map tiles,
   cropped text, prompts.
4. Compare the danger levels in the images with varsom.no, lavinprognoser.se and vedur.is.
5. After a change to one screen, look for it in every picture and movie. The forecast's summary
   also shows on the iPad map, and in a movie when the map opens a forecast.
6. Move the approved images and movies to `fastlane/`, then run `fastlane ios validate_release`.
   Movies go in `fastlane/app_previews_ios/<locale>/`, with Apple's device type in the name:
   `01_iphone_67_preview.mp4` and `01_ipad_pro_3gen_129_preview.mp4`.
7. Clear the status bar, preview date and scene values on the simulators.
8. Upload with `scripts/prepare_release.sh`. It replaces all screenshots in both drafts.
9. Upload the movies with `scripts/previews_upload.sh <version>`. It waits until Apple has
   processed them, and can be run again if that takes too long. The Mac draft gets no movies.

## Saved so far

`build/app-previews/6.1` (ignored by Git) holds the 15 clips of the 6.1 previews. They are only on
the Mac that recorded them, and with them a caption can change without a new recording.

`build/forecast-recordings/2026-12-29` (ignored by Git) holds the five Icelandic
bulletins in English and Icelandic, and the Swedish overview in both languages. Neither
can be downloaded later. Norwegian forecasts and Swedish bulletins remain available by date.
