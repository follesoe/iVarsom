# v6.1 store package

The copy was prepared on 30 November 2026 from `codex/iceland-support` (application code at
`2befd7d`), and merged to `main` on 29 December 2026. It covers Iceland's five forecast
regions, Icelandic interface support, country preferences and unavailable-forecast widget
messages. The pictures and movies are from 30 and 31 December 2026 and show the new look.

## Copy and locales

Both `fastlane/metadata_ios` and `fastlane/metadata_osx` contain updated descriptions,
subtitles, keywords, promotional text, release notes and reviewer notes in English
(`en-US`), Norwegian (`no`) and Swedish (`sv`). Existing app names and URLs are retained.

Icelandic is an app language, but is not an available App Store metadata locale.
Icelandic interface examples are kept in `fastlane/review_assets/is`, outside upload
folders. Do not add an `is` folder to the store metadata or screenshots paths.

## Screenshots

The whole set was retaken on 30 December 2026 with the new look, following the
[screenshot plan](screenshot-plan.md). The 45 pictures that show a forecast page were retaken
on 31 December, after the summary got a heading and the avalanche problems moved up.

Norway and Sweden show the real forecasts for 19 March 2026, and Iceland the ones from
29 December 2026. The Lock Screen pictures show the forecasts of the day they were taken. No
forecast was invented, re-dated or rewritten.

| Store locale | iPhone 6.7-inch | iPad 13-inch | iPhone Duo | Mac |
| --- | ---: | ---: | ---: | ---: |
| en-US | 10 | 7 | 7 | 6 |
| no | 10 | 7 | 7 | 6 |
| sv | 10 | 7 | 7 | 6 |

Sizes are 1320×2868 for iPhone, 2752×2064 for iPad, 2853×2007, 2007×2853 and 1398×2034 for
iPhone Duo, and 2560×1600 for the Mac. Images are RGB PNGs without alpha. The earlier set
of 103 pictures is in Git.

## Commands

Compose the simulator screen in the correct language, then capture it:

```sh
fastlane ios capture_simulator locale:en-US device:<UDID> name:01_iphone_iceland_regions
scripts/screenshots_mac.sh --locale en-US -- iceland_map
```

The capture locale selects the output folder; it does not change the app language.
Fastlane's interpretation of `locale:no` as a Boolean is handled by the capture lanes.
Use launch arguments such as `-AppleLanguages '(nb)' -AppleLocale nb_NO` for Norwegian.

Validate locally, then create or update editable release drafts:

```sh
fastlane ios validate_release
scripts/prepare_release.sh 6.1
```

Validation checks metadata length limits, matching locales, recognized screenshot
dimensions, RGB PNG format and the ten-image limit for each display class.
The preparation lane replaces the draft screenshot sets with this curated package,
uploads metadata, and leaves submission and automatic release disabled. It does
not upload a binary. Re-running it is intended to synchronize the draft assets.

## App previews

One movie for iPhone and one for iPad per store locale, in `fastlane/app_previews_ios/<locale>`.
They have their own command, since Apple has to process every movie before it is done:

```sh
scripts/previews_upload.sh 6.1
```

It replaces the app previews in the open iOS draft, and changes nothing else. It stops if there
is no open draft for that version, does nothing if the draft already has the same movies, and
compares the draft with the local files afterwards.

Then it waits for up to 30 minutes until Apple has processed every movie, and stops if Apple
rejects one. If the time runs out, run it again later: it won't upload the same movies twice.

`fastlane ios validate_release` checks the movies too: device type in the file name, size,
15 to 30 seconds, at most 30 frames per second, H.264 or ProRes, stereo sound (it can be silent)
and at most three per device and locale. It needs `ffprobe` (`brew install ffmpeg`).

The upload does not use fastlane's `deliver`. Version 2.241.1 sets the poster before Apple has
processed the movie, which always fails with "Asset Not in Complete state". Apple's default
poster is the picture at 5 seconds, so there is nothing to set. There is no size for iPhone Duo
movies in this version, and the command leaves the Mac draft alone.

## Remaining release work

- Produce distribution builds through Xcode Cloud. The app, Watch app and both
  widget extensions have marketing version 6.1; Xcode Cloud assigns build numbers. Build 40
  (`b2851a3`) lacks the smoother map, the summary's heading and the new order of the cards, so
  6.1 needs a newer build.
- Verify the distribution builds on TestFlight, including Iceland regions,
  language selection, country settings, widgets and Apple Watch.
- Attach that build to the iOS and Mac drafts in place of build 40, and submit for review.

The release scripts do not commit changes or submit the app.

## Upload verification

On 31 December 2026 the texts and pictures in both drafts were replaced with
`scripts/prepare_release.sh 6.1`, and the app previews in the iOS draft with
`scripts/previews_upload.sh 6.1`. A read-only check afterwards compared the drafts with the
files in `fastlane/`:

- Both drafts are version 6.1 and `PREPARE_FOR_SUBMISSION`, with manual release and build 40.
- All 90 pictures are `COMPLETE`, with the same MD5 checksums, order and counts per device.
- Apple has processed all six app previews. They have the same MD5 checksums, with the poster
  at 5 seconds.
- Descriptions, release notes, keywords and promotional text match in every language.
