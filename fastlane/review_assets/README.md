# Icelandic interface samples

`is/` contains real iPhone simulator captures of the Icelandic interface and the
Icelandic Meteorological Office's Icelandic forecast text, taken on 30 November
2026. These are review assets, outside the folders uploaded by fastlane.

App Store Connect does not currently offer Icelandic as a store metadata locale.
The v6.1 store package therefore uses the existing English (`en-US`), Norwegian
(`no`) and Swedish (`sv`) localizations. Icelandic remains a supported app language.

Source: [Apple's App Store localization reference](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations/).

To capture another Icelandic sample after composing the screen:

```sh
scripts/screenshots_simulator.sh --locale is --device <UDID> \
  --name 03_iphone_example --output-dir fastlane/review_assets
```
