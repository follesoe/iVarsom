# Siri and App Intents in Skredvarsel 6.1

The app and Watch offer nine App Shortcuts with 15 phrases in each of eight languages. The existing six shortcuts and their 11 original phrases are preserved. The phone and Mac Catalyst apps also expose the four forecast actions as tools for the [Siri AI Developer Preview](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview) on eligible 27.3 devices. Apple enables these tools for development-signed builds and internal TestFlight. External TestFlight and App Store installations use the public integration.

## What to say

On iPhone or iPad, open Settings in the app and choose Siri & Shortcuts to see examples using a favorite region and the installed app name. The guide links to Shortcuts. A dismissible Siri tip on a region detail can also show a system-suggested phrase. The app associates the displayed region with its stable entity identifier so Siri can use onscreen context.

| Intent | Example with English Siri | Result |
| --- | --- | --- |
| [GetAvalancheWarningIntent](../iVarsom/GetAvalancheWarningIntent.swift) | “Check Tromso in Avalanche Forecast” | Reads the current Tromsø bulletin. The longer questions for today and tomorrow still work. |
| Same intent, preset location | “Read my local forecast in Avalanche Forecast” | Reads the bulletin in the background if location access is already granted and the coordinate is covered. |
| [GetAvalancheWarningForDateIntent](../iVarsom/ForecastQueryIntents.swift) | “What was the avalanche danger in Lyngen yesterday with Avalanche Forecast” | Looks up a regional calendar day. Shortcuts can pass an explicit date. |
| [GetFavoriteForecastsIntent](../iVarsom/ForecastQueryIntents.swift) | “Get tomorrow's forecast for my favorites in Avalanche Forecast” | Uses the tomorrow preset. Existing favorites phrases still use the current bulletin. |
| [OpenRegionIntent](../iVarsom/ForecastNavigation.swift) | “Open Ofoten in Avalanche Forecast” | Navigates to the selected region. “Open my local forecast” requests location in the foreground if needed. |

For a shorter command, save **Get Avalanche Forecast** with a fixed region as a personal shortcut called **Mountain report**. [Siri can run it by name](https://support.apple.com/guide/shortcuts/apd07c25bb38/ios). This helps when Siri and the app use different languages.

## Names and recognition

The original review found three different English names across the store, installed app and Watch. Apple uses the localized [CFBundleDisplayName](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundledisplayname) for Siri and the Home Screen. All phrases use the application-name token. The action title inside Shortcuts and the Fastlane listing have separate roles.

| Language | 6.0 phone name | 6.1 phone, Watch and Mac name |
| --- | --- | --- |
| English | Avalanche Warnings | [Avalanche Forecast](https://apps.apple.com/us/app/id1613060787?l=en-US) |
| Norwegian Bokmål | Skredvarsel | [Skredvarsel](https://apps.apple.com/no/app/id1613060787?l=nb) |
| Swedish | Lavinprognoser | [Lavinvarning](https://apps.apple.com/se/app/id1613060787?l=sv) |
| Icelandic | System fallback | Snjóflóðaspá |
| German | System fallback | Lawinenwarnungen |
| Spanish | System fallback | Alertas de avalanchas |
| French | System fallback | Alertes avalanches |
| Italian | System fallback | Avvisi valanghe |

The phone previously omitted four localized InfoPlist tables, including permission descriptions. Watch had no localized display names or shortcut phrase tables. Both now package all eight tables of each kind. Phone and Watch declare matching aliases through `INAlternativeAppNames`, including Skredvarsel and the previous English or Swedish name. [Apple’s App Shortcuts session](https://developer.apple.com/videos/play/wwdc2023/10102/) discusses synonyms, while the [SiriKit guide](https://developer.apple.com/documentation/sirikit/specifying-synonyms-for-your-app-name) describes an Intents extension requirement. Test actual recognition on an upgraded device. [CFBundleSpokenName](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundlespokenname) controls spoken output. SwiftUI speech locales help VoiceOver read place names.

### Regions and voice answers

- [RegionConfigOptionAppEntity](../iVarsom/RegionConfigOptionAppEntity.swift) exposes the finite region catalog through `EnumerableEntityQuery` and supports text matching. Stable IDs restore saved choices. Current position is a symbolic option with no coordinates. Siri synonyms and exact query matches share a list, including Tromso, Vest Finnmark and Abisko. Partial matches can return multiple results. [AppShortcuts.swift](../iVarsom/AppShortcuts.swift) refreshes vocabulary on activation and changes to enabled countries, favorite order, location permission or locale, following [Apple's registration guidance](https://developer.apple.com/documentation/appintents/acceleratingappinteractionswithappintents).
- [ForecastRegionResolver](../iVarsom/Services/ForecastService.swift) requires a containing polygon for local intent requests. Outside the forecast areas a person can request a named region. Widgets and the map retain their existing nearest-region logic. Vocabulary refresh does not request a GPS fix.
- [ForecastAnswer](../iVarsom/ForecastAnswer.swift) uses the request locale and voice-only context starting on OS 27. On OS 26 it uses the app language and includes the full spoken details. Norwegian and Swedish requests select native bulletins in Norway and Sweden. Icelandic requests select Icelandic bulletins in Iceland. Other combinations use English. Provider text can differ from the introduction language.
- Favorites speak emergencies and missing results before up to four region forecasts. A failed local lookup is reported. A shared day is said once and differing days are identified per region. This matters after the Swedish evening rollover.
- [AvalancheForecastEntity](../iVarsom/AvalancheForecastEntity.swift) preserves the regional date, optional rating, summary, validity, download time and cache state. It adds active emergency text and a provider link. Norway and Sweden link to a date, while Iceland links to the latest bulletin for the region. Missing data stays distinct from a published unrated bulletin. No action generates a slope assessment.

The [country settings](iceland-integration.md#country-preferences) filter named choices, search results and examples in the guide. Saved region IDs and the current location still work when a country is hidden. With Iceland enabled, try “Check Trollaskagi in Avalanche Forecast” with English Siri. Both Tröllaskagi and Trollaskagi resolve to Tröllaskagi, utanverður. App localization alone does not add a Siri recognition language.

## What 27.3 makes possible

[Apple's December App Intents update](https://developer.apple.com/documentation/updates/appintents) introduces custom actions, entities, authentication options and multi-action skills in the developer preview. The [schema catalog](https://developer.apple.com/documentation/appintents/app-schema-domains) has no avalanche forecast domain. The new video schema is unrelated. Use the custom tool approach for forecasts.

[Apple announced Norwegian Siri AI with 27.3](https://www.apple.com/no/newsroom/2026/12/siri-ai-is-available-today/). Its rollout list includes English and Norwegian but omits Swedish and Icelandic. Apple also lists EU restrictions on iPhone, iPad and Apple Watch. Check [device, language and account eligibility](https://support.apple.com/en-us/127893) on each test device. Ordinary Siri and Apple Intelligence language support are separate from custom tool availability.

**The app name still matters.** In a fresh background request, use the app name. With the app in front, an active Live Activity, or a continuing conversation that already identified the app, [Siri can use context](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview). The following are proposed test conversations, not shipping phrases.

| Context | Request | Expected behavior |
| --- | --- | --- |
| App closed | “Ask Avalanche Forecast for the danger in Lyngen tomorrow.” | Resolve Lyngen and the regional tomorrow. Return the published bulletin or state that none is available. |
| Tromsø detail visible | “What about tomorrow here?” | Resolve the displayed region. Clarify if “here” could mean GPS instead. |
| Follow-up | “What was it last Friday?” | Retain the region, use its local date and query the archive. Keep current data intact. |
| Favorites | “Which of my favorites have an emergency warning?” | Include any missing results explicitly. Never infer that every region is clear from a partial response. |
| Cross-app, later | “Share that bulletin with my group.” | Offer a dated, attributed representation with validity, emergency and saved status. Let the user choose recipients and confirm sending. |

### Compatibility and developer testing

[Apple's custom actions guide](https://developer.apple.com/documentation/appintents/bringing-custom-actions-and-content-to-siri) warns that tool routing replaces App Shortcut invocation by Siri within the preview. Keep all four tools together and preserve all nine shortcuts for other surfaces, earlier versions and Watch. Widget configuration stays out of the tool set.

Xcode 27.3 rejected the direct `@AppIntent(.tool)` annotation on the existing OS 26 types. The project uses availability-gated `ToolIntent` conformances in the app target. The SDK excludes watchOS. Xcode’s analyzer detects four tools, including the region and date parameters. App and widget deployment targets stay at 26.0.

The nine forecast properties and the region ID have localized descriptions in all eight languages. The descriptions distinguish the forecast day from the download time, explain the [European danger scale](https://www.avalanches.org/standards/avalanche-danger-scale/) and clarify what a missing rating or emergency message means.

Keep the title and description literals on each `@Property` declaration so Xcode can extract them at build time. [EntityProperty+Compatibility.swift](../iVarsom/EntityProperty+Compatibility.swift) selects [Apple’s description initializer](https://developer.apple.com/documentation/appintents/entityproperty/init%28title%3Adescription%3Aauthenticationpolicy%3Avisibility%3A%29) at runtime on 27.3 and later. Earlier systems use the original initializer for each of the five value types. This preserves existing entity and property identifiers, value types and optionality.

Set `APP` to the built iOS or Mac Catalyst app path. The [property check](../scripts/check_siri_properties.py) reads the analyzer’s output for every bundled language and fails if any of the ten descriptions are missing or fall back to English. Check the Watch separately in an iOS device build.

```sh
python3 scripts/check_siri_properties.py "$APP"
xcrun sirimetadataanalyzer "$APP" --skip-embedded-apps --language en
xcrun sirimetadataanalyzer "$APP" --skip-embedded-apps --language nb
xcrun sirimetadataanalyzer "$APP/Watch/Skredvarsel.app" --skip-embedded-apps
```

## Verification before release

The tests in [ForecastAnswerTests](../iVarsomTests/ForecastAnswerTests.swift) and [ForecastPlatformTests](../iVarsomTests/ForecastPlatformTests.swift) cover formatting, date boundaries, cache state, alias lookup, permission and geographic boundaries, presets and localized bundle resources. Use [Siri Evaluations](https://developer.apple.com/documentation/SiriEvaluations/evaluating-your-apps-integration-with-siri) in a UI test target on a configured physical device for live intent and parameter checks. Static analysis cannot measure recognition of a Norwegian name spoken with an English accent.

| Device test | Pass condition |
| --- | --- |
| English phone and Siri, then English Siri with the app set to Norwegian | Compare typed and spoken “Open Avalanche Warnings,” “Open Avalanche Forecast” and “Open Skredvarsel.” Record the transcript, chosen app and actual shortcut name separately. |
| Norwegian phone and Siri, Swedish phone using ordinary Siri, paired Watch | Check localized names, exact supplied phrases and saved shortcuts before and after an upgrade. Verify recognition of legacy names before changing defaults. |
| Same command in Shortcuts, typed Siri and spoken Siri | Failure in Shortcuts points to execution. A correct typed request with a different spoken transcript points to recognition. Correct transcription with the wrong action calls for checking phrase matching and entity selection. |
| Region and date | Verify exact IDs for similar names, missing-region prompts, tomorrow, yesterday, explicit dates and the Swedish day boundary. Hide Iceland and check that a saved shortcut for Tröllaskagi still resolves while new searches exclude it. |
| Voice only, locked phone, location denied or outside coverage, offline and missing data | Verify the spoken region, date, emergency, unknown rating, saved age and partial failures without relying on a visible snippet. No permission prompt from background vocabulary refresh. |
| Internal versus external TestFlight | Verify preview tools and contextual follow-ups internally. Recheck public App Shortcuts separately with preview functionality unavailable. |

No physical microphone, Siri routing, Spotlight ranking, production alias recognition or TestFlight result is claimed by these build checks.
