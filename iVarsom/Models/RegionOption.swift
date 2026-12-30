import Foundation

struct RegionOption: Codable, Identifiable {
    var id: Int
    var name: String
    
    public static let aRegions = [
        RegionOption(id: 3003, name: "Norden​skiöld Land"),
        RegionOption(id: 3006, name: "Finnmarks​kysten"),
        RegionOption(id: 3007, name: "Vest-Finn​mark"),
        RegionOption(id: 3009, name: "Nord-Troms"),
        RegionOption(id: 3010, name: "Lyngen"),
        RegionOption(id: 3011, name: "Tromsø"),
        RegionOption(id: 3012, name: "Sør-Troms"),
        RegionOption(id: 3013, name: "Indre Troms"),
        RegionOption(id: 3014, name: "Lofoten og Vesterålen"),
        RegionOption(id: 3015, name: "Ofoten"),
        RegionOption(id: 3016, name: "Salten"),
        RegionOption(id: 3017, name: "Svartisen"),
        RegionOption(id: 3018, name: "Helgeland"),
        RegionOption(id: 3022, name: "Troll​heimen"),
        RegionOption(id: 3023, name: "Romsdal"),
        RegionOption(id: 3024, name: "Sunnmøre"),
        RegionOption(id: 3027, name: "Indre Fjordane"),
        RegionOption(id: 3028, name: "Jotun​heimen"),
        RegionOption(id: 3029, name: "Indre Sogn"),
        RegionOption(id: 3031, name: "Voss"),
        RegionOption(id: 3032, name: "Hallingdal"),
        RegionOption(id: 3034, name: "Hardanger"),
        RegionOption(id: 3035, name: "Vest-Telemark"),
        RegionOption(id: 3037, name: "Heiane")
    ]
    
    public static let swedenRegions = [
        RegionOption(id: 100001, name: "Västra Vindelfjällen"),
        RegionOption(id: 100002, name: "Abisko/Riksgränsfjällen"),
        RegionOption(id: 100003, name: "Södra Jämtlandsfjällen"),
        RegionOption(id: 100007, name: "Västra Härjedalsfjällen"),
        RegionOption(id: 100008, name: "Kebnekaisefjällen"),
        RegionOption(id: 100009, name: "Södra Lapplandsfjällen"),
        RegionOption(id: 100024, name: "Skäcker- och Offerdalsfjällen")
    ]

    public static let icelandRegions = [
        RegionOption(id: 200004, name: "Suðvesturhornið"),
        RegionOption(id: 200001, name: "Vestfirðir, norðanverðir"),
        RegionOption(id: 200002, name: "Tröllaskagi, utanverður"),
        RegionOption(id: 200005, name: "Eyjafjörður, innanverður"),
        RegionOption(id: 200003, name: "Austfirðir")
    ]

    public static func getName(id: Int, def: String) -> String {
        regions.first(where: { $0.id == id })?.name ?? def
    }

    public static let regions = aRegions + swedenRegions + icelandRegions

    static func options(in countries: Set<Country>, includeLocation: Bool = true) -> [RegionOption] {
        (includeLocation ? [currentPositionOption] : [])
            + regions.filter { countries.contains(Country.from(regionId: $0.id)) }
    }

    public static let allOptions = [currentPositionOption] + regions
    public static let currentPositionOption = RegionOption(id: 1, name: String(localized: "Current position"))
    public static let defaultOption = RegionOption(id: 3022, name: "Trollheimen")

    /// The region of a new widget: the first favorite in the chosen countries.
    static func widgetDefault(
        favorites: [Int] = FavoritesService.savedFavorites(), countries: Set<Country> = CountryPreferences.savedCountries()
    ) -> RegionOption {
        let options = options(in: countries, includeLocation: false)
        return favorites.lazy.compactMap { id in options.first { $0.id == id } }.first
            ?? options.first { $0.id == defaultOption.id } ?? options.first ?? defaultOption
    }
}
