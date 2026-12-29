import Foundation

/// Pure conversion: the same response, date and language produce the same warning.
struct LavinprognoserMapper {
    let date: Date
    let languageKey: Int

    func regions(from overview: LavinprognoserResponse.OverviewResponse) -> [RegionSummary] {
        return overview.content.areaPageLinksArea.areaPageLinks
            .filter { $0.areaId > 0 }
            .map { link in
                let syntheticId = Country.syntheticId(from: link.areaId)
                let name = regionName(link.areaName)
                var warning = overviewWarning(for: link, regionId: syntheticId, regionName: name)
                // A split region has no level of its own.
                if link.risk == 0, let links = link.areaSubPageLinks, !links.isEmpty {
                    let parts = links.map { link in
                        var part = overviewWarning(for: link, regionId: syntheticId, regionName: name)
                        part.RegId = Country.syntheticId(from: link.areaId)
                        part.Part = forecastPart(link, in: name, day: nil)
                        return part
                    }
                    warning.DangerLevel = parts.map(\.DangerLevel).max()!
                    warning.MainText = levelsText(zip(parts, links).map { ($0.Part?.shortName ?? "", $0.DangerLevel, $1.riskText) })
                    warning.Parts = parts
                }
                return RegionSummary(
                    Id: syntheticId,
                    Name: name,
                    TypeName: "A",
                    AvalancheWarningList: [warning])
            }
    }

    private func overviewWarning(
        for link: LavinprognoserResponse.AreaPageLink, regionId: Int, regionName: String
    ) -> AvalancheWarningSimple {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: date)!
        return AvalancheWarningSimple(
            RegId: regionId,
            RegionId: regionId,
            RegionName: regionName,
            RegionTypeName: "A",
            ValidFrom: date,
            ValidTo: tomorrow,
            NextWarningTime: tomorrow,
            PublishTime: date,
            DangerLevel: level(link.risk),
            MainText: link.riskText ?? "",
            LangKey: languageKey)
    }

    func warning(from forecast: LavinprognoserResponse.LavinForecast, regionId: Int) -> AvalancheWarningDetailed {

        let validTo = parseSwedishDate(forecast.validTo) ?? Calendar.current.date(byAdding: .day, value: 1, to: date)!
        // Swedish forecasts are valid from 18:00 the previous day to 18:00 the forecast day.
        // Use validTo as the display date so the day picker shows the correct forecast day.
        let validFrom = validTo
        let publishDate =
            forecast.changeDate.flatMap { parseSwedishDate($0) }
            ?? parsePublishedDate(forecast.publishedDate)
            ?? date

        let dangerLevel = level(forecast.risk)
        // assessmentContent is the forecaster-written text shown on the web page.
        // recommendation is a generic canned text for the danger level.
        // Use assessmentContent as the main text, falling back to recommendation.
        let mainText =
            forecast.assessmentContent.map { stripHtml($0) }
            ?? stripHtml(forecast.recommendation ?? "")

        let problems = forecast.avalancheProblem?.problems?.enumerated().map { (index, problem) in
            mapProblem(problem, index: index, dangerLevel: forecast.risk)
        }

        // Use forecast id combined with regionId for unique RegId
        let regId = regionId + forecast.id

        return AvalancheWarningDetailed(
            PreviousWarningRegId: nil,
            DangerLevelName: forecast.riskLabel,
            UtmZone: 0,
            UtmEast: 0,
            UtmNorth: 0,
            Author: nil,
            AvalancheDanger: nil,
            EmergencyWarning: nil,
            SnowSurface: nil,
            CurrentWeaklayers: nil,
            LatestAvalancheActivity: nil,
            LatestObservations: nil,
            ExposedHeightFill: 0,
            ExposedHeight1: 0,
            AvalancheProblems: problems,
            AvalancheAdvices: nil,
            RegId: regId,
            RegionId: regionId,
            RegionName: regionName(forecast.location),
            RegionTypeId: 0,
            RegionTypeName: "A",
            DangerLevel: dangerLevel,
            ValidFrom: validFrom,
            ValidTo: validTo,
            NextWarningTime: validTo,
            PublishTime: publishDate,
            MainText: mainText,
            LangKey: languageKey,
            BulletinValidFrom: parseSwedishDate(forecast.validFrom))
    }

    /// One warning per forecast day for a region the provider has split into
    /// parts, normally a single day. Around the 18:00 changeover the parts can be
    /// on different days; a part without a bulletin for a day stays listed as not
    /// assessed rather than disappearing.
    func warnings(
        fromParts parts: [(link: LavinprognoserResponse.AreaPageLink, forecast: LavinprognoserResponse.LavinForecast?)],
        regionId: Int, regionName: String
    ) -> [AvalancheWarningDetailed] {
        let calendar = ForecastSelection.calendar(regionID: regionId)
        let bulletins = parts.map { part in part.forecast.map { warning(from: $0, regionId: regionId) } }
        let days = Set(bulletins.compactMap { $0.map { calendar.startOfDay(for: $0.ValidFrom) } })
        return days.sorted().map { day in
            let published = bulletins.map { bulletin in
                bulletin.flatMap { calendar.isDate($0.ValidFrom, inSameDayAs: day) ? $0 : nil }
            }
            let template = published.compactMap(\.self)[0]
            let warnings = zip(parts, published).map { part, bulletin in
                var warning = bulletin ?? notAssessed(like: template, partId: Country.syntheticId(from: part.link.areaId))
                warning.RegionName = regionName
                warning.Part = forecastPart(part.link, in: regionName, day: warning.forecastDateIdentifier)
                return warning
            }
            return combine(warnings, on: day, calendar: calendar)
        }
    }

    // MARK: - Mapping Helpers

    /// The region's warning for a day on which its parts have separate bulletins.
    private func combine(_ parts: [AvalancheWarningDetailed], on day: Date, calendar: Calendar) -> AvalancheWarningDetailed {
        var region = parts.max { $0.DangerLevel < $1.DangerLevel }!
        // The parts' bulletin IDs change as they are revised. Identify the
        // region's warning by its day, so that saved references keep working.
        let components = calendar.dateComponents([.year, .month, .day], from: day)
        region.RegId = region.RegionId + components.year! * 10_000 + components.month! * 100 + components.day!
        region.BulletinValidFrom = parts.compactMap(\.BulletinValidFrom).min()
        region.ValidTo = parts.map(\.ValidTo).max()!
        region.NextWarningTime = parts.map(\.NextWarningTime).min()!
        region.PublishTime = parts.map(\.PublishTime).max()!
        region.AvalancheProblems = nil
        region.Part = nil
        region.Parts = parts
        // Widgets and Siri show a single text. Start with every level, so that a
        // shortened text still tells them apart.
        let levels = levelsText(parts.map { ($0.Part?.shortName ?? "", $0.DangerLevel, $0.DangerLevelName) })
        let texts = parts.filter { !$0.MainText.isEmpty }.map { "\($0.Part?.shortName ?? ""): \($0.MainText)" }
        region.MainText = ([levels] + texts).joined(separator: " ")
        return region
    }

    private func notAssessed(like template: AvalancheWarningDetailed, partId: Int) -> AvalancheWarningDetailed {
        var warning = template
        warning.RegId = partId
        warning.DangerLevel = .unknown
        warning.DangerLevelName = nil
        warning.MainText = ""
        warning.AvalancheProblems = nil
        return warning
    }

    private func level(_ risk: Int) -> DangerLevel { DangerLevel(rawValue: String(risk)) ?? .unknown }

    /// "West: 2, Moderate. East: 1, Low.", using the provider's own words so that
    /// the text stays in the bulletin's language.
    private func levelsText(_ parts: [(name: String, level: DangerLevel, label: String?)]) -> String {
        parts.map { part in
            guard part.level != .unknown else {
                return "\(part.name): \(languageKey == 3 ? "Ej bedömd" : "Not assessed")."
            }
            return "\(part.name): " + [part.level.description, part.label].compactMap(\.self).joined(separator: ", ") + "."
        }.joined(separator: " ")
    }

    private static let compassWords: Set<Substring> = [
        "North", "Northeast", "East", "Southeast", "South", "Southwest", "West", "Northwest",
    ]

    /// English names repeat the region, sometimes spelled differently, as in
    /// "Södra Jämtlandsfjällen  East" and "Abisko-Riksgränsen East".
    private func partName(_ name: String, in region: String) -> String {
        let name = collapsingSpaces(name)
        if let last = name.split(separator: " ").last, Self.compassWords.contains(last) { return String(last) }
        return name.hasPrefix(region + " ") ? String(name.dropFirst(region.count + 1)) : name
    }

    private func forecastPart(_ link: LavinprognoserResponse.AreaPageLink, in region: String, day: String?) -> ForecastPart {
        ForecastPart(
            id: Country.syntheticId(from: link.areaId),
            name: partName(link.areaName, in: region),
            places: link.areas.map(collapsingSpaces),
            url: LavinprognoserApiClient.url(path: link.url, query: day.map { "forecast_date=\($0)" }))
    }

    private func collapsingSpaces(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The provider writes "Skäcker-  och Offerdalsfjällen" and "Skäcker - och
    /// Offerdalsfjällen " for the same region.
    private func regionName(_ name: String) -> String {
        collapsingSpaces(name).replacingOccurrences(of: " - och ", with: "- och ")
    }

    private func mapProblem(_ problem: LavinprognoserResponse.LavinProblem, index: Int, dangerLevel: Int)
        -> AvalancheProblem
    {
        let typeId = mapProblemTypeId(problem.problemId)
        let typeName = problem.description?.title ?? mapProblemTypeName(problem.problemId)
        let expositions = mapExpositions(problem.direction)
        let (heightFill, height1, height2) = mapAltitude(problem.altitude)

        let spreadName = problem.spread?.spread ?? ""
        let sensitivityName = problem.spread?.sensitivity ?? ""

        // Use information descriptions for a more meaningful summary
        let triggerText =
            problem.information?
            .compactMap { $0.description }
            .map { stripHtml($0) }
            .filter { !$0.isEmpty }
            .joined(separator: " ") ?? [sensitivityName, spreadName].filter { !$0.isEmpty }.joined(separator: ", ")

        // Use position.content (risk management + characteristics) stripped of HTML
        let causeText = stripHtml(problem.position?.content ?? "")

        return AvalancheProblem(
            AvalancheProblemId: index + 1,
            AvalancheExtId: 0,
            AvalancheExtName: "",
            AvalCauseId: 0,
            AvalCauseName: causeText,
            AvalProbabilityId: 0,
            AvalProbabilityName: "",
            AvalTriggerSimpleId: 0,
            AvalTriggerSimpleName: "",
            AvalTriggerSensitivityId: problem.spread?.sensitivityId ?? 0,
            AvalTriggerSensitivityName: sensitivityName,
            DestructiveSizeExtId: 0,
            DestructiveSizeExtName: "",
            AvalPropagationId: problem.spread?.spreadId ?? 0,
            AvalPropagationName: spreadName,
            AvalancheTypeId: 0,
            AvalancheTypeName: "",
            AvalancheProblemTypeId: typeId,
            AvalancheProblemTypeName: typeName,
            ValidExpositions: expositions,
            ExposedHeight1: height1,
            ExposedHeight2: height2,
            ExposedHeightFill: heightFill,
            TriggerSenitivityPropagationDestuctiveSizeText: triggerText,
            DangerLevel: dangerLevel,
            DangerLevelName: "")
    }

    /// Map Swedish EAWS problemId to Norwegian TypeId for icon selection
    private func mapProblemTypeId(_ problemId: Int) -> Int {
        switch problemId {
        case 1: return 3  // New snow → AvalancheProblemNewSnow
        case 2: return 10  // Wind slab → AvalancheProblemDriftingSnow
        case 3: return 30  // Persistent slab → AvalancheProblemOldSnow
        case 4: return 5  // Wet snow → AvalancheProblemWetSnow
        case 5: return 50  // Glide snow → AvalancheProblemGlidingSnow
        case 6: return 10  // Wind slab (alternate ID) → AvalancheProblemDriftingSnow
        case 7: return 7  // Favourable situation → AvalancheProblemNewSnow
        default: return 0
        }
    }

    private func mapProblemTypeName(_ problemId: Int) -> String {
        switch problemId {
        case 1: return "New snow"
        case 2: return "Wind slab"
        case 3: return "Persistent slab"
        case 4: return "Wet snow"
        case 5: return "Glide snow"
        case 6: return "Wind slab"
        case 7: return "Favourable situation"
        default: return "Unknown"
        }
    }

    /// Convert 8 direction panels to ValidExpositions string "10101010" format
    /// Order: N, NE, E, SE, S, SW, W, NW
    private func mapExpositions(_ direction: LavinprognoserResponse.LavinDirection) -> String {
        let panels = [
            direction.northPanel.state,
            direction.northEastPanel.state,
            direction.eastPanel.state,
            direction.southEastPanel.state,
            direction.southPanel.state,
            direction.southWestPanel.state,
            direction.westPanel.state,
            direction.northWestPanel.state,
        ]
        return panels.map { $0 ? "1" : "0" }.joined()
    }

    /// Map treeline booleans to ExposedHeightFill
    /// 1 = above only (top), 2 = below only (bottom), 4 = middle band
    private func mapAltitude(_ altitude: LavinprognoserResponse.LavinAltitude) -> (
        fill: Int, height1: Int, height2: Int
    ) {
        let above = altitude.altitudeMeterAboveTreeline.state
        let treeline = altitude.altitudeMeterTreeline.state
        let below = altitude.altitudeMeterBelowTreeline.state

        if above && !below {
            return (1, 0, 0)  // Top section
        } else if below && !above {
            return (2, 0, 0)  // Bottom section
        } else if treeline && !above && !below {
            return (4, 0, 0)  // Middle band
        } else {
            // All active or mixed - show full mountain
            return (1, 0, 0)
        }
    }

    /// Parse Swedish date format "Saturday 21/02-2026 18:00"
    private func parseSwedishDate(_ dateString: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Europe/Stockholm")

        // Try English format: "Saturday 21/02-2026 18:00"
        formatter.dateFormat = "EEEE dd/MM-yyyy HH:mm"
        if let date = formatter.date(from: dateString) {
            return date
        }

        // Try Swedish format: "lördag 21/02-2026 18:00"
        formatter.locale = Locale(identifier: "sv_SE")
        if let date = formatter.date(from: dateString) {
            return date
        }

        // Try Norwegian format: same pattern but different locale
        formatter.locale = Locale(identifier: "nb_NO")
        return formatter.date(from: dateString)
    }

    /// Parse "2026-02-20" publishedDate format
    private func parsePublishedDate(_ dateString: String) -> Date? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Europe/Stockholm")
        return formatter.date(from: dateString)
    }

    /// Strip HTML tags, Word metadata, and inline styles/scripts from assessment content.
    /// Swedish forecasters sometimes paste from MS Word, embedding conditional comments
    /// like `<!--[if gte mso 9]><xml>...<w:View>Normal</w:View>...</xml><![endif]-->`
    /// that leave junk text when only tags are stripped.
    private func stripHtml(_ html: String) -> String {
        var result = html
        // Remove MS Word conditional comments: <!--[if ...]>...<![endif]-->
        result = result.replacingOccurrences(
            of: "(?s)<!--\\[if[^\\]]*\\]>.*?<!\\[endif\\]-->",
            with: "",
            options: .regularExpression)
        // Remove remaining HTML comments: <!--...-->
        result = result.replacingOccurrences(
            of: "(?s)<!--.*?-->",
            with: "",
            options: .regularExpression)
        // Remove <style>...</style> and <script>...</script> blocks entirely
        for tag in ["style", "script"] {
            result = result.replacingOccurrences(
                of: "(?s)<\(tag)[^>]*>.*?</\(tag)>",
                with: "",
                options: [.regularExpression, .caseInsensitive])
        }
        // Remove remaining HTML tags
        result = result.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return
            result
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#45;", with: "-")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
