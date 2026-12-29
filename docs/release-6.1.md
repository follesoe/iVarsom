# v6.1 store package

Prepared on 30 November 2026 from `codex/iceland-support` (application code at
`2befd7d`). The release copy covers Iceland's five forecast regions, Icelandic
interface support, country preferences and unavailable-forecast widget messages.
The Iceland work and this package were merged to `main` on 29 December 2026.

## Copy and locales

Both `fastlane/metadata_ios` and `fastlane/metadata_osx` contain updated descriptions,
subtitles, keywords, promotional text, release notes and reviewer notes in English
(`en-US`), Norwegian (`no`) and Swedish (`sv`). Existing app names and URLs are retained.

Icelandic is an app language, but is not an available App Store metadata locale.
Icelandic interface examples are kept in `fastlane/review_assets/is`, outside upload
folders. Do not add an `is` folder to the store metadata or screenshots paths.

## Screenshots

New images show real data retrieved from Veðurstofa Íslands on 30 November 2026:
the five Iceland regions and the northern Westfjords forecast, including its
avalanche problem. Forecast text is English in the three store locales; the
separate Icelandic samples use the provider's Icelandic text. No forecast data
was fabricated or rewritten for the captures.

For each store locale, the package adds three iPhone screens (regions, forecast,
country settings), two iPad screens (map, forecast) and two Mac screens (map,
forecast). The first two images in each set introduce Iceland. Existing Norway,
Sweden, widget, dark-mode and Duo examples are retained where space permits.

| Store locale | iPhone 6.7-inch | iPad 13-inch | iPhone Duo | Mac |
| --- | ---: | ---: | ---: | ---: |
| en-US | 10 | 10 | 6 | 10 |
| no | 10 | 10 | 6 | 8 |
| sv | 10 | 10 | 5 | 8 |

Native captures used iPhone 18 Pro Max (1320×2868), iPad Pro 13-inch M5
(2752×2064 landscape), and Mac Catalyst (2560×1600). The Mac script removes only
the system title bar; application content and map attribution are retained.
Images are RGB PNGs without alpha. Older screenshots were normalized to RGB,
flattening transparent window corners against white without scaling. Redundant
iPhone dark screens and one English Mac forecast were replaced to stay within
ten images per device and locale. Previous assets remain recoverable from Git.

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

## Remaining release work

- Retake the screenshots after the planned UX round, following the
  [screenshot plan](screenshot-plan.md).
- Produce distribution builds through Xcode Cloud. The app, Watch app and both
  widget extensions now have marketing version 6.1; Xcode Cloud assigns build numbers.
- Verify the distribution builds on TestFlight, including Iceland regions,
  language selection, country settings, widgets and Apple Watch.
- Attach the approved 6.1 builds to the iOS and Mac drafts and submit for review.

The release scripts do not commit changes or submit the app.

## Upload verification

`scripts/prepare_release.sh 6.1` completed successfully for both platforms on
30 November 2026, including fastlane precheck. A read-only Spaceship check then
confirmed that both versions are `PREPARE_FOR_SUBMISSION`, with no build attached.
Descriptions, release notes, keywords, promotional text and subtitles match the
local files. All 103 uploaded screenshots are `COMPLETE`; their display classes,
locale counts, order and MD5 checksums match this package.

Local Ruby and shell syntax checks, `fastlane ios validate_release` and
`git diff --check` passed. The new screenshots were visually reviewed. No application logic was changed as part of preparing these assets; the follow-up
version bump changes only marketing version settings.
