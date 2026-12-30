import SwiftUI

/// The region the person is in, or a favorite, with today's danger level in its color.
struct RegionTile: View {
    enum Kind { case currentLocation, favorite }

    let region: RegionSummary
    let kind: Kind
    /// Whether the current location is also a favorite.
    var isFavorite = false
    var isSelected = false
    var now: Date = .current
    @ScaledMetric(relativeTo: .largeTitle) private var largeNumber = 64.0
    @ScaledMetric(relativeTo: .largeTitle) private var number = 48.0

    static let cornerRadius = 24.0
    static let localHeight = 158.0

    /// The forecast in effect now. The list can start with a day that has passed, and
    /// the tile doesn't name the day of its level.
    var today: AvalancheWarningSimple? {
        ForecastSelection.warning(in: region.AvalancheWarningList, daysFromNow: 0, at: now)
    }
    var laterDays: [AvalancheWarningSimple] {
        let start = today?.ValidFrom ?? now
        return Array(region.AvalancheWarningList.filter { $0.ValidFrom > start }.prefix(2))
    }
    private var level: DangerLevel { today?.DangerLevel ?? .unknown }
    private var levelName: String { today == nil ? String(localized: "No warning available") : level.localizedName }
    private var kindName: String {
        kind == .currentLocation ? String(localized: "Current position") : String(localized: "Favorite")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(region.Name)
                        .font(.title2.bold())
                    kindLabel
                    if let parts = today?.partsText {
                        parts.font(.subheadline)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(level.description)
                    .font(.system(size: min(kind == .currentLocation ? largeNumber : number, 110), weight: .heavy))
                    .padding(.top, -8)
                    .fixedSize()
            }
            Spacer(minLength: kind == .currentLocation ? 26 : 6)
            ViewThatFits(in: .horizontal) {
                HStack {
                    levelText
                    Spacer()
                    nextDays
                }
                VStack(alignment: .leading, spacing: 8) {
                    levelText
                    ViewThatFits(in: .horizontal) {
                        HStack { nextDays }
                        VStack(alignment: .leading) { nextDays }
                    }
                }
            }
        }
        .padding(16)
        .frame(minHeight: kind == .currentLocation ? Self.localHeight : 112)
        .foregroundStyle(level.contentColor)
        .background {
            DangerBackground(
                dangerLevel: level, regionID: region.id, skylineHeight: kind == .currentLocation ? 110 : 76)
        }
        .clipShape(.rect(cornerRadius: Self.cornerRadius))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: Self.cornerRadius).strokeBorder(.primary, lineWidth: 3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(region.spokenName), \(kindName), \(region.spokenLevels)")
    }

    private var kindLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: kind == .currentLocation ? "location.fill" : "star.fill")
                .font(.caption)
            Text(kindName)
            if kind == .currentLocation, isFavorite {
                Image(systemName: "star.fill")
                    .font(.caption)
            }
        }
        .font(.subheadline.weight(.medium))
    }

    private var levelText: some View {
        Text(levelName)
            .font(.subheadline.weight(.semibold))
    }

    private var nextDays: some View {
        ForEach(laterDays) { warning in
            Text("\(warning.formattedForecastDate(.dateTime.weekday(.abbreviated))) \(warning.DangerLevel.description)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(warning.DangerLevel.contentColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(warning.DangerLevel.color, in: .capsule)
                .overlay { Capsule().strokeBorder(.black.opacity(0.25)) }
                .fixedSize()
        }
    }
}

/// Holds the place of the local tile while the position is found, so that the list
/// below stays where it is.
struct FindingLocationTile: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .accessibilityHidden(true)
            Text("Finding location…")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: RegionTile.localHeight)
        .background(.background.secondary, in: .rect(cornerRadius: RegionTile.cornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Finding location…")
    }
}

extension RegionSummary {
    /// Includes the part of a split region that the person is in.
    var spokenName: String {
        AvalancheWarningList.first?.Part.map { "\(Name), \($0.name)" } ?? Name
    }

    /// Every listed day's level for VoiceOver.
    var spokenLevels: String {
        AvalancheWarningList.map { warning in
            let day = warning.formattedForecastDate(.dateTime.weekday(.wide))
            return "\(day) \(warning.partsAccessibilityLabel ?? warning.DangerLevel.localizedName)"
        }.joined(separator: ", ")
    }
}

#Preview("Tiles") {
    List {
        Section {
            let now = testWarning.ValidFrom
            RegionTile(region: testARegions[0], kind: .currentLocation, isFavorite: true, now: now)
            RegionTile(region: testARegions[1], kind: .favorite, now: now)
            RegionTile(region: testARegions[2], kind: .favorite, isSelected: true, now: now)
            FindingLocationTile()
        }
        .listRowInsets(.init(top: 5, leading: 0, bottom: 5, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}
