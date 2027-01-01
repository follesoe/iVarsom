# Forecast integration on iOS 26 and watchOS 26

Built using Xcode 26.6, with iOS/iPadOS 26, watchOS 26 and Mac Catalyst 26 deployment targets unchanged. This work uses no iOS 27 APIs. Live Activities are intentionally excluded: a daily regional bulletin is better served by widgets and shortcuts.

## Forecast freshness and downloads

`ForecastRefreshPolicy` separates downloading a new bulletin from displaying already downloaded data. `ForecastTimeline` creates future entries for known validity changes, midnight changes to the “tomorrow” selection, and expiry. An expired bulletin never becomes the current warning just because it is the last response available. Historical warnings remain accessible in the app.

| Event | Behaviour |
| --- | --- |
| A provider advertises a future `NextWarningTime` | Request refresh one minute after the earliest outstanding publication deadline, bounded by expiry and the four-hour maximum cache age. |
| A deadline has passed and its next-day bulletin has not arrived | Retry in 15 minutes during the first hour after the deadline, then hourly, bounded by expiry; never schedule a time in the past. |
| A split Swedish region's bulletin has arrived, but a part of it has not | Retry in 15 minutes during the first hour after the bulletin takes effect or is published, whichever is later, then hourly. |
| A bulletin arrives before its advertised deadline | Treat that publication as received, avoiding an unnecessary 15-minute polling loop. |
| A known bulletin becomes valid | A prebuilt timeline entry selects it without needing another network response. |
| The displayed bulletin expires | A prebuilt entry displays an unavailable state if no replacement is known. |
| Network fails | Use the same region/language snapshot, retaining its original download time and showing “Saved forecast”; retry in 15 minutes. |
| The app activates | Resolve installed widget regions, reuse snapshots within their refresh deadline, download any due updates (at most three regions concurrently), then request widget reload. Watch also prepares its first five favourites for relevance suggestions. |
| The user pulls to refresh | Force widget-region downloads in a separate view-managed task after refreshing the app, so the spinner does not wait for widget downloads or their location lookup. Then request widget reload. |
| A detail screen successfully downloads warnings | Its repository writes the shared snapshot and requests a widget reload. |

The four-hour bound is a revalidation interval, not a claim that avalanche forecasts change every four hours. Passing a refresh deadline does not set the “Saved forecast” badge; that badge specifically indicates a failed download using a saved snapshot. Bulletin expiry independently produces the unavailable state. The API's advertised publication and validity times take precedence when earlier. WidgetKit controls execution and display timing; refresh dates and reload requests are not exact alarms. This is entirely client-side, with no server, push notifications or background polling service.

### Saved forecasts in the app

The app reads its own `CacheService` copy before the network, so a launch doesn't wait for a provider:

- `RegionBrowserModel.prepareForActivation()` runs when the first view appears. It shows the saved regions and reads the location permission without asking for it. Waiting for the scene to become active would leave a spinner on screen until the launch animation ends.
- `loadRegions()` then asks every country at the same time and shows each as it arrives. A country that is still loading keeps its saved regions, or a progress row if it has none.
- Expired days are removed from saved lists. A saved forecast page is used only if one of its bulletins is in effect now; otherwise the page waits for the download and falls back to the old bulletin only if that fails and the region list has no level for now. A failed download never replaces the list's level with an older one.
- Saved forecasts carry the widgets' clock symbol and their download time, in the section headers of the list and in the line under the day picker. For a partly downloaded Iceland list, the time is that of the oldest forecast in it.
- `WarningDetailModel.update(overview:)` gives an open page the level from a newer list, as long as the page has only the list's level or an older saved forecast with another level.
- `RegionLocationModel.update(regions:)` gives the local row newer forecasts without asking for a new position.

Norwegian publication deadlines must be examined across the response, including the preceding day's bulletin. A verified historical example for Trollheimen has the February 20, 2026 bulletin's `NextWarningTime` set to February 21 at 16:00, while the February 21 bulletin points to February 22 at 16:00. The API's offset-free times are parsed in `Europe/Oslo`, matching the official bulletin's displayed local publication time; summer/winter tests cover the UTC conversion. Existing local cache encoding retains its old UTC format, so cache metadata is not reinterpreted. Varsom’s inclusive 23:59:59 end is normalized to an exclusive midnight boundary for selection and timeline scheduling, avoiding a one-second unavailable entry. Sweden’s exclusive evening boundary is unchanged.

Swedish bulletins retain both their display day and their actual `validFrom`/`validTo` interval. Parsing uses `Europe/Stockholm`. The client fetches dated history and the active endpoint, which can contain tomorrow's bulletin after the evening changeover. Results stay within the requested history plus tomorrow, so a server-current bulletin cannot appear months away from a historical preview. Duplicate IDs are collapsed, preferring the latest revision.

Swedish regions are listed in `RegionOption.swedenRegions`, `Country.swedishAreaSlugs` and `iVarsom/Resources/regions.geojson`; a test keeps the three in step. The provider added Skäcker- och Offerdalsfjällen (area 24, app ID 100024) for winter 2026/27. The bundled Swedish shapes are the provider's `location` layer from 29 December 2026, which also extended Abisko/Riksgränsfjällen and Södra Jämtlandsfjällen. Some regions have no English page: when the English address returns 404, the client shows the Swedish bulletin and marks its text as Swedish. Requests use `www.lavinprognoser.se`, because the bare domain redirects there.

On days when conditions differ within a Swedish region, the provider splits it into parts, such as Södra Jämtlandsfjällen west and east. The region's page then has no bulletin (`forecast` is null and its risk is 0) and `subForecastPageLinks` lists a page for each part. A region can be split on one day and whole on the next. The app keeps one warning per region and day: `Parts` holds each part's own bulletin, `DangerLevel` is the highest of them, `MainText` starts with every part's level, and the ID comes from the day because the parts' IDs change with each revision. The forecast page, share image and Watch show `forecasts`, meaning every part in full; the list, small widget and Siri use the highest level with `partsText` ("West 2 · East 1"). A part that has not been published for a day is listed as not assessed, and a part that fails to load fails the refresh, so that a part is never left out silently.

The same provider layer has the border of each part, for two parts in every Swedish region, with the IDs used in the forecasts. `scripts/download_regions.py` writes them to `regions.geojson` with a `parent` property, and keeps the Icelandic shapes, which have a separate source. `RegionGeoData` loads them into `parts`, apart from `features`, so pickers and region lookups only see whole regions. On a split day both maps draw each part in its own level's colour (`mapAreas`), and tapping one opens the region with that part first. If any part lacks a border, the region is drawn whole with its highest level.

A `ForecastLocation` is a region and, when the position is inside exactly one part, that part. Current-position widgets, Siri answers and the app's local row then use the part's own forecast (`forecast(inPart:)`) and mark it among the parts' levels (the spoken favorites answer reads it first); the forecast page marks it and shows it first. A region chosen by name always uses the highest level. So does a position outside the parts, and a part without a published level. Positions outside the parts are real: Abisko/Riksgränsfjällen was extended in 2026, but its parts cover only about two thirds of it. The shared store keeps whole regions, so no position is saved.

Missing historical days are optional. A confirmed missing active bulletin (a null forecast or HTTP 404), or a valid response with no daily bulletin in the requested window, produces a successful empty result. This clears old forecasts and gives widgets a localized unavailable message with an hourly retry. Transport errors and malformed active responses still fail the refresh, preserving the saved current bulletin and its original download time even when dated requests return only expired forecasts after the evening changeover.

Forecast day labels, accessibility descriptions, exported filenames and provider links use the region's calendar, even when the reader's device is in a different time zone. Download timestamps still describe an instant in the reader's local time.

References: [NVE API](https://api.nve.no/doc/snoeskredvarsel/), [verified example bulletin](https://www.varsom.no/snoskred/varsling/varsel/Trollheimen/2026-02-22), [WidgetKit refresh guidance](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date).

## Shared storage

`SharedForecastStore` stores compact snapshots in the existing app group's `Library/Caches/Forecasts-v1` directory. Each key includes region and language. A snapshot records request start, download time and provider dates separately. The app and widget coordinate atomic file writes, rejecting results from older requests across instances/processes, even when their completed saves are queued out of order. Future-dated cache files are compared against the current clock inside the coordinated write so clock corrections can replace them. Corruption, clock reversal and absent files are cache misses; successful empty responses replace old data.

This cache is best-effort and can be evicted by the OS. It is not a user-managed offline download. App groups share data locally on each device; iPhone and Watch maintain independent caches. No coordinates or location history are saved. The app's existing detailed cache remains separate; only successful network responses are exported to the shared widget cache.

## Widgets, StandBy and Watch

The existing widget kind and region configuration remain stable. A new setting selects **Current forecast** or **Tomorrow**. “Current” means the currently valid provider interval; after Sweden's evening changeover its display day can be tomorrow. Every widget displays an explicit day/date and supports StandBy, CarPlay and the tinted and clear appearances without relying on colour alone. Larger widgets show the download timestamp; saved and unavailable states have accessible descriptions. Each entry trims shared history to its own regional day minus three through plus two, so a wider app download cannot overflow the widget. Shorter Watch snapshots remain usable without inventing missing days.

The Home Screen sizes follow the app's forecast page: the level's number, name and official symbol on the danger colour with the region's skyline, and from the large size a sheet with the forecast text, the next days' texts if they fit, and every day's level. The medium and larger sizes show the whole emergency message, before the forecast text, which is cut off instead. "Falling from 14:00" comes from the change times that snapshots keep. Lock Screen and Watch sizes always include the level's number.

The system flattens a widget to its opacity in the tinted and clear appearances, and removes only the container background. Before 6.1 the medium and larger widgets also drew the danger colour inside their content, which turned into a white block that hid the forecast. Their one background is now the container's, and shapes on it are translucent when colours are removed.

A new widget is configured with the first favorite in the chosen countries, else Trollheimen. The system stores that region with the widget, so later changes to the favorites don't affect it. A widget added before 6.1 may have no region stored. The system then passes the current default on every update, so `isAssumed` marks it and `SelectRegion.regionID` keeps showing Trollheimen, as before. Otherwise an update or a new favorite would move the widget to another region, and the round one doesn't name its region. The gallery shows the region's saved forecast, or an example that says it is one.

The combined widget VoiceOver label includes the provider's forecast guidance and any active emergency warning. Placeholder emergency values are omitted; saved status and the original download time remain available.

The timeline provider supplies RelevanceKit morning intervals for up to five favourite regions when an already-published bulletin covers the morning. Suggestions stop at 10:00 or forecast expiry, whichever is earlier. A four-hour download deadline does not remove tomorrow’s suggestion from an evening download; unpublished and expired bulletins never create suggestions. Watch decides whether to surface a suggestion. Existing watch-face complications remain available; there is no replacement widget migration.

On watchOS 26 the provider returns an empty `recommendations()` array so WidgetKit presents direct region/day configuration, as described in [Apple's watchOS 26 session](https://developer.apple.com/videos/play/wwdc2025/334/). This is independent of RelevanceKit suggestions; the widget kind and saved configurations stay unchanged.

## Forecast reading and accessibility

Share opens the system share sheet in one tap. `ForecastShareLink` shares the forecast as a picture, with a link to the provider's page for that day as its message, so Save to Files saves both. `ShareableWarningView` draws the picture in the look of the forecast page: region, day and level, the whole emergency message, the summary, each problem with its slopes and elevations, and the source with its publish time. It is always light, opaque and in the standard text size, and is drawn when an app asks for it.

The day picker comes before the text, whose length differs from day to day, so that the days stay in place. The line below it says when the forecast was published, or downloaded if it is a saved one.

Norwegian bulletins can say when the danger rises or falls during the day (`DangerIncreaseTime`, `DangerDecreaseTime`; 75 of 999 bulletins checked for January to April 2026). They don't say which levels it moves between, so `DangerChange` shows only the direction and the time, in the region's time zone. Travel advice (`AvalancheAdvices`) follows the summary on iPhone, iPad and Mac, and is in the details sheet on Apple Watch. Sweden and Iceland supply neither.

Heights in avalanche problems show their unit, with ranges from the lowest height ("700–1200 m"). A range can take two lines, but a number never breaks: on the smallest Apple Watch, "1000 m" split in two read as 100. The symbols beside it shrink instead.

The day picker names each day, retains its full spoken date, and scrolls toward the selected day without animation when Reduce Motion is enabled. Region rows label their danger badges with weekdays and stack below the region name at accessibility text sizes. The badge group itself switches to vertical day/level rows when its scaled content cannot fit horizontally, including narrow split-view sidebars at the largest text setting. At accessibility text sizes, source attribution scrolls with the list instead of reducing the reading area.

Watch summaries scroll, use semantic fonts and retain readable body contrast across danger levels. Add Region is a native button, and toolbar buttons use the system's glass treatment. No Live Activity or custom double-tap behaviour is introduced.

Opening the app, returning to it, browsing fixed regions and displaying the map only check existing location authorization. Permission prompts belong to explicit current-location actions, including map location, local-region navigation and current-position shortcuts. Already-authorized locations still refresh on activation.

The local-warnings section uses a full-row native button with its explanation in the section footer. Undecided permission offers **Use current location**; a saved denial offers **Open Settings**, because iOS does not repeat a denied permission prompt. Restricted access is explained without offering an ineffective request. A pending lookup shows progress, and an authorized lookup that produces no region retains the button so it can be retried. The same applies when the system doesn't report the authorization within 10 seconds, as on a Mac that has stored location access for a copy of the app with another signature. Authorization is checked again on activation after returning from Settings. This follows [Apple's location authorization behaviour](https://developer.apple.com/documentation/corelocation/cllocationmanager/requestwheninuseauthorization()) and uses the [supported app Settings URL](https://developer.apple.com/documentation/uikit/uiapplication/opensettingsurlstring).

## Controls and Shortcuts

A configurable **Open avalanche forecast** control opens a chosen region, or uses the current position if no region is selected. It is available through the supported iOS/watchOS control surfaces; Catalyst excludes the ControlWidget type. The same `OpenRegionIntent` powers the local-forecast App Shortcut. Foreground navigation queues an intent until an active scene can claim it, preventing multiple windows from handling the same request and retaining interrupted requests across activation changes. Fixed-region navigation can use bundled region metadata while the catalog loads or is offline, then resolves against the live catalog when it arrives. Current-position navigation consumes its own location result, independently of concurrent presentation refreshes, and ignores cancelled or superseded navigation.

Region queries support names, IDs, case/accent-insensitive matching and embedded word breaks. Restoring a current-position entity does not request GPS permission; execution checks permission.

**Get Avalanche Warning** accepts the current/tomorrow setting and returns a structured `AvalancheForecastEntity` as well as a spoken response and snippet. Shortcuts can use its region, forecast date, danger level, text, validity, download time and saved status. An unknown danger level is absent, not level zero. There is no generated interpretation of provider text.

## iOS 27 widget and Siri updates (October 2026)

Built with Xcode 27.1; deployment targets stay at iOS/watchOS 26, so each API below is availability-gated.

- **Tall extra-large widget** (`systemExtraLargePortrait`, iOS/Mac Catalyst 27): the large widget's layout in larger type, with room for the next two days' forecast text. Widget entries only carry summary bulletins, so it shows forecast text rather than avalanche problems. Its VoiceOver label also reads the coming days. The family is added conditionally in `iVarsomWidget.families`; the system decides where the size is offered.
- **Background execution**: `GetAvalancheWarningIntent` declares `supportedModes = .background` instead of the deprecated `openAppWhenRun`.
- **Answers in the request's language** (iOS 27 `IntentSystemContext.locale`): provider text can't be localized afterwards, so the intent requests the Norwegian/Swedish bulletin for Norwegian or Swedish requests and English otherwise, and words the answer with the matching app localization. The shared store keeps one snapshot per language, so this never replaces the widgets' forecast. Earlier systems use the app's language. Errors Siri reads, such as having no favorites, use the same language.
- **Voice-only answers** (iOS 27 `IntentSystemContext.isVoiceOnly`): without the snippet, the answer gives a spoken date, the danger level number with its name, and when a saved forecast was downloaded. Every answer now includes an active emergency warning before the forecast text.
- The Swedish client takes the bulletin language as a parameter, like the Norwegian client, instead of reading the device language, so a repository's injected language applies to both countries.
- Shortcuts shows the region parameter type as "Avalanche region" (localized) instead of "Region Config Option".

### Asking about favorites and other days

- **Get Favorite Avalanche Warnings** answers for every favorite region (current or tomorrow's forecast), naming regions with an active emergency warning first and reading at most four regions aloud. It returns one `AvalancheForecastEntity` per region. A current-position favorite is skipped if no location is available, rather than failing the answer. Regions answered from a saved forecast are named, and the snippet shows each one's download time; a voice-only answer says when the oldest was downloaded. Favorites that couldn't be loaded or have no bulletin for the day are named rather than left out, since a missing region could hide an emergency warning. When the regions' forecasts are for different days, as after Sweden's 18:00 changeover, the answer says each region's day; snippet rows always show it. If no favorite has a forecast, the answer is "No forecast available for this day" only when every region lacks a bulletin; otherwise the service is unavailable.
- **Get Avalanche Warning for Date** answers for any day: Shortcuts passes a date (`kind: .date`), and Siri phrases pass an "earlier day" (`PastForecastDay`: yesterday or last Monday to Sunday, meaning the most recent such day before today). With neither, it asks which day. Shortcuts dates keep their calendar day in the region's time zone, read in the Gregorian calendar whatever calendar the person uses.
- `ForecastLookup` routes both: today and the next two days use the current forecast with its offline fallback (the day after tomorrow is answered once Norway publishes it early), choosing the bulletin dated that day (after 18:00, Sweden's valid bulletin is already tomorrow's). If today's bulletin is missing or the current forecast fails, it is asked for by date, since Sweden loads it with a request of its own that can succeed or fail separately; earlier days come from the provider's archive through `WarningRepository.loadWarnings(on:regionID:)` (Norway by date range, Sweden by `forecast_date`) and are never stored, so they can't replace the app's or widgets' forecast. Later days are never published. A day without a bulletin answers "No forecast available for this day": Norway returns an empty list and Sweden returns `forecast: null`, which the client reports as not found. Out of season, both may instead publish a bulletin without a danger rating, which is answered as unrated. Connection failures, server errors and responses the app can't read report the service as unavailable. Current entities resolve from the shared store while their bulletin is valid. Entities for earlier days, and for an expired bulletin asked for by date (such as Sweden's today after 18:00), add the day to their ID, so the entity query fetches them from the archive again.
- New App Shortcut phrases (in all seven languages): tomorrow in a region, my favorites, yesterday in a region, an earlier day, and an earlier warning for a region. Six of the ten allowed App Shortcuts are used. The existing intent, its `region`/`day` parameters and all shipped phrases are unchanged.
- When Siri asks for a region, favorites are suggested first, and spoken names no longer contain the zero-width spaces the app uses as line-break hints.

### Siri AI and App Shortcuts

The shipping shortcuts use a region or an earlier-day enum in the phrase. The date intent also accepts a date in Shortcuts and can ask for a missing day. Test the spoken date prompt and the preset days in each supported Siri language.

The [iOS 27.3 integration](siri-and-app-intents.md) adds four developer-preview tools alongside nine App Shortcuts, with region aliases, spoken local forecasts and a guide to the installed app name. The shared actions still target iOS and watchOS 26. The notes above describe the October build. In 6.1, failed local favorites are reported, identical forecast days are spoken once, and OS 26 uses the full spoken answer.

Possible follow-ups include an interactive snippet with previous and next day buttons, donations for explicit region opens and Spotlight indexing of public regions.

`ForecastAnswerTests` cover the language mapping, localized wording, voice-only phrasing, emergency text and unassessed danger levels; repository and client tests cover the Swedish language plumbing.

## Testing and remaining checks

Tests use Swift Testing, parameterized cases, injected clocks and providers, isolated temporary stores and deterministic errors. They exercise actual policy, selection, service and query code rather than reproducing it in tests. No test depends on live winter data or the user's cache, GPS or preferences. Existing XCTest UI tooling remains available; AppIntentsTesting requires the newer SDK and is deferred.

Verified on October 12, 2026 with Xcode 26.6 (17F113), Swift 6.3.3 and the bundled 26.5 SDKs:

- 120 tests in 17 suites pass on iPhone 17 Pro, iOS Simulator 26.5, and Mac Catalyst. Parameterized cases expand this to 162 individual executions per platform; no failures or skips. Coverage includes concurrent cold-launch navigation, queued snapshot writes, regional day labels, widget history windows, morning suggestions, publication backoff, saved status and Norwegian/Swedish validity boundaries. The polish pass adds regression tests proving activation/fixed-region browsing never requests location permission, while explicit current-position actions do. Existing regressions cover VoiceOver guidance and preservation of the current Swedish snapshot after active-endpoint failures.
- The `SkredvarselWatch` scheme builds for Apple Watch Series 11 (46mm), watchOS Simulator 26.5. The final iOS and Catalyst Debug builds also pass. Signing was disabled. The Watch asset compiler reports a simulator device-trait warning; there are no Swift compiler errors.
- Before this review-fix pass, Release builds passed for iOS/iPadOS, the embedded watch app and both widget extensions, and Mac Catalyst with its widget. The earlier iPad mini test run also passed (105 tests / 130 parameterized executions).
- Project and all seven localizations pass plist validation; `git diff --check` passes.
- Winter-date app smoke checks cover Trollheimen and Abisko/Riksgränsfjällen using `SKREDVARSEL_PREVIEW_DATE=2026-02-21T12:00:00Z` and region deep links. The system date remains unchanged.
- The polish pass checks Lyngen on iPhone in light/dark modes, accessibility-extra-large text, adaptive region rows, named forecast days and the generated share preview. After resetting simulator location permission, launching and browsing the map show no prompt; the explicit Locate button does. The prompt was declined and normal text size/light appearance restored after verification.
- The iPad Pro 11-inch split view was checked with Lyngen and its loaded region sidebar. Watch Series 11 (46mm) checks cover the native Add Region button, a long favourite-region name, the forecast summary, page navigation and the details sheet. The Watch simulator rejects dynamic-text overrides, so larger Watch text, configurable widgets and Always On still need on-device verification.
- The badge-overflow review fix builds on iOS and Mac Catalyst. At the largest accessibility setting, all three day/level rows fit the iPad sidebar without clipping; normal-size text retains the horizontal badge layout. A narrow `.accessibility5` preview covers this layout for future manual checks. No policy or service logic changed, so the full unit suite was not rerun for this layout-only fix.
- The local-location follow-up passes 124 tests / 172 parameterized executions on iPad Pro 11-inch (M5), iOS Simulator 26.5. New tests cover the initial permission request, saved denials/restrictions, presentation of each authorization state, and retrying a failed or empty location lookup. Cancellation also clears the progress state. The simulator's saved permission was verified as **Never**; resetting only this app's permission restored the first-use prompt, and declining it changed the row to **Open Settings**. The Settings action was checked manually.

Physical-device checks remain appropriate for StandBy night rendering, Control Center/Action button invocation, Siri speech, Watch suggestion ranking, location permission prompts and distribution signing. A successful simulator build does not certify those OS-controlled behaviours. Shared snapshot persistence is tested with independent store instances and isolated directories. For interactive widget checks, keep simulator signing enabled (`CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-`); the unsigned installation had no registered app-group container. On 2026-11-29, the signed simulator build registered the shared container and the configured Södra Jämtlandsfjällen widget visibly displayed its region, selected day and “No forecast is available for this day.” All 201 tests passed on iOS Simulator and Mac Catalyst with Xcode 27.2.

[Apple's Swift Testing guidance](https://developer.apple.com/xcode/swift-testing/)

## Deferred SDK work

- New Siri view annotations and AppIntentsTesting.
- StandBy verification with the new SDK on a device. iPhone Duo layout is covered in [iPhone Duo](iphone-duo.md).
