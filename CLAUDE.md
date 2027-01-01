# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

iVarsom (App Store name: "Skredvarsel") is a SwiftUI app providing Norwegian, Swedish and Icelandic avalanche forecasts for iOS, iPadOS, watchOS, and macOS. The main feature is home screen/notification center widgets displaying daily avalanche danger levels from the Norwegian Avalanche Warning Service API and Swedish lavinprognoser.se.

**Language**: Swift 6
**Framework**: SwiftUI
**Dependencies**: Apple frameworks only
**Toolchain**: Xcode 27.3 (27C47) with the iOS 27.3 SDK and Swift 6.4.4 compiler, Swift 6 language mode
**macOS**: Mac Catalyst
**Project format**: Xcode JSON (`Skredvarsel.xcodeproj/project.xcproj`); open and build the `.xcodeproj` bundle. Xcode 27 or later is required to read this format, including on Xcode Cloud.

## Build Commands

```bash
# Build for iOS Simulator (also builds the Watch app and widgets; there is no separate Watch scheme)
xcodebuild build -scheme Skredvarsel -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=latest'

# Run tests
xcodebuild test -scheme Skredvarsel -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=latest'
```

**Xcode shortcuts**: Cmd+B (build), Cmd+U (test), Cmd+R (run)

## Architecture

The app uses focused observable presentation models with protocols at service boundaries. Rendering views receive values, bindings and actions; avoid a generic protocol spanning an entire screen hierarchy.

### Key Directories

- `iVarsom/` - Main iOS/iPadOS/macOS app
  - `Models/` - Data models (AvalancheWarning*, RegionSummary, DangerLevel, AvalancheProblem)
  - `Views/` - SwiftUI views
  - `ViewModels/` - RegionBrowserModel, WarningDetailModel, RegionLocationModel and WarningTranslationModel
  - `Services/` - WarningRepository, provider clients/mapping, caching, favorites and native location
- `iVarsomWidget/` - shared iOS/iPadOS/Catalyst and watchOS widget implementation
- `iVarsomWatch WatchKit Extension/` - watchOS app
- `iVarsomTests/` - deterministic Swift Testing tests (import the app module; do not add production files to this target)

### Core Services

**VarsomApiClient** (`Services/VarsomApiClient.swift`):
- Base URL: `https://api01.nve.no/hydrology/forecast/avalanche/v6.3.0/api`
- Actor isolated, uses async/await and an injectable HTTPTransport
- Methods: `loadRegions()`, `loadWarnings()`, `loadWarningsDetailed()`
- Custom date decoding: `.varsomDate` strategy

**LocationManager** (`Services/LocationManager.swift`):
- Native Core Location wrapper isolated entirely to MainActor
- Cancellation-aware permission/update operations; one-shot location requests time out after 20 seconds, and the wait for the first authorization answer after 10 (it may never come)
- Construct and read authorization on MainActor, including in widgets and intents

**RegionBrowserModel** (`ViewModels/RegionBrowserModel.swift`):
- Per-window region catalog, search and selected region ID; shares FavoritesService
- Owns separate WarningDetailModel and RegionLocationModel instances
- Selection is resolved from the current catalog, with bundled metadata for cold-launch/offline deep links; never retain a stale region copy
- LoadState<Value> carries the result alongside its phase
- Shows saved regions first, then each country as it arrives; `savedAt(_:)` says how old saved ones are

**WarningDetailModel** (`ViewModels/WarningDetailModel.swift`):
- Owns warning loading, selected warning ID and a single loaded snapshot
- Keeps the forecast on screen while loading, and the day the person picked; a saved forecast must include a bulletin in effect now
- Runs in the caller's task and rejects obsolete results
- Receives a WarningRepositoryProviding dependency; no country-routing or disk logic

**WarningRepository** (`Services/WarningRepository.swift`):
- Actor shared by a window's models; widgets and Siri use the same implementation
- Preserves partial country results and last-known-data fallback for the app, with the time each was downloaded; expired days are dropped from saved region lists
- Widgets and Siri use ForecastService with provider-driven refresh deadlines and language-specific shared snapshots
- The live app repository exports successful detailed downloads to the app-group snapshot cache
- Older requests cannot overwrite newer cached data for the same region
- Saved files carry the language they were requested in. Those in another language are not shown while loading, only when the download fails
- LavinprognoserResponse and LavinprognoserMapper separate wire data and pure conversion from HTTP

**Split Swedish regions** (`Models/AvalancheWarningSimple.swift`, `Models/RegionGeoData.swift`):
- The Swedish provider can split a region into two parts for a day, each with its own level. The app keeps one warning per region and day, with the parts in `Parts`
- A region chosen by name uses the highest level. Current position uses the person's own part through `ForecastLocation` and `forecast(inPart:)`; use these rather than a region ID alone when a position is involved
- Maps draw `mapAreas(for:at:daysFromNow:)`, not `features`, so that a split region shows each part's level
- Part borders are features with a `parent` in `regions.geojson`. Regenerate the file with `scripts/download_regions.py`

**Look of 6.1** (`Views/ForecastHeader.swift`, `ForecastCards.swift`, `ForecastProblemCard.swift`, `RegionTile.swift`, `MapForecastCard.swift`, `ShareableWarningView.swift`):
- Danger colors are only for danger, never faded, and always with the number and name. Text on them uses `DangerLevel.contentColor`
- A forecast page is a danger-colored header followed by cards: summary, avalanche problems, assessment, travel advice, weather, details. In two columns `ForecastColumnsLayout` keeps the assessment under the summary and the weather under the problems, and puts each further card in the shorter column
- On the Mac, an active window draws nothing behind the navigation bar of the forecast page, while an inactive one does. `RegionDetail` therefore sets the bar's background there: the danger color while the header passes under it, then `.bar`. Check Mac changes in an active window
- Never set the map's position from a camera change; it stops the next pan. `RegionMapCamera.remember(_:)` notes the camera for the next map
- Emergency messages are never cut off. Nothing on the page may move when the full forecast arrives after the level
- On the Watch, a summary or problem page fits one screen, so that a swipe reaches the next page. A gradient in `containerBackground` fades to black there; use the solid color

**Previews** (`ViewModels/PreviewModels.swift`):
- Use the real browser with fixture services and separate preview preferences
- Never start location or network services
- Debug-only `SKREDVARSEL_PREVIEW_DATE` sets the forecast date for manual winter-data checks
- With a preview date, the Swedish list and map still show the levels of right now, unless a recording is in place. Debug-only `ForecastRecording` and `SKREDVARSEL_SCENE` serve `scripts/screenshots.sh`; see [docs/screenshot-plan.md](docs/screenshot-plan.md)

### Modernization notes

See [docs/modernization.md](docs/modernization.md) for architecture and [docs/platform-integration.md](docs/platform-integration.md) for forecast refresh rules, shared widget storage, controls and Shortcuts.

See [docs/iphone-duo.md](docs/iphone-duo.md) for resizable layouts and iPhone Duo:
- `AdaptiveBrowserState` carries the tab, the map's day, its selection and its forecast sheet across compact/regular changes (folding); keep such state in `ContentView`, not inside one layout. `BrowserMap` applies it for both layouts
- Toolbar items need a title and a symbol (`Label`); close buttons use `Button(role: .close)` in `.cancellationAction`
- Gate iOS 27 APIs with `#available`. Keep the iPhone Duo layout APIs (reserved regions, `toolbarVerticalBehavior`, `axisBehavior`) inside `#if os(iOS) && !targetEnvironment(macCatalyst)`. `AdaptiveModifiers.swift` holds shared wrappers

### Widget System

- Uses AppIntents (iOS 17+) via `SelectRegion` for configuration. A new widget starts with the first favorite (`WidgetQuery`); Siri's query has no default, since it must ask. Read the region with `SelectRegion.regionID`: a widget from before 6.1 may have none stored, and stays on Trollheimen
- `VarsomTimelineProvider` manages timeline entries and update policy
- Supports: systemSmall/Medium/Large/ExtraLarge/ExtraLargePortrait (`HomeScreenWidgetViews.swift`), accessory variants for lock screen/watch (`WarningWidgetView.swift`)
- StandBy and CarPlay support via `widgetRenderingMode` and `showsWidgetContainerBackground` environment variables
- `WarningWidgetContent.background` is the only opaque background, in one `containerBackground(for: .widget)`. The tinted and clear looks keep only opacity, so any other opaque shape becomes a white block: fill shapes only when `showsDangerColors` or `isOnDangerColor` is true. `WidgetLayoutTests` draws every size with and without colors
- The forecast text gives way to the emergency message, never the other way round
- The gallery shows the default region's saved forecast, or `WarningEntry.example`. It never downloads

### Deep Linking

URL schemes:
- iOS: `no.follesoe.iVarsom://region?id={regionId}`
- watchOS: `no.follesoe.iVarsom.watchkitapp://region?id={regionId}`, used only by the complications. The Watch app does not register the scheme, so `simctl openurl` fails

## Localization

- English: `en.lproj/Localizable.strings`
- Norwegian: `nb.lproj/Localizable.strings`
- Swedish: `sv.lproj/Localizable.strings`
- Icelandic: `is.lproj/Localizable.strings`
- Code defaults to Norwegian if system locale starts with "nb"
- New user-visible strings must be added to all eight locale files (en, nb, sv, de, es, fr, it, is); keep keys in sync
- Follow the terminology and conventions in [docs/localization.md](docs/localization.md) (for example, English says "forecast", not "warning", for the daily bulletin)

## Accessibility

When implementing new views or modifying existing ones, always include VoiceOver accessibility support:

- Add `.accessibilityLabel` to visual components (icons, charts, images) that convey information
- Use `.accessibilityElement(children: .ignore)` on composite views to provide a single combined label instead of letting VoiceOver read each child separately. Do NOT use `.accessibilityElement(children: .combine)` — it does not work with the speech language bridge
- Use `.accessibilityHidden(true)` on purely decorative elements (gradients, color bars, background shapes)
- Use `.accessibilityRemoveTraits(.isImage)` on images that serve as labeled diagram/icons (e.g. ExposedHeight) to avoid VoiceOver appending "image"
- Use `.accessibilityAddTraits(.isSelected)` for selectable items when selected
- Add localized accessibility strings to all eight locale files
- Use `DangerLevel.localizedName` for danger level names in accessibility labels (uses the app's locale automatically)
- Existing accessibility string keys: "Danger level %@, %@", compass directions, treeline descriptions, height descriptions

### VoiceOver Speech Language (`.speechLocale()`)

SwiftUI has no `.accessibilityLanguage()` modifier. The `.speechLocale(for: regionId)` modifier in `Country.swift` bridges this gap — it sets both the SwiftUI `.environment(\.locale)` (for rendered Text) AND UIKit `accessibilityLanguage` via a hidden `UIViewRepresentable` (for String-based accessibility labels).

**Placement rules — these are critical:**
- For views inside a NavigationLink, apply `.speechLocale()` on the **NavigationLink itself** in the parent view, not inside the child view. NavigationLink creates the UIKit accessibility element above the child content, so a bridge inside the child can't reach it.
- For standalone views (not in NavigationLink), apply `.speechLocale()` on the view that has `.accessibilityElement(children: .ignore)` or on its immediate parent.
- The bridge walks DOWN the UIKit subtree from its parent. Never walk up — shared ancestors in List/UICollectionView cause rows with different languages to overwrite each other.
- On watchOS there is no UIKit bridge; `.speechLocale()` only sets the environment locale (works for rendered Text only).
- Known limitation: UISearchBar (from `.searchable()`) is unreachable from the bridge.

## Git Workflow

- Do NOT commit changes unless explicitly asked to do so
- Do NOT push to remote unless explicitly asked to do so
- Wait for the user to review changes before committing
