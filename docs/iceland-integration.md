# Iceland forecasts

The Icelandic Meteorological Office (Veðurstofa Íslands, IMO) publishes the five regional forecasts at [vedur.is/snjoflod](https://www.vedur.is/snjoflod/en/). Skredvarsel reads the website's public JSON directly; no backend, account, MapTiler key or third-party dependency is required. These website endpoints have no verified external compatibility contract, so schema changes must fail a refresh rather than create plausible but incorrect forecasts.

## API and mapping

`IcelandApiClient` requests `https://www.vedur.is/snjoflod/api/avalanche/forecast/details/{code}/?lang=en` (or `is`) with an identifying User-Agent and JSON Accept header. The five detail requests also supply the region catalog: the separate overview endpoint lacks publication timestamps. An empty object is the website's no-bulletin state; transport failures, malformed data, mismatched region IDs and unknown danger values are errors. A successful empty response clears old current forecasts through the existing shared-cache policy.

IMO moved the site from `www.gottvedur.is` to `www.vedur.is` in December 2026. The old host redirects, and `iceland-regions.source.json` keeps the original addresses as provenance.

Regions fail independently in the catalog. A failed region uses its saved days that have not expired, or stays listed without a danger level, while the other regions update. The catalog is then not marked fresh, so the next activation retries. If all five fail, the whole saved Iceland catalog is used as for other countries.

| Persistent app ID | IMO code | Region |
| --- | --- | --- |
| 200001 | VN | Vestfirðir, norðanverðir |
| 200002 | TN | Tröllaskagi, utanverður |
| 200003 | AF | Austfirðir |
| 200004 | SV | Suðvesturhornið |
| 200005 | EY | Eyjafjörður, innanverður |

These app IDs are permanent identifiers for favorites, widgets and Shortcuts. Existing Norwegian and Swedish IDs are unchanged.

`Stable`, `StableToModerate`, `ModerateToPoor`, `Poor` and `Unstable` map to EAWS danger levels 1–5, as in IMO's website. `NoForecast` creates no bulletin. The mapper preserves problem type, inclusive clockwise aspect ranges, elevation in meters or all elevations, likelihood, size and description. The extended assessment includes snowpack, recent avalanches and weather outlook. English is used unless the app/request language is Icelandic; Norway and Sweden use their English forecasts for Icelandic users. Forecast text carries its actual language for accessibility and translation.

## Dates and history

Iceland uses `Atlantic/Reykjavik` (UTC throughout the year). Offset-free provider timestamps are parsed as UTC, including fractional publication seconds. Each danger entry becomes a day-specific forecast with an exclusive expiry at the following midnight. IMO's `validTo` is an included forecast day: the website's range and danger icons include that date. A missing day is never filled or inferred.

Only the latest bulletin text/problems are available at the verified endpoint. Older danger entries are therefore excluded before both the bulletin's valid-from day and its publication day. This also avoids attaching revised text to an earlier day. Requests for unavailable historical details return no forecast, including in Shortcuts. Complete historical bulletin archives are not implemented.

No next-publication timestamp is supplied. `NextWarningTime` uses a past sentinel so daily expiry cannot trigger overdue-publication retries. The existing four-hour revalidation bound and daily expiry transitions apply. Network failure can reuse the saved snapshot with its original download time; expired data is not displayed as a current widget forecast. Details show publication and actual download times and link to IMO's original regional bulletin.

## Geometry and attribution

The five exact polygons were downloaded on **2026-11-20**, from the GeoJSON source of the official map's `Avalanche areas` layer. The website joins them to forecasts through `region_id`. See [source metadata](iceland-regions.source.json) for the build, style and dataset identifiers; it contains no client access key.

The bundled `iVarsom/Resources/regions.geojson` retains the coordinates unchanged, with properties normalized to the app's `id`, `name` and `country` schema. All five bounding boxes match the website's region metadata exactly. There are 6,434 coordinate pairs, five closed exterior rings and no holes. The geometry decodes in MapKit, and bundled-geometry tests check identifiers, ring closure and location lookup. Forecasts and maps credit IMO; [IMO's reuse conditions](https://en.vedur.is/about-imo/the-web/conditions) apply to the source data, independently of this repository's code license.

## Country preferences

Settings → Countries filters region lists, maps and widget/Shortcuts suggestions and searches. All three countries are initially enabled, and at least one must remain selected. The app and its widget extensions read the same app-group preferences on that device. Watch has the same settings screen with its own local preference; country preferences are not synchronized between devices.

Hiding a country does not delete favorites or invalidate saved widget/Shortcut region IDs. Explicit links and saved configurations still resolve all supported regions. Current Location intentionally searches all supported polygons, even when a country is hidden, so it never chooses a distant country merely because the actual nearest region was filtered out.

Map camera state follows country preferences even while a forecast detail replaces the map. Returning to the map or changing window layout preserves panning unless the selected countries changed. Automatic location centering on both phone and Watch keeps the selected-country bounds when the local country is hidden; explicitly choosing Show My Location remains unrestricted.

Icelandic UI resources are included in the app, watch app and both widget extensions. App language follows the system/per-app language preference. Automated checks cover key and placeholder parity across all eight languages; native-speaker proofreading remains useful before release.

## Verification

Verified on 2026-11-22 with Xcode 27.2 (27B52): all 198 tests passed on iPhone 18 Pro Simulator (iOS 27.2) and Mac Catalyst. The iOS test build also compiled the watchOS app and widget targets; signing was disabled. Regression coverage includes multi-day refresh scheduling, daily expiry, cache round-tripping, country changes while the map is absent, preserved panning, automatic location centering and single rendering of problem descriptions on Watch. The live iOS simulator check on 2026-11-20 downloaded all five regions with Icelandic bulletin text and correct dates/danger levels. All 147 UI localization keys match across eight languages, including interpolation placeholders; the 11 Icelandic Shortcut phrases and five InfoPlist entries match their English keys.

Native simulator UI control was unavailable in the session. Interactive checks of the settings sheet, widget editor and VoiceOver remain manual release checks; country filtering, persistence, saved-ID resolution and current-location behavior are covered by deterministic tests. Distribution signing and a hosted Xcode Cloud run were not exercised.
