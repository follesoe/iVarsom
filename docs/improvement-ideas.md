# Improvement Ideas

## Quick Wins

### Push Notifications for High Danger Levels
Let users set a threshold (e.g., level 3+) and get notified when their favorited regions hit it. Could use background app refresh to check the API periodically.

### ~~Offline Caching~~ (Done)
Implemented in `CacheService.swift` as JSON files in the OS caches directory. The region list and forecast pages show the saved copy at once, marked with its age, while new forecasts download. The saved copy stays if the download fails. Days that have passed are never shown as current. See [platform integration](platform-integration.md#saved-forecasts-in-the-app).

### ~~Siri / App Shortcuts Integration~~ (Done)
Fully implemented across `GetAvalancheWarningIntent.swift`, `AppShortcuts.swift`, `AvalancheWarningSnippetView.swift`, and `RegionConfigOptionAppEntity.swift`. Supports Norway, Sweden, Iceland, and current-position queries with voice dialog, visual snippets, and localized Siri phrases in all eight app languages.

### VoiceOver / Accessibility Improvements
Adding proper accessibility labels to the expositions compass, danger icons, and height visualizations would help visually impaired users.

## Medium Effort

### Trip Planning View
A multi-day, multi-region view where you pick a date range and a few regions to compare forecasts side-by-side. Useful when deciding where to go for a weekend.

### Live Activities / Dynamic Island
Show the current danger level as a Live Activity for a selected region during a trip day.

### ~~Avalanche Problem Trend Indicators~~ (Done)
Implemented in `RegionSummary.swift`. Shows rising/stable/falling trend arrows comparing today vs tomorrow danger levels. Displayed in region list rows and map annotation labels. Uses diagonal SF Symbol arrows (`arrow.up.right`, `arrow.right`, `arrow.down.right`) colored by the higher danger level.

## Larger Features

### ~~Share Warnings~~ (Done)
Share sends the forecast as a picture with a link to the provider's page for that day. See `ForecastShareLink.swift` and `ShareableWarningView.swift`.

### ~~Interactive Map Improvements~~ (Done)
Tapping a region outlines it and shows a card with its level, warnings and avalanche problems. The card opens the full forecast, and a control below it chooses the day. See `MapForecastCard.swift` and `BrowserMap.swift`.

### Each Region's Own Mountains
The skyline behind the danger level is a drawing. It could follow a real ridge in each region, such as the Lyngen Alps or Tröllaskagi.

### Apple Watch Complications with Multiple Regions
Currently the watch widget shows one region. A "stack" of favorites would be useful for people who travel between areas.

## Data Sources Investigated

### Finland (Ilmatieteenlaitos)
Investigated in February 2026. Finland has no open API for avalanche forecasts. All data is server-rendered PNG images. Revisit if FMI publishes an API.
