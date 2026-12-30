import Foundation

/// The provider's mountain weather for the forecast day.
struct MountainWeather: Codable, Sendable, Equatable {
    struct Measurement: Codable, Sendable, Equatable {
        /// What the line is about, in the provider's order: 10 precipitation, 20 how
        /// high it rains, 30 wind and 40 temperature.
        var SortOrder: Int
        var Text: String

        var symbolName: String {
            switch SortOrder {
            case 10: "drop"
            case 20: "cloud.sleet"
            case 30: "wind"
            case 40: "thermometer.medium"
            default: "cloud"
            }
        }
    }

    /// Short lines in the language the forecast was requested in.
    var MeasurementTexts: [Measurement]
    /// The forecaster's own words, in the language of the detailed texts.
    var Comment: String?

    init(MeasurementTexts: [Measurement] = [], Comment: String? = nil) {
        self.MeasurementTexts = MeasurementTexts
        self.Comment = Comment
    }

    /// Never fails: weather in an unexpected format must not hide the avalanche forecast.
    init(from decoder: any Decoder) {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        MeasurementTexts = (try? container?.decode([Measurement].self, forKey: .MeasurementTexts)) ?? []
        Comment = try? container?.decode(String.self, forKey: .Comment)
    }

    var measurements: [Measurement] {
        MeasurementTexts.filter { $0.Text.trimmedText != nil }.sorted { $0.SortOrder < $1.SortOrder }
    }
}

extension String {
    /// The text without surrounding white space, or nil if nothing is left.
    var trimmedText: String? {
        let text = trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
