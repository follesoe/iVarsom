import Foundation
import AppIntents
import CoreLocation

struct RegionConfigOptionAppEntity: AppEntity {
    var id: String
    var displayString: String
    
    @Property(title: "Region Id",
              description: "The numeric identifier for a forecast region or the current location option.")
    var regionId: Int?

    /// True only for a widget's default, before the system has stored it as the
    /// widget's region. See `SelectRegion.regionID`.
    var isAssumed = false

    // Display only: saved shortcuts refer to the type, not this name.
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Avalanche region")
    static let defaultQuery = RegionConfigOptionAppEntityQuery()
    
    var displayRepresentation: DisplayRepresentation {
        // Names contain zero-width spaces as line-break hints for the app; Siri
        // matches spoken names better without them.
        let name = displayString.replacingOccurrences(of: "\u{200B}", with: "")
        return DisplayRepresentation(
            title: "\(name)", synonyms: Self.aliases(for: id).map { "\($0)" })
    }

    /// Only use aliases that identify a single official forecast region.
    /// Share them between Siri's vocabulary and free-text entity queries.
    static func aliases(for id: String) -> [String] {
        switch id {
        case String(RegionOption.currentPositionOption.id):
            [String(localized: "My location"), String(localized: "Here")]
        case "3003": ["Nordenskiold Land"]
        case "3007": ["Vest Finnmark", "West Finnmark"]
        case "3009": ["Nord Troms", "North Troms"]
        case "3011": ["Tromso", "Tromsoe"]
        case "3012": ["Sør Troms", "South Troms"]
        case "3014": ["Lofoten", "Vesterålen"]
        case "3024": ["Sunnmore"]
        case "3035": ["Vest Telemark", "West Telemark"]
        case "100002": ["Abisko", "Riksgränsfjällen", "Abisko Riksgränsfjällen"]
        case "100024": ["Skäckerfjällen", "Offerdalsfjällen"]
        case "200001": ["Vestfirðir", "Vestfirdir"]
        case "200002": ["Tröllaskagi", "Trollaskagi"]
        case "200003": ["Austfirdir"]
        case "200004": ["Sudvesturhornid"]
        case "200005": ["Eyjafjörður", "Eyjafjordur"]
        default: []
        }
    }

    struct RegionConfigOptionAppEntityQuery: EntityStringQuery, EnumerableEntityQuery {
        // The system can reuse a query after a change in Settings.
        var countries: @Sendable () -> Set<Country> = { CountryPreferences.savedCountries() }

        func entities(for identifiers: [RegionConfigOptionAppEntity.ID]) async throws -> [RegionConfigOptionAppEntity] {
            // Restoring a saved current-position choice must not depend on the
            // current authorization state. Permission is checked on execution.
            identifiers.compactMap { id in
                RegionOption.allOptions.first(where: { String($0.id) == id }).map(RegionConfigOptionAppEntity.init)
            }
        }

        func entities(matching string: String) async throws -> [RegionConfigOptionAppEntity] {
            Self.matching(string, in: RegionOption.options(in: countries())).map(RegionConfigOptionAppEntity.init)
        }

        static func matching(_ string: String, in options: [RegionOption]) -> [RegionOption] {
            func normalized(_ value: String) -> String {
                value.replacingOccurrences(of: "\u{200B}", with: "")
                    .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                    .replacingOccurrences(of: "ø", with: "o")
                    .replacingOccurrences(of: "æ", with: "ae")
                    .replacingOccurrences(of: "ð", with: "d")
                    .replacingOccurrences(of: "þ", with: "th")
                    .split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
                    .joined(separator: " ")
            }
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return options }
            let query = normalized(trimmed)
            guard !query.isEmpty else { return [] }
            let exact = options.filter {
                String($0.id) == trimmed || normalized($0.name) == query
                    || RegionConfigOptionAppEntity.aliases(for: String($0.id)).contains { normalized($0) == query }
            }
            // Keep all ambiguous results for disambiguation. Never select
            // the first match or silently substitute a favorite region.
            return exact.isEmpty ? options.filter { normalized($0.name).contains(query) } : exact
        }

        func allEntities() async throws -> [RegionConfigOptionAppEntity] {
            // The current-position option is symbolic. Never index coordinates.
            RegionOption.options(in: countries()).map(RegionConfigOptionAppEntity.init)
        }

        func suggestedEntities() async throws -> [RegionConfigOptionAppEntity] {
            await RegionConfigOptionAppEntity.allRegions(in: countries())
        }
        
        func defaultResult() async -> RegionConfigOptionAppEntity? {
            nil
        }
    }
    
    /// The widget editor's choices. Unlike Siri, which must ask rather than assume
    /// a region, a new widget starts with one: the first favorite.
    struct WidgetQuery: EntityStringQuery {
        private let query = RegionConfigOptionAppEntityQuery()

        func entities(for identifiers: [RegionConfigOptionAppEntity.ID]) async throws -> [RegionConfigOptionAppEntity] {
            try await query.entities(for: identifiers)
        }

        func entities(matching string: String) async throws -> [RegionConfigOptionAppEntity] {
            try await query.entities(matching: string)
        }

        func suggestedEntities() async throws -> [RegionConfigOptionAppEntity] {
            try await query.suggestedEntities()
        }

        func defaultResult() async -> RegionConfigOptionAppEntity? {
            var region = RegionConfigOptionAppEntity(RegionOption.widgetDefault())
            region.isAssumed = true
            return region
        }
    }

    @MainActor
    static func allRegions(in countries: Set<Country>) async -> [RegionConfigOptionAppEntity] {
        let manager = LocationManager()
        let widget = Bundle.main.bundleURL.pathExtension == "appex"
        let authorized = (try? await (widget ? manager.checkWidgetAuthorization() : manager.checkAuthorization())) ?? false
        let options = RegionOption.options(in: countries, includeLocation: authorized)

        return favoritesFirst(options).map(RegionConfigOptionAppEntity.init)
    }

    /// Siri lists suggestions when it asks for a region; favorites come first.
    static func favoritesFirst(_ options: [RegionOption], favorites: [Int] = FavoritesService.savedFavorites())
        -> [RegionOption]
    {
        let rank = Dictionary(favorites.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return options.enumerated().sorted { lhs, rhs in
            switch (rank[lhs.element.id], rank[rhs.element.id]) {
            case let (l?, r?): l < r
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    init(id: String, displayString: String) {
        self.id = id
        self.displayString = displayString
    }

    init(_ option: RegionOption) {
        self.init(id: String(option.id), displayString: option.name)
        regionId = option.id
    }
}
