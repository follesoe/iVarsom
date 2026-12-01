import Foundation

struct IcelandMapper {
    let language: VarsomApiClient.Language
    private var isIcelandic: Bool { language == .icelandic }

    func warnings(from detail: IcelandResponse.Detail, regionID: Int, from: Date, to: Date) throws
        -> [AvalancheWarningDetailed]
    {
        let calendar = ForecastSelection.calendar(regionID: regionID)
        let published = try Self.date(detail.createdAt)
        let bulletinStart = try Self.date(detail.validFrom)
        // IMO's validTo is a forecast DAY (midnight), included in both the
        // website's date range and its daily danger icons. Normalize to an
        // exclusive midnight after that day, without extending missing days.
        let finalDay = calendar.startOfDay(for: try Self.date(detail.validTo))
        guard bulletinStart <= finalDay else { throw IcelandApiClient.APIError.invalidResponse }
        let firstDay = max(calendar.startOfDay(for: from), calendar.startOfDay(for: bulletinStart),
                           calendar.startOfDay(for: published))
        let lastDay = min(calendar.startOfDay(for: to), finalDay)
        let assessment = [
            (isIcelandic ? "Snjóþekja" : "Snowpack", detail.snowpack),
            (isIcelandic ? "Nýleg snjóflóð" : "Recent avalanches", detail.recentAvalanches),
            (isIcelandic ? "Veðurspá" : "Weather forecast", detail.weatherForecast)
        ].compactMap { title, text -> String? in
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : "\(title)\n\(text)"
        }.joined(separator: "\n\n")

        return try detail.dangers.map { (try Self.date($0.key), try Self.dangerLevel($0.value)) }
            .sorted { $0.0 < $1.0 }
            .compactMap { day, danger in
                // Only the latest bulletin's text/problems exist at this endpoint.
                // Never attach them to older danger entries, even within a revised
                // bulletin's advertised period before this revision was published.
                guard day >= firstDay, day <= lastDay, let danger else { return nil }
                let end = calendar.date(byAdding: .day, value: 1, to: day)!
                let problems = try detail.problems.enumerated().map {
                    try problem($0.element, index: $0.offset, danger: danger)
                }
                return AvalancheWarningDetailed(
                    PreviousWarningRegId: nil, DangerLevelName: nil, UtmZone: 0, UtmEast: 0, UtmNorth: 0,
                    Author: "Veðurstofa Íslands", AvalancheDanger: assessment.isEmpty ? nil : assessment,
                    EmergencyWarning: nil, SnowSurface: detail.snowpack, CurrentWeaklayers: nil,
                    LatestAvalancheActivity: detail.recentAvalanches, LatestObservations: nil,
                    ExposedHeightFill: 0, ExposedHeight1: 0, AvalancheProblems: problems, AvalancheAdvices: nil,
                    RegId: regionID * 100000 + Int(day.timeIntervalSince1970 / 86400),
                    RegionId: regionID, RegionName: detail.regionName, RegionTypeId: 0, RegionTypeName: "A",
                    DangerLevel: danger, ValidFrom: day, ValidTo: end,
                    // No next-publication timestamp is supplied. A past sentinel
                    // avoids overdue-publication retries; ValidTo still schedules
                    // expiry alongside the shared four-hour revalidation bound.
                    NextWarningTime: .distantPast, PublishTime: published, MainText: detail.keypoints,
                    LangKey: isIcelandic ? 4 : 2, BulletinValidFrom: max(day, bulletinStart))
            }
    }

    static func date(_ value: String) throws -> Date {
        // Detail timestamps omit the offset; Iceland uses UTC year-round.
        let value = value.contains("Z") || value.dropFirst(10).contains("+") ? value : value + "Z"
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        guard let date = formatter.date(from: value) else { throw IcelandApiClient.APIError.invalidResponse }
        return date
    }

    static func dangerLevel(_ value: String) throws -> DangerLevel? {
        switch value {
        case "NoForecast": nil
        case "Stable": .level1
        case "StableToModerate": .level2
        case "ModerateToPoor": .level3
        case "Poor": .level4
        case "Unstable": .level5
        default: throw IcelandApiClient.APIError.invalidResponse
        }
    }

    static func aspects(from: String, to: String) throws -> String {
        let directions = ["N", "Ne", "E", "Se", "S", "Sw", "W", "Nw"]
        guard var index = directions.firstIndex(of: from), let end = directions.firstIndex(of: to) else {
            throw IcelandApiClient.APIError.invalidResponse
        }
        var sectors = Array(repeating: "0", count: 8)
        // Inclusive clockwise arc, exactly as in IMO's map/forecast component.
        while true {
            sectors[index] = "1"
            if index == end { break }
            index = (index + 1) % 8
        }
        return sectors.joined()
    }

    private func problem(_ source: IcelandResponse.Problem, index: Int, danger: DangerLevel) throws -> AvalancheProblem {
        let types = [
            "NewSnow": (7, "New snow", "Nýsnævi"),
            "WindDrift": (10, "Wind-drifted snow", "Skafsnjór"),
            "WeakLayer": (30, "Persistent weak layer", "Viðvarandi veik lög"),
            "WetSnow": (45, "Wet snow", "Votur snjór"),
            "GlidingSnow": (50, "Gliding snow", "Snjóskrið")
        ]
        let probabilities = [
            "Unlikely": ("Unlikely", "Ólíklegt"), "Possible": ("Possible", "Mögulegt"),
            "Likely": ("Likely", "Líklegt"), "VeryLikely": ("Very likely", "Mjög líklegt"),
            "Certain": ("Certain", "Fullvíst")
        ]
        guard let type = types[source.type], let probability = probabilities[source.probability],
              (1...5).contains(source.size), source.heightMeters >= 0 else {
            throw IcelandApiClient.APIError.invalidResponse
        }
        let height: Int
        switch source.height {
        case "Above": height = 1
        case "Below": height = 2
        case "All": height = 5 // All elevations, not a treeline-based assessment.
        default: throw IcelandApiClient.APIError.invalidResponse
        }
        let probabilityText = isIcelandic ? probability.1 : probability.0
        let sizeText = isIcelandic ? "Stærð \(source.size) af 5" : "Size \(source.size) of 5"
        let description = [probabilityText + ". " + sizeText + ".", source.description]
            .filter { !$0.isEmpty }.joined(separator: "\n")
        let altitude = source.height == "All" ? 0 : source.heightMeters
        return AvalancheProblem(
            AvalancheProblemId: index + 1, AvalancheExtId: 0, AvalancheExtName: "",
            AvalCauseId: 0, AvalCauseName: "", AvalProbabilityId: 0, AvalProbabilityName: probabilityText,
            AvalTriggerSimpleId: 0, AvalTriggerSimpleName: "", AvalTriggerSensitivityId: 0, AvalTriggerSensitivityName: "",
            DestructiveSizeExtId: source.size, DestructiveSizeExtName: sizeText,
            AvalPropagationId: 0, AvalPropagationName: "", AvalancheTypeId: 0, AvalancheTypeName: "",
            AvalancheProblemTypeId: type.0, AvalancheProblemTypeName: isIcelandic ? type.2 : type.1,
            ValidExpositions: try Self.aspects(from: source.aspectFrom, to: source.aspectTo),
            ExposedHeight1: altitude, ExposedHeight2: altitude, ExposedHeightFill: height,
            TriggerSenitivityPropagationDestuctiveSizeText: description,
            DangerLevel: Int(danger.rawValue) ?? 0, DangerLevelName: "")
    }
}
